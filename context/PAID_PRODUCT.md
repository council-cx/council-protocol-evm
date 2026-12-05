# Paid Product

The Council **protocol** is free, open source and permissionless. Anyone can submit evidence, appeal, run a judge or read the list directly from the chain, with no account and no fee to Council.

What Council **sells** is the tooling around it: a fast, reliable way for organizations to read the list and act on it, so they do not have to build and run that infrastructure themselves.

> In short: the protocol is the public good. The products are the infrastructure on top.

## What stays free

- The onchain blacklist and its add/remove process.
- The dispute and appeal flow.
- Reading the list onchain, publicly or through proofs of innocence.
- Running an AI judge.

If Council disappeared tomorrow, the list would keep working.

## What you can buy

### Monitoring and API access

For organizations that need data at the speed of their operations. **$1,200 per month** for API access.

- **Query API.** Look up addresses and read list data through simple endpoints.
- **Event-driven alerts.** Get notified when your product interacts with a flagged address.
- **Configurable rules.** Set category severities and thresholds, so different kinds of flags trigger different actions.
- **Frontend integration.** Plug the list into dApp frontends. Onchain checks can stay censorship-resistant.

Because the list and every ruling are public, customers can offer their own users transparent monitoring: they can show exactly why an address was flagged.

### Website to report a hack

A website where victims can file a report and attach evidence without needing to interact with contracts directly. It is a convenience layer over the open protocol, which can always be used directly.

## Who it is for

| Phase | Customers | Typical use |
|---|---|---|
| 1 | Exchanges, stablecoin issuers | Screen deposits, freeze stolen funds in time on assets they control |
| 2 | RPC providers, wallets, crypto cards | Warn or block at the entry points |
| 3 | dApps and lending protocols | Refuse deposits and borrows from flagged addresses |

Council works with, not against, existing compliance and transaction-monitoring providers. It adds a public, auditable source of verdicts that they and their customers can use.

## What it does not do

- It does not freeze or censor anything by itself. Customers choose their own response.
- It does not take action on assets that have no issuer, such as ETH, or on the network itself.
- A flag is a caution signal, not a legal finding.

## Ideas for the future

These are directions we are exploring. They are not commitments, and we may not build all of them.

- Real-time transaction monitoring (KYT) that follows malicious flows as they happen.
- Reports ready to submit to local authorities.
- Investigations to help identify where a malicious actor came from.
- Exploit detection and prevention tools, including a security dashboard and onchain controls such as freezes and timelocks where they apply.

## Get in touch

Visit [council.cx](https://www.council.cx/) or follow [@councilcx](https://x.com/councilcx).
