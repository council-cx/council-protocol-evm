# Council Protocol - EVM Contracts

A decentralized blacklist system with public registry and private zero-knowledge proof queries.

## Overview

This repository contains the smart contracts for Council Protocol:

- **Blacklist** (`Blacklist.sol`): single source of truth. Each add/remove updates both a public mapping (transparent queries) and a LeanIMT+ tree ("Proof of Innocence" ZK queries)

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

### Blacklist
- Public `isBlacklisted` mapping: anyone can query if an address is blacklisted
- Owner (OpenZeppelin `Ownable`) can `add` / `remove` addresses; both update the mapping and the tree
- Uses Incremental Merkle Tree Plus (LeanIMT+) with Poseidon hashing
- Maintains root history (100 recent roots) for temporal proof verification
- Supports non-membership proofs via Groth16 SNARKs (off-chain)
- Removed addresses are tombstoned in the tree via LeanIMT+ `remove`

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
blacklist.add(addressToBlacklist, lowLeafIndex);

// Get current root for client-side proof generation
uint256 root = blacklist.getRoot();
uint256[] memory history = blacklist.getRootHistory();

// Verify proof (once Groth16 integration complete)
bool isValid = blacklist.verifyNonMembershipProof(proof);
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
| `BLACKLIST_OWNER` | Address that owns the deployed `Blacklist` |
| `MAINNET_RPC_URL`, `SEPOLIA_RPC_URL`, `ARBITRUM_RPC_URL` | RPC endpoints (see `[rpc_endpoints]` in `foundry.toml`) |
| `ETHERSCAN_API_KEY` | Etherscan API V2 key, used for Ethereum, Sepolia and Arbiscan verification |
| `PRIVATE_KEY` | Deployer key (prefer `cast wallet import` and `--account <name>`) |

`.env` is git-ignored; only `.env.example` is tracked.

### Deploy

Chain names `mainnet`, `sepolia` and `arbitrum` resolve through `foundry.toml`.

```shell
$ forge script script/DeployBlacklist.s.sol:DeployBlacklist     --rpc-url sepolia --private-key $PRIVATE_KEY --broadcast
```

### Verify

Verify during deployment by adding `--verify`:

```shell
$ forge script script/DeployBlacklist.s.sol:DeployBlacklist     --rpc-url sepolia --private-key $PRIVATE_KEY --broadcast --verify
```

Or verify an existing deployment (the constructor argument is the owner address):

```shell
$ forge verify-contract <blacklist_address> src/Blacklist.sol:Blacklist     --chain sepolia     --constructor-args $(cast abi-encode "constructor(address)" $BLACKLIST_OWNER)     --watch
```

`Blacklist` links the external `LeanIMTPlus` library, which the deploy script deploys alongside it. Verify the library too, using the address from the broadcast file in `broadcast/DeployBlacklist.s.sol/<chain_id>/run-latest.json`:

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
