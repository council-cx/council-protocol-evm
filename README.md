# Council Protocol - EVM Contracts

A decentralized blacklist system with public registry and private zero-knowledge proof queries.

## Overview

This repository contains the smart contracts for Council Protocol:

- **Council** (`Council.sol`): the main contract. It has a **blacklist** (each add/remove updates both a public mapping for transparent queries and a LeanIMT+ tree for "Proof of Innocence" ZK queries) and a **dispute engine** adaptor to Kleros V2 (`src/disputes/`)

Users can prove their address is **not** blacklisted without revealing the address itself.

## Quick Start

```bash
# Install dependencies
npm install
forge install

# Run tests
forge test

# Build
forge build
```

## Contracts

### Blacklist (`src/blacklist/`)
- Public `isBlacklisted` mapping: anyone can query if an address is blacklisted
- Owner (OpenZeppelin `Ownable`) can `add` / `remove` addresses; both update the mapping and the tree
- Uses Incremental Merkle Tree Plus (LeanIMT+) with Poseidon hashing
- Maintains root history (100 recent roots) for temporal proof verification
- Supports non-membership proofs via Groth16 SNARKs (off-chain)
- Removed addresses are tombstoned in the tree via LeanIMT+ `remove`

### Disputes (`src/disputes/`)
- `addRequest` / `removeRequest` open a Kleros V2 dispute (fee in `msg.value`) with an IPFS evidence path
- `Council.add` / `remove` only succeed after jurors ruled in favour of the matching request; the ruling is consumed
- Kleros V2 is only deployed on Arbitrum One / Arbitrum Sepolia

**See [Implementation Details](#implementation-details) below.**

## Implementation Details

### Architecture
```
Public Access (Transparent)        Private Access (Encrypted)
├─ PublicBlacklist.sol (mapping)   ├─ PrivateBlacklist.sol (tree)
│  - mapping (address => bool)     │  - LeanIMT+ merkle tree
│  - Real-time queries              │  - Non-membership proofs
│  - Full address visibility        │  - Zero-knowledge privacy
└─ Open to anyone                  └─ Off-chain proof generation
```

### Key Features

✅ **Currently Implemented:**
- LeanIMT+ tree management (insertion, removal, root tracking)
- Root history for temporal proof verification
- Access control (owner-only mutations via OpenZeppelin `Ownable`)
- 7 comprehensive tests (all passing)
- Proper handling of removed addresses via replacement

⏳ **Next Phase:**
- Circom circuits for non-membership proofs
- Groth16 verifier contract generation
- Off-chain proof generation service
- Powers of Tau ceremony (p0tion/cabure)

### Usage Example

```solidity
// Add address to private blacklist
council.addRequest{value: fee}(addressToBlacklist, "/ipfs/Qm...");
// ...after Kleros jurors rule in favour:
council.add(addressToBlacklist, lowLeafIndex);

// Get current root for client-side proof generation
uint256 root = council.getRoot();
uint256[] memory history = council.getRootHistory();

// Verify proof (once Groth16 integration complete)
bool isValid = council.verifyNonMembershipProof(proof);
```

### Tree Operations

| Operation | Gas | Notes |
|-----------|-----|-------|
| Add address | ~100-200k | First insertion costs more (tree creation) |
| Remove address | ~100-150k | Tombstones leaf, no restructuring |
| Verify proof | ~300-400k | Groth16 on-chain verification (not yet integrated) |

### Dependencies

- `forge-std`: Testing framework
- `zk-kit.solidity`: LeanIMT+ implementation
  - `lean-imt-plus`: Core tree logic
  - `poseidon-solidity`: Cryptographic hashing
  
Install with:
```bash
npm install poseidon-solidity
forge install
```

## Foundry

**Foundry is a blazing fast, portable and modular toolkit for Ethereum application development written in Rust.**

Foundry consists of:

- **Forge**: Ethereum testing framework (like Truffle, Hardhat and DappTools).
- **Cast**: Swiss army knife for interacting with EVM smart contracts, sending transactions and getting chain data.
- **Anvil**: Local Ethereum node, akin to Ganache, Hardhat Network.
- **Chisel**: Fast, utilitarian, and verbose solidity REPL.

## Documentation

https://book.getfoundry.sh/

## Usage

### Build

```shell
$ forge build
```

### Test

```shell
$ forge test
```

### Format

```shell
$ forge fmt
```

### Gas Snapshots

```shell
$ forge snapshot
```

### Anvil

```shell
$ anvil
```

### Configure

```shell
$ cp .env.example .env   # then fill in the values
```

| Variable | Purpose |
| --- | --- |
| `COUNCIL_OWNER` | Address that owns the deployed `Council` |
| `KLEROS_CORE`, `KLEROS_EVIDENCE_MODULE` | Kleros V2 arbitrator and evidence module (Arbitrum only) |
| `KLEROS_COURT_ID`, `KLEROS_MIN_JURORS`, `KLEROS_DISPUTE_KIT_ID` | Encoded into the arbitrator extra data |
| `ADD_TEMPLATE_ID`, `REMOVE_TEMPLATE_ID` | Dispute template ids from `DisputeTemplateRegistry` |
| `MAINNET_RPC_URL`, `SEPOLIA_RPC_URL`, `ARBITRUM_RPC_URL` | RPC endpoints (see `[rpc_endpoints]` in `foundry.toml`) |
| `ETHERSCAN_API_KEY` | Etherscan API V2 key, used for Ethereum, Sepolia and Arbiscan verification |
| `PRIVATE_KEY` | Deployer key (prefer `cast wallet import` and `--account <name>`) |

`.env` is git-ignored; only `.env.example` is tracked.

### Deploy

Chain names `mainnet`, `sepolia` and `arbitrum` resolve through `foundry.toml`.

```shell
$ forge script script/DeployCouncil.s.sol:DeployCouncil     --rpc-url sepolia --private-key $PRIVATE_KEY --broadcast
```

### Verify

Verify during deployment by adding `--verify`:

```shell
$ forge script script/DeployCouncil.s.sol:DeployCouncil     --rpc-url sepolia --private-key $PRIVATE_KEY --broadcast --verify
```

Or verify an existing deployment (take the ABI-encoded constructor arguments from the broadcast file):

```shell
$ forge verify-contract <council_address> src/Council.sol:Council     --chain sepolia     --constructor-args <encoded_constructor_args>     --watch
```

`Council` links the external `LeanIMTPlus` library, which the deploy script deploys alongside it. Verify the library too, using the address from the broadcast file in `broadcast/DeployCouncil.s.sol/<chain_id>/run-latest.json`:

```shell
$ forge verify-contract <library_address>     lib/zk-kit.solidity/packages/lean-imt-plus/contracts/LeanIMTPlus.sol:LeanIMTPlus     --chain sepolia --watch
```

For Arbitrum use `--chain arbitrum` / `--rpc-url arbitrum`.

### Cast

```shell
$ cast <subcommand>
```

### Help

```shell
$ forge --help
$ anvil --help
$ cast --help
```
