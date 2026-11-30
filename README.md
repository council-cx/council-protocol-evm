# Council Protocol - EVM Contracts

A decentralized blacklist system with public registry and private zero-knowledge proof queries.

## Overview

This repository contains the smart contracts for Council Protocol:

- **Public Blacklist** (`Blacklist.sol`): Simple transparent registry of malicious addresses
- **Private Blacklist** (`PrivateBlacklist.sol`): ZK-based "Proof of Innocence" system using LeanIMT+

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

### Blacklist (Public)
- Simple mapping-based registry
- Admin can add/remove addresses
- Anyone can query if an address is blacklisted

### PrivateBlacklist (ZK-Private)
- Uses Incremental Merkle Tree Plus (LeanIMT+) with Poseidon hashing
- Maintains root history (100 recent roots) for temporal proof verification
- Supports non-membership proofs via Groth16 SNARKs (off-chain)
- Removed addresses replaced with placeholder to maintain tree structure

**See [Implementation Details](#implementation-details) below.**

## Implementation Details

### Architecture
```
Public Access (Transparent)        Private Access (Encrypted)
├─ Blacklist.sol                   ├─ PrivateBlacklist.sol
│  - mapping (address => bool)     │  - LeanIMT+ merkle tree
│  - Real-time queries              │  - Non-membership proofs
│  - Full address visibility        │  - Zero-knowledge privacy
└─ Open to anyone                  └─ Off-chain proof generation
```

### Key Features

✅ **Currently Implemented:**
- LeanIMT+ tree management (insertion, removal, root tracking)
- Root history for temporal proof verification
- Access control (admin-only mutations)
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
privateBlacklist.addToBlacklist(addressToBlacklist, lowLeafIndex);

// Get current root for client-side proof generation
uint256 root = privateBlacklist.getRoot();
uint256[] memory history = privateBlacklist.getRootHistory();

// Verify proof (once Groth16 integration complete)
bool isValid = privateBlacklist.verifyNonMembershipProof(proof);
```

### Tree Operations

| Operation | Gas | Notes |
|-----------|-----|-------|
| Add address | ~100-200k | First insertion costs more (tree creation) |
| Remove address | ~100-150k | Replaces with placeholder, no restructuring |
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

### Deploy

```shell
$ forge script script/Counter.s.sol:CounterScript --rpc-url <your_rpc_url> --private-key <your_private_key>
```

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
