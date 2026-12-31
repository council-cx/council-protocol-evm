# Council Subgraph

Simple event-first subgraph for [Council](../src/Council.sol).

## What it indexes

- Request lifecycle events (`RequestCreated`, `RequestConsumed`, `AddressRequested`, `AddressSkipped`)
- Blacklist state events (`AddressBlacklisted`, `AddressUnblacklisted`)
- Merkle tree events (`LeafInserted`, `LeafRemoved`, `RootUpdated`)
- Kleros bridge events (`DisputeRequest`, `Ruling`)

## Setup

1. Install dependencies:
   ```bash
   cd subgraph
   bun install
   ```
2. Update the datasource in [subgraph.yaml](./subgraph.yaml):
   - `network`
   - `source.address`
   - `source.startBlock`
3. Generate types and build:
   ```bash
   bun run codegen
   bun run build
   ```

## Deploy (Studio)

```bash
bunx graph auth --studio <DEPLOY_KEY>
bunx graph deploy --studio <SUBGRAPH_SLUG>
```
