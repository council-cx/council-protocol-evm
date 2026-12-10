# Kleros V2 Integration

Research notes on the Kleros V2 dispute mechanism (`lib/kleros-v2`, commit `040e0c0e`) and how Council uses it.
Every blacklist change now has to win a Kleros dispute first. One dispute covers a whole set of addresses.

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
requester --addRequest/removeRequest{value: fee}([addrs], "/ipfs/Qm...")--> Council   (requestId N, status: Pending)
Council --createDispute(2 choices, extraData)--> KlerosCore
Council --submitEvidence(disputeID, json)-----> EvidenceModule
          ... jurors vote, appeals, anyone calls KlerosCore.executeRuling ...
KlerosCore --rule(disputeID, ruling)--> Council                  (1 => Approved + approvalSeq k, else Rejected)
anyone --add/remove(N, chunk, hints, remainingHash)--> Council   (only when N is next in line; repeat until the last chunk => Executed)
```

### One request, many addresses, one ruling
A request is a **set** of addresses (a list of one is the old single-address case). Jurors rule once on the whole set:
**if one address of a 9-address request is wrong, jurors must reject all 9.** Requesters should therefore keep sets
coherent (one case, one dispute) and split unrelated or doubtful addresses into separate requests. Each address keeps its own
evidence track inside the shared evidence file (see section 6), and anyone can add evidence to the dispute through the
evidence module as before.

Closed requests are final. Once a request is `Rejected` or `Executed`, nobody can touch or change it. To change anything
about those addresses (add one that was rejected with better evidence, remove one that was executed, link a new address to an
already blacklisted one) someone opens a **new request** whose evidence references the old request/dispute (a convention
of the evidence document, not enforced on-chain).

### Choices
`NUMBER_OF_CHOICES = 2`: **1 = accept the request**, **2 = reject it**. `0` (refused to rule) is treated like a rejection.
The dispute templates (see below) must list exactly these two answers in this order, and must say that accepting applies to
**every** address of the request.

### Request lifecycle (`requests(requestId)`)
Ids are incrementing (`requestCount`, first id is 1). `disputeToRequestId(disputeID)` maps the Kleros dispute back.

| Status | Meaning |
|---|---|
| `None` | no such request |
| `Pending` | dispute open, no final ruling |
| `Approved` | jurors ruled `1`; waiting for its turn in the execution queue and for (possibly chunked) execution |
| `Rejected` | jurors ruled `2` or `0`. Final |
| `Executed` | every address was processed. Final |

Records are never deleted. Replays are blocked by the final status: `add`/`remove` require `Approved` and a matching type.
The struct stores only a commitment to the list, not the list (storing N addresses would cost ~22k gas each):
`requestType, status, requester, approvalSeq, count, cursor, disputeID, addressesHash, remainingHash`.

### Creating a request
`addRequest(address[] addrs, string evidenceURI)` / `removeRequest(...)` (payable, `msg.value` = arbitration fee). Required:
- non-empty and `<= MAX_ADDRESSES_PER_REQUEST` (**9**), the number of addresses that ONE `add` transaction can always execute
  (derivation in "Maximum request size" below). Creating a request costs about 5k gas per address (about 520k gas for 9).
- strictly ascending (sorted and unique, checked on-chain), no zero address;
- for Add every address is currently not blacklisted, for Remove every address currently is.

Requests are **not locked per address** (a lock costs ~22k gas per address): two open requests may overlap. The skip rule
below resolves the overlap at execution time.

### Maximum request size
`MAX_ADDRESSES_PER_REQUEST` is derived from the gas cap of a single transaction, so that any request fits in one `add` call.
Since the Fusaka upgrade (3 Dec 2025) [EIP-7825](https://eips.ethereum.org/EIPS/eip-7825) caps every Ethereum mainnet transaction at
2^24 = 16,777,216 gas (stricter than the block gas limit). With a 10 percent margin the budget is 15,099,494 gas.

Measured with `Council.add` (tree insert, public mapping, events, calldata, hash-chain fold, root record, intrinsic gas), cold storage,
default optimizer (200 runs), low leaves scattered over the tree (adjacent inserts share paths and would understate the cost), chunks of 1 to 9 addresses.
`perAddress` is the slope of the gas over the chunk size; `fixed` is the gas of a 1-address call (it contains one address, so the result is conservative):

| Tree depth (leaves) | perAddress | fixed (1-address call) | gas of a full 9-address request | addresses per transaction (90 percent budget) |
|---|---|---|---|---|
| 10 (1k leaves, measured) | ~668k | ~842k | 6.2M | 21 |
| 14 (16k leaves, measured) | ~816k | ~1.08M | 7.6M | 17 |
| 17 (100k leaves, measured) | ~942k | ~1.24M | 8.8M | 14 |
| 27 (estimate) | ~1.32M | ~1.82M | | 10 |
| 30 (about 1B leaves, estimate) | ~1.43M | ~2.00M | ~13.5M (estimate) | **9** |

The measured rows are per-depth least-squares lines (chunks 1, 2, 3, 5, 8, 9); the last column uses the fit below.
Fit over depths 10 to 17: `perAddress(d) = 284,338 + 38,243 * d`, `fixed(d) = 261,823 + 57,840 * d`. The depth 27 and 30 rows are an **extrapolation**,
not a measurement. `MAX = floor((15,099,494 - 1,997,023) / 1,431,628) = floor(9.15) = 9`. Counting the first address twice makes this conservative: the
estimated gas of a real 9-address request at depth 30 is about 13.5M, 3.3M under the cap. Sensitivity: taking `fixed` as the fitted intercept (~0.5M) would give 10.
`test/GasBench.t.sol` reproduces the measurements, `test/AddressesPerTransaction.t.sol` documents the derivation and runs a full-size
request in one transaction. The derivation must be redone if the tree implementation changes; the planned SNARK-batched design would raise
the number a lot. The cost is dominated by Poseidon hashing along two tree paths per insert, which is why a deeper tree fits fewer addresses.

### Commitment and chunked execution
A request of at most `MAX_ADDRESSES_PER_REQUEST` addresses always fits in one transaction. Execution is still chunked and permissionless, so a caller
may split a request (for example when gas is tight):

`add(requestId, address[] chunk, uint256[] lowLeafIndexes, bytes32 remainingHash)` and
`remove(requestId, address[] chunk, uint256[] predecessorIndexes, bytes32 remainingHash)`.

The hash chain is built **from the end** of the sorted list: `h(n) = 0`, `h(i) = keccak256(abi.encode(addr[i], h(i+1)))`,
`addressesHash = h(0)`. The contract stores `remainingHash`, the commitment to the addresses not executed yet (initially
`addressesHash`). A chunk starts at `cursor`; the caller posts the chunk and `remainingHash` = commitment to what follows
the chunk. Folding the chunk over it must give the stored `remainingHash`; then the cursor advances and the stored value
becomes the posted one. The last chunk posts `bytes32(0)` and marks the request `Executed`.
A forward chain (`acc = keccak(acc, addr)`) was rejected on purpose: it can only be checked once the whole list was posted, so a wrong
chunk would already have blacklisted arbitrary addresses before the final check failed. With the suffix construction **every
chunk is verified before it is applied**, with O(1) storage.
Wrong address, wrong order, a chunk that does not start at the cursor, or extra addresses all revert. Different callers may
send different chunks; the indexer or any script rebuilds `remainingHash` from the `AddressRequested` events.

### Execution order
Approved requests are executed **strictly one after another, in the order of their final rulings**. When `rule` receives the accepting
ruling it assigns `approvalSeq = ++approvedCount`. `add`/`remove` revert with `"Out of order"` unless `request.approvalSeq == nextToExecute`
(public, starts at 1); `nextToExecute` advances when the request's last chunk is executed. Rejected and pending requests never enter the queue.

Why the ruling order and not the creation order: a request created earlier can be ruled later, and the later decision is the one that must win.
Without an order, a stale approval could be executed after a newer contradicting decision and silently undo it (request A adds X and is approved
but not executed, then other requests are executed, including C which removes X, and A finally re-lists X). With the queue, C cannot run before A,
so the state always ends as the last ruling dictates.

Effects to know:
- **Head of line.** An approved request that is not fully executed holds back every request approved after it. Pending and rejected requests hold nothing.
- Execution is permissionless, so anyone can finish a stuck head. The Council operator should execute approved requests promptly (the tree hints
  can be computed by anyone from the `LeafInserted` / `LeafRemoved` events).
- A head can always finish: overlaps are skipped (rule below), so it cannot fail because of an earlier request. Only wrong tree hints revert a call, and the caller can retry.
- The skip rule below stays, because overlapping requests can still be created at the same time (a lock per address would cost too much gas).

**Liveness rule.** If an address was already blacklisted by another request (Add), or already removed (Remove), between the
ruling and its chunk, it is skipped in both the public mapping and the tree (no revert) and `AddressSkipped(requestId, addr)`
is emitted. The index hint of a skipped address is ignored. An approved request can therefore always finish.
A wrong tree hint still reverts that transaction, and the request stays usable (cursor untouched).

### Events
- `RequestCreated(requestId indexed, requestType indexed, disputeID indexed, requester, evidenceURI, count, addressesHash)`
- `AddressRequested(requestId indexed, addr indexed, requestType)`: one per address. Querying it by `addr` lists every request that
  ever touched the address (its dispute/evidence track).
- `AddressSkipped(requestId indexed, addr indexed)`
- `RequestConsumed(requestId indexed, requestType indexed)`: emitted when the last chunk is accepted, so in the order of the rulings.
- `RootUpdated(newRoot indexed, oldRoot indexed)`: once per `add`/`remove` transaction that changed the tree (not once per address).
- `AddressBlacklisted` / `AddressUnblacklisted` and the tree events per processed address, as before.

### Evidence
The requester passes an IPFS path (`/ipfs/Qm...`). The contract builds the Kleros evidence JSON and sends it through
`EvidenceModule.submitEvidence`, so it shows up in the court UI. The N addresses are **not** put in the JSON (cost); it carries the count
and the list hash, and the full list is in the IPFS file and in the `AddressRequested` events:

```json
{"name":"Request to add","description":"Submitted by 0x<requester> to add 12 address(es). List hash 0x<addressesHash>","fileURI":"/ipfs/Qm..."}
```

- The evidence module records the **Council contract** as the `party`; the requester is in the description and in `RequestCreated`.
- The URI is rejected if empty or if it contains `"`, `\` or control bytes, so it cannot break the JSON.
- Anyone (including a target address) can add more evidence later by calling `EvidenceModule.submitEvidence(disputeID, json)`
  directly. The dispute ID is in `RequestCreated` / `requests(requestId)`.
- The IPFS file should be pinned by the requester; jurors fetch it from the URI.

### Fees
`msg.value` is forwarded in full to `createDispute`. Kleros reverts if it is below `arbitrationCost(extraData)`.
Query `arbitrator.arbitrationCost(arbitratorExtraData)` first. The fee is not refunded: it pays the jurors, and it is one fee per request
regardless of how many addresses it holds.

### Dispute templates (off-chain step, needs updating)
Register one template per action in `DisputeTemplateRegistry.setDisputeTemplate(tag, data, mappings)` and pass the returned IDs
to the constructor (`addTemplateId`, `removeTemplateId`; owner can update with `setTemplateIds`). The templates are registered
off-chain and are **not** part of this repository.

**The old templates break with this change.** They read a single address through `disputeToAddress(disputeID)` and the old
`RequestCreated(addr, ...)`; both are gone. New templates must be registered and the template ids updated with `setTemplateIds`
(existing disputes keep the template they were created with). The data the template must resolve for each dispute:

| Field | Source |
|---|---|
| `requestId` | `disputeToRequestId(disputeID)` |
| `count`, `addressesHash`, `requester`, `requestType` | `requests(requestId)` or the `RequestCreated` event (filter by `disputeID`, which is indexed) |
| `evidenceURI` (the IPFS document with the per-address cases) | `RequestCreated.evidenceURI`, or `fileURI` of the first `Evidence` event |
| address list | the `AddressRequested` events of `requestId`, or the `addresses` array of the IPFS document (its keccak chain must match `addressesHash`) |

The question must state that the ruling covers the **whole set**: "Should ALL of the addresses in request #N (count addresses,
list hash H, details in the evidence file) be added to the Council blacklist? Reject if any single address should not be listed."
Answers: `1` = Accept (all), `2` = Reject (none). In `lib/kleros-v2/kleros-sdk` the supported mapping types are `abi/call` (`abi`, `address`, `functionName`, `args`),
`abi/event` (`eventFilter` with indexed `args`), `fetch/ipfs/json` (`ipfsUri`), `json`, `graphql` and `reality`, each with `seek`/`populate`.
So the template can read `disputeToRequestId` and `requests` with `abi/call`, the `RequestCreated` event (filter on the indexed
`disputeID`) with `abi/event`, and the evidence document with `fetch/ipfs/json`. **The templates are registered off-chain and must be
written and registered by the team before deploying this version; the exact JSON was not tested against a live registry.**

### Root history (private tree)
The tree root is recorded **once per `add`/`remove` transaction**, not per address, in a ring of the last 3 roots (`RootRecord { root, appliedAt, supersededAt }`),
so an update is O(1). The zero (empty tree) root and an unchanged root are never recorded. `isKnownRoot(root, maxStaleness)` is true if the root is current or was
superseded at most `maxStaleness` seconds ago (inclusive); `maxStaleness = 0` accepts the current root only. There is no global window: each integrator passes its own
tolerance. `verifyProofAgainstHistoricalRoot(proof, root, maxStaleness)` requires a valid proof AND `isKnownRoot`, so a proof built over a forged tree is rejected.
`getRootHistory()` returns the recorded roots, oldest first, current last; `rootTimestamp(root)` returns `(appliedAt, supersededAt)`.

### Access control
`add`/`remove` are permissionless: anyone can execute them, but only for a request that jurors approved, and only with the exact
addresses and order that were committed. The ruling is the authorization, and its effect is fixed. This removes the owner as a
liveness dependency. The owner keeps only the governance setters below.

### Owner powers
Owner can change `arbitratorExtraData` (court / jurors / dispute kit) and the template IDs; this only affects future disputes.
`arbitrator` and `evidenceModule` are immutable because changing the arbitrator would strand disputes in flight.

## 3. Known limits
- A dispute that never reaches a ruling leaves the request `Pending`. Kleros allows anyone to push periods forward and call
  `executeRuling`, so this should only happen if Kleros itself halts.
- Whole-set ruling: one bad address sinks the request. Split requests accordingly.
- No per-address lock: overlapping requests are allowed, so the same address can be in two disputes at once. The first executed wins, the second
  skips it. A skip means that request's ruling was applied only to the addresses that were still in the old state.
- Someone must send the chunks. If nobody does, an approved request stays `Approved` (the addresses are not listed) and, because execution is
  ordered, so do all requests approved after it. Anyone, including the requester, can finish it; no owner needed.
- Anyone can open a request, and losing requesters forfeit the fee (spam deterrent). No bond/refund logic yet.
- Appeals are funded inside Kleros; Council does nothing special.
- Kleros-gated deployment is Arbitrum only until Kleros V2 is deployed on Ethereum mainnet (planned, see above).

## 4. Deploying
`script/DeployCouncil.s.sol` env vars: `COUNCIL_OWNER`, `KLEROS_CORE`, `KLEROS_EVIDENCE_MODULE`, `KLEROS_COURT_ID`,
`KLEROS_MIN_JURORS`, `KLEROS_DISPUTE_KIT_ID`, `ADD_TEMPLATE_ID`, `REMOVE_TEMPLATE_ID`.
Then ask Kleros to whitelist the Council address if the arbitrable whitelist is enabled.

## 5. Tests
`test/Disputes.t.sol` (requests, rulings, governance), `test/Blacklist.t.sol` (chunk verification, skips, tree) and
`test/Council.e2e.t.sol` (full flows and fuzz) run against `test/mocks/MockKleros.sol` (mock arbitrator with fixed fee + `giveRuling`, mock evidence module).
They cover every revert path (list validation, wrong chunk/order/cursor, closed requests, wrong type), skip behaviour on overlap, and fuzz random
sorted lists, random chunk splits and random overlap. `test/ExecutionOrder.t.sol` covers the ruling-order queue (including the stale-approval scenario and random ruling orders), `test/RootHistory.t.sol` the root ring, and `test/AddressesPerTransaction.t.sol` the transaction gas cap. `test/CouncilFixture.sol` mirrors the private tree layout to compute index hints.
The mock does not run real Kleros periods or appeals; run an Arbitrum Sepolia fork test before mainnet.

## 6. Evidence document format (recommended)
The evidence file referenced by `evidenceURI` is one IPFS JSON document organised **per address**. Jurors judge the set as a whole, but each
address has its own case and its own relation to other blacklisted addresses. Recommended structure (a convention, not enforced on-chain):

```json
{
  "version": 1,
  "summary": "Why this set belongs together (one incident, one cluster).",
  "references": [
    { "requestId": 3, "disputeID": 41, "note": "Earlier request that rejected addr 0xaaa. New evidence below." }
  ],
  "addresses": [
    {
      "address": "0x0000000000000000000000000000000000000100",
      "case": "What this address did, with the transactions that prove it.",
      "evidence": [
        { "type": "tx", "chain": "arbitrum", "hash": "0x...", "note": "Receives funds from the exploit" },
        { "type": "file", "uri": "/ipfs/Qm...", "note": "Trace export" }
      ],
      "relatedTo": [
        { "address": "0x...", "relation": "funded by", "listed": true, "requestId": 2 }
      ],
      "references": [ { "requestId": 3, "disputeID": 41 } ]
    }
  ]
}
```

Rules of thumb:
- `addresses` must contain exactly the on-chain list, in the same strictly ascending order, so that its keccak chain equals `addressesHash`.
- `references` (top level and per address) point to older request ids / dispute ids. **A new request about an already decided address must
  reference the old request in `references`**: changing a closed request means opening a new one that says why. Linking a new address to an
  already blacklisted address is also a new request, with the blacklisted address listed under `relatedTo`.
- Pin the file and keep it stable: jurors and appeals read it by URI.
- Extra evidence from third parties goes through the evidence module as `{"name","description","fileURI"}` and should name the address and
  `requestId` it concerns.
