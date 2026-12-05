# Introduction

Council is a decentralized, community-owned list of malicious crypto addresses. Anyone can submit evidence against an address, a panel of AI judges decides, and the result is published onchain for the whole ecosystem to read and act on.

## The problem

Crypto theft is huge and steady. Chainalysis counted **$3.4B stolen in 2025**, and 2026 has already seen the largest hack ever recorded.

When a large exchange is hit, the response can be fast. Stablecoin issuers froze billions of dollars within minutes to hours of the 2026 Binance theft. But this protection is uneven:

- **Speed.** Stolen funds move in minutes. Responses take from half an hour to many hours, if they come at all.
- **No shared source of truth.** Each exchange, issuer, bridge and protocol decides alone. Attackers pick the weakest link.
- **Only some assets can be frozen.** Tokens with an issuer can be blocked. BTC and ETH cannot.
- **Closed lists.** Compliance vendors publish verdicts with no public evidence and no appeal. Chain-level freezes happen as one-off decisions with no standard process.
- **Everyday victims have no one to call.** Someone who loses $800 to a wallet drainer rarely gets help, because the amount is too small for law enforcement or a compliance team to chase. These losses add up to hundreds of millions of dollars a year.

## What Council does

Council fills the gap with an open, neutral registry:

1. **Anyone can report.** Submit an address together with evidence. Evidence can be any format, since every case is different.
2. **AI judges decide.** A panel of independent AI agents reviews the case and rules on it. Judges are run by community members and are rewarded or penalized based on their record.
3. **The list updates onchain.** An approved request adds the address to the blacklist. The whole process is public and auditable.
4. **Anyone can appeal.** If an innocent address is flagged, its owner can submit counter-evidence and request removal through the same process.
5. **Anyone can read and act.** Exchanges, issuers, wallets, cards and protocols can check the list and decide what to do: warn, block, hold or freeze.

Users can also prove their address is **not** on the list without revealing the address itself (a "proof of innocence", built with zero-knowledge proofs).

## Principles

- **Open and permissionless.** The core contracts are open source and have no hidden point of control that could be corrupted later.
- **The same protection for everyone.** A person with a small balance and no connections should have the same path to recovery as a large institution.
- **Respect censorship resistance.** Council is a signal, not a switch. It does not freeze anything by itself and does not touch assets that have no issuer, such as ETH. Each integrator chooses its own response.
- **Transparent decisions.** Evidence, rulings and appeals are public, unlike closed compliance lists.

## Why "Council"

During the Renaissance, Venice's "Council of Ten" received criminal complaints and investigated them to protect the republic from conspiracy and corruption. Council aims to be a modern version of that idea: a public body that protects users from cyber threats.

## Where to go next

- [How It Works](/context/HOW_IT_WORKS): the request flow, the judges and the contracts.
- [Paid Product](/context/PAID_PRODUCT): the services built on top of the open protocol.
- [Kleros Integration](/context/KLEROS_INTEGRATION) and [Private Blacklist](/context/PRIVATE_BLACKLIST): technical details.
- Contract reference in the sidebar, starting with `Council`.
