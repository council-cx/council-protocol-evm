# Kleros V2 Integration

Research notes on the Kleros V2 dispute mechanism (`lib/kleros-v2`, commit `040e0c0e`) and how Council uses it.
Every blacklist change now has to win a Kleros dispute first.

## 1. How Kleros V2 works (what matters to us)

### Roles
- **Arbitrator**: `KlerosCore` (`IArbitratorV2`). Runs the court: jurors, voting, appeals.
- **Arbitrable**: our contract (`IArbitrableV2`). Opens disputes and receives the final ruling.
- **EvidenceModule**: emits `Evidence(disputeID, party, json)` events. This is the only contract the court subgraph indexes
  for evidence (`lib/kleros-v2/subgraph/core/subgraph.yaml`).
- **DisputeTemplateRegistry**: stores the JSON template (question, answers, policy) that jurors see.

### Dispute lifecycle
1. Arbitrable calls `arbitrator.createDispute{value: fee}(numberOfChoices, extraData)` and gets a `disputeID`.
   `KlerosCore` keeps **all** of `msg.value` (`nbVotes = fee / feeForJuror`), so overpaying buys extra jurors.
2. Periods: `evidence` (jurors drawn, evidence submitted) -> `commit` (hidden-vote courts only) -> `vote` -> `appeal` -> `execution`.
3. Anyone can call `passPeriod`; appeals are crowdfunded inside the dispute kit and start a new round.
4. In `execution`, anyone calls `KlerosCore.executeRuling(disputeID)`, which calls **`arbitrable.rule(disputeID, ruling)`** once.

### Ruling semantics
- `0` = refused to rule / tie. `1..numberOfChoices` = a jury choice. Meaning comes from the dispute template.
- `rule()` is only ever called with the **final** ruling (after appeals). `currentRuling()` is a live view that can still flip
  during voting and appeals, so it must **not** be used as an authorization signal. We only trust the `rule()` callback.
- `rule()` must be callable only by the arbitrator and must not revert on valid rulings, otherwise `executeRuling` is stuck.

### `extraData`
`abi.encode(uint256 courtID, uint256 minJurors, uint256 disputeKitID)` (96 bytes). Invalid values silently fall back to the
General Court / default juror count / Classic dispute kit. `arbitrationCost = court.feeForJuror * minJurors`.

### Gotchas found in the submodule
- **Spec docs are stale.** `specifications/arbitrable.md` shows a 5-arg `DisputeRequest` and `createDisputeForTemplateUri`.
  The real `IArbitrableV2` has `DisputeRequest(arbitrator, disputeID, templateId)` and there is no URI variant. We follow the code.
- **Pragma.** Implementations (`KlerosCore`, `DisputeResolver`) need `^0.8.28`; the interfaces are `>=0.8.0 <0.9.0`.
  We import **interfaces only** (via the `@kleros/` remapping), so our own pragma is unaffected.
- **Arbitrable whitelist.** `KlerosCore` can restrict `createDispute` to whitelisted arbitrables
  (`changeArbitrableWhitelistEnabled` / `changeArbitrableWhitelist`, owner-only). If enabled on the target chain,
  Kleros governance must whitelist the deployed Council address or `addRequest`/`removeRequest` will revert.
- **Evidence format.** The `Evidence` string is JSON: `{"name", "description", "fileURI"}`, with `fileURI` typically `/ipfs/<cid>`.

### Where Kleros V2 is deployed
Only **Arbitrum One** and **Arbitrum Sepolia** (plus Gnosis/Chiado). It is **not** on Ethereum mainnet or Sepolia.
Our target list is Ethereum, Sepolia and Arbitrum, so the Kleros-gated Council can only be deployed on Arbitrum for now.
**Plan:** we will deploy Kleros V2 on Ethereum mainnet, which will let the Kleros-gated Council run there too. The
addresses below are the existing Arbitrum deployments; mainnet addresses will be added once the deployment exists.
(Kleros' cross-chain gateway, `lib/kleros-v2/contracts/src/gateway`, is the alternative and is out of scope here.)

| Contract | Arbitrum One | Arbitrum Sepolia |
|---|---|---|
| KlerosCore (proxy) | `0x991d2df165670b9cac3B022f4B68D65b664222ea` | `0xE8442307d36e9bf6aB27F1A009F95CE8E11C3479` |
| EvidenceModule (proxy) | `0x48e052B4A6dC4F30e90930F1CeaAFd83b3981EB3` | `0xA88A9a25cE7f1d8b3941dA3b322Ba91D009E1397` |
| DisputeTemplateRegistry (proxy) | `0x0cFBaCA5C72e7Ca5fFABE768E135654fB3F2a5A2` | `0xe763d31Cb096B4bc7294012B78FC7F148324ebcb` |

Addresses are copied from `lib/kleros-v2/contracts/README.md`; verify on the block explorer before deploying.

## 2. Design

New abstract contract `src/disputes/KlerosDisputes.sol` (implements `IArbitrableV2`), mixed into `Council`
next to `PublicBlacklist` and `PrivateBlacklist`. Everything Kleros-related lives in `src/disputes/` (`KlerosDisputes`, `IDisputes`, `IEvidenceModule`); `src/blacklist/` knows nothing about disputes. The only link is the `_isListed` hook that `Council` implements.

```
requester --addRequest/removeRequest{value: fee}(addr, "/ipfs/Qm...")--> Council
Council --createDispute(2 choices, extraData)--> KlerosCore            (status: Pending)
Council --submitEvidence(disputeID, json)-----> EvidenceModule
          ... jurors vote, appeals, anyone calls KlerosCore.executeRuling ...
KlerosCore --rule(disputeID, ruling)--> Council                         (1 => Approved, else cleared)
owner --add(addr, lowLeafIndex) / remove(addr, predecessorIndex)--> _consumeApproved, then public + private update
```

### Choices
`NUMBER_OF_CHOICES = 2`: **1 = accept the request**, **2 = reject it**. `0` (refused to rule) is treated like a rejection.
The dispute templates (see below) must list exactly these two answers in this order.

### Request lifecycle (`requests(addr)`)
| Status | Meaning |
|---|---|
| `None` | no open request for this address |
| `Pending` | dispute open, no final ruling |
| `Approved` | jurors ruled `1`; waiting for `add`/`remove` |

- One open request per address. A rejected/refused ruling deletes the request, so a new one can be filed (and paid for) again.
- `add`/`remove` start with `_consumeApproved(addr, type)`: it requires `Approved` **and** a matching type, then deletes the
  request. That blocks replaying an old approval and using an Add approval to remove (or the reverse).
- `rule()` does not touch the lists. The private tree needs `lowLeafIndex`/`predecessorIndex`, which depend on the tree
  state at execution time, and `rule()` must not revert.
- `status == None` is used as the "no request" marker because Kleros dispute ID `0` is valid.

### Evidence
The requester passes an IPFS path (`/ipfs/Qm...`). The contract builds the Kleros evidence JSON and sends it through
`EvidenceModule.submitEvidence`, so it shows up in the court UI:

```json
{"name":"Request to add","description":"Submitted by 0x<requester> to add 0x<addr>","fileURI":"/ipfs/Qm..."}
```

- The evidence module records the **Council contract** as the `party`; the requester is in the description and in our
  `RequestCreated` event.
- The URI is rejected if empty or if it contains `"`, `\` or control bytes, so it cannot break the JSON.
- Anyone (including the target address) can add more evidence later by calling `EvidenceModule.submitEvidence(disputeID, json)`
  directly. The dispute ID is in `RequestCreated` / `requests(addr)`.
- The IPFS file should be pinned by the requester; jurors fetch it from the URI.

### Fees
`msg.value` is forwarded in full to `createDispute`. Kleros reverts if it is below `arbitrationCost(extraData)`.
Query `arbitrator.arbitrationCost(arbitratorExtraData)` first. The fee is not refunded: it pays the jurors.

### Dispute templates (off-chain step)
Register one template per action in `DisputeTemplateRegistry.setDisputeTemplate(tag, data, mappings)` and pass the returned IDs
to the constructor (`addTemplateId`, `removeTemplateId`; owner can update with `setTemplateIds`). A template needs a question
("Should address X be added to the Council blacklist?"), the two answers above, and the policy URI.
**Open item:** the address under dispute is dynamic, so the template `dataMappings` must read it on-chain, e.g. via
`disputeToAddress(disputeID)`. Check the mapping syntax in `lib/kleros-v2/contracts/specifications` before registering.

### Access control
`add`/`remove` are permissionless: anyone can execute them, but only for a request that jurors approved. The ruling is the
authorization, and its effect is fixed (a wrong `lowLeafIndex`/`predecessorIndex` just reverts and the approval stays usable).
This removes the owner as a liveness dependency. The owner keeps only the governance setters below.

### Owner powers
Owner can change `arbitratorExtraData` (court / jurors / dispute kit) and the template IDs; this only affects future disputes.
`arbitrator` and `evidenceModule` are immutable because changing the arbitrator would strand disputes in flight.

## 3. Known limits
- A dispute that never reaches a ruling leaves the address in `Pending` (no new request). Kleros allows anyone to push
  periods forward and call `executeRuling`, so this should only happen if Kleros itself halts.
- Anyone can open a request, and losing requesters forfeit the fee (spam deterrent). No bond/refund logic yet.
- Appeals are funded inside Kleros; Council does nothing special.
- Kleros-gated deployment is Arbitrum only until Kleros V2 is deployed on Ethereum mainnet (planned, see above).

## 4. Deploying
`script/DeployCouncil.s.sol` env vars: `COUNCIL_OWNER`, `KLEROS_CORE`, `KLEROS_EVIDENCE_MODULE`, `KLEROS_COURT_ID`,
`KLEROS_MIN_JURORS`, `KLEROS_DISPUTE_KIT_ID`, `ADD_TEMPLATE_ID`, `REMOVE_TEMPLATE_ID`.
Then ask Kleros to whitelist the Council address if the arbitrable whitelist is enabled.

## 5. Tests
`test/Council.t.sol` runs against `test/mocks/MockKleros.sol` (mock arbitrator with fixed fee + `giveRuling`, mock evidence module).
It covers the request flow, evidence JSON, every revert path (wrong arbitrator, out-of-bounds/duplicate ruling, pending, rejected,
refused, wrong type, replay, duplicate request, bad URI, missing fee) and fuzzes the ruling value.
The mock does not run real Kleros periods or appeals; run an Arbitrum Sepolia fork test before mainnet.
