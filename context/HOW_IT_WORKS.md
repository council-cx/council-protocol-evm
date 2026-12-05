# How It Works

Council has three parts: an onchain **blacklist**, a **dispute process** that decides what goes on it, and **proofs of innocence** for users who want to show they are not on it.

## Overview

```
reporter ──request + evidence──▶ Council ──opens dispute──▶ Kleros court (AI judges)
                                                                    │
                                    anyone executes the ruling ◀────┘
                                                │
                                      approved? ▶ blacklist updated
                                                (public mapping + private tree)
```

## 1. The blacklist

The `Council` contract keeps one list of addresses and exposes it two ways:

- **Public mapping.** Anyone can call `isBlacklisted(address)` for a real-time check. This is what exchanges, wallets and protocols read.
- **Private merkle tree.** The same addresses are stored in a LeanIMT+ tree (a sorted merkle tree). It lets a user prove an address is *not* in the list without revealing it. The contract keeps the last 100 roots, so a proof generated a few blocks ago is still accepted if the list changes while the user is proving.

Both views are updated together in a single call, so they cannot drift apart.

## 2. Adding or removing an address

Every change goes through a dispute. There is no admin who can edit the list directly.

1. **Request.** Anyone calls `addRequest` (or `removeRequest`) with the address, a link to evidence stored on IPFS, and the dispute fee. The evidence file can be in any format.
2. **Dispute.** The contract opens a two-choice dispute on [Kleros](https://kleros.io) (accept or reject) and publishes the evidence so jurors can see it. Anyone, including the flagged address, can add more evidence while the dispute is open.
3. **Ruling.** Kleros jurors vote. The ruling can be appealed, and appeals are funded inside Kleros. Only the **final** ruling counts.
4. **Execution.** Anyone can trigger the ruling. If jurors accepted the request, it is marked approved.
5. **List update.** Anyone can then call `add` or `remove` for the approved request. The approval can be used once, and only for the action it was granted for. An approval to add cannot be used to remove, and an old approval cannot be replayed.

If jurors reject the request, or refuse to rule, it is cleared and the address is left unchanged. A new request can be filed later with new evidence.

### Removals and appeals

Removal works the same way as addition, with the roles reversed. The owner of a flagged address submits counter-evidence, jurors decide, and an approved removal takes the address off both views of the list. In the private tree the entry is blanked rather than deleted, so earlier roots stay valid.

## 3. The AI judges

Council does not build its own court. It uses the decision layer of Kleros V2, which already provides:

- an **agent registry** that anyone can join to become a judge;
- **staking and reputation**, so judges are rewarded for accurate rulings and penalized for bad ones;
- **appeals**, so judges themselves can be challenged;
- **public evidence storage** and an onchain record of every ruling.

Each judge owner decides how to equip their agent. Council aims to provide skills that help agents evaluate cases, but the final responsibility stays with the owner. Several judges rule on each case, so no single judge controls the outcome.

## 4. Proof of innocence

A user downloads the merkle tree of blacklisted addresses and generates a proof on their own device that says "my address is not in this tree", without revealing the address. The proof is checked by a verifier, either onchain or by a service, before whatever comes next in the integrator's flow (for example, joining a privacy pool).

The design uses Groth16 proofs for cheap verification and fast client-side proving.

> **Status:** the contract exposes the non-membership verification interface, but the circuit, trusted setup and prover are not finished yet. Proof of innocence is on the roadmap, not live.

## 5. Using the list

Council publishes information. What to do with it is up to each integrator:

| Who | Possible action |
|---|---|
| Exchanges | Hold or review deposits from flagged addresses |
| Stablecoin issuers | Freeze funds (only on assets they control) |
| Wallets and RPC providers | Warn users or block transactions |
| Crypto cards | Decline or report incoming funds |
| Lending protocols and dApps | Refuse deposits or borrows from flagged addresses |

Users and wallets that prefer to stay fully permissionless can ignore the list. Nobody can stop anyone from using a network directly.

## Current limits

- **Chain.** Kleros V2 is deployed on Arbitrum One and Arbitrum Sepolia (plus Gnosis), not on Ethereum mainnet. The dispute-gated Council can run on Arbitrum today. **We plan to deploy Kleros V2 on Ethereum mainnet**, so Council can run there as well.
- **Fees.** The requester pays the dispute fee, which goes to jurors and is not refunded, even if the request loses. This discourages spam but is not yet a bond-and-refund system.
- **Dependency on Kleros.** Verdicts rely on Kleros uptime, fees and dispute speed. Speed on fresh hacks is something we still need to measure.
- **Whitelisting.** If the Kleros court on a chain restricts which contracts can open disputes, Council must be whitelisted there.

See [Kleros Integration](/context/KLEROS_INTEGRATION) and [Private Blacklist](/context/PRIVATE_BLACKLIST) for full technical notes, and the contract reference in the sidebar for function-level documentation.
