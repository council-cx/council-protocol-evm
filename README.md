# Council Protocol - EVM Contracts

<p align="center">
  <img src="https://raw.githubusercontent.com/council-cx/council.cx/main/public/png/council-hero.png" alt="Council Protocol" width="600" />
</p>

[![License](https://img.shields.io/github/license/council-cx/council-protocol-evm)](https://github.com/council-cx/council-protocol-evm/blob/main/LICENSE)
[![Build Status](https://img.shields.io/github/actions/workflow/status/council-cx/council-protocol-evm/test.yml?branch=main&label=test)](https://github.com/council-cx/council-protocol-evm/actions/workflows/test.yml)
[![Docs](https://img.shields.io/badge/docs-%F0%9F%93%84-yellow)](https://github.com/council-cx/council-protocol-evm)
![X (formerly Twitter) Follow](https://img.shields.io/twitter/follow/councilcx)



A decentralized blacklist system with public registry and private zero-knowledge proof queries. This repository contains the smart contracts for Council Protocol:

- **Council** (`Council.sol`): the main contract. It has a **blacklist** (each add/remove updates both a public mapping for transparent queries and a LeanIMT+ tree for "Proof of Innocence" ZK queries)
- **Dispute Engine** adaptor to Kleros V2 protocol (`src/disputes/`)

Check out the [/context](/context/) directory for detailed technical explanations and design rationale.

## Develop

```bash
forge install

forge fmt

forge test

forge build
```

### Deploy

Chain names `mainnet`, `sepolia` and `arbitrum` resolve through `foundry.toml`.

```bash
$ forge script script/DeployCouncilKleros.s.sol:DeployCouncilKleros     --rpc-url sepolia --private-key $PRIVATE_KEY --broadcast
```

### Verify

Verify the contracts in Etherscan by adding `--verify`:

```bash
# Verify during deployment
forge script script/DeployCouncilKleros.s.sol:DeployCouncilKleros --rpc-url sepolia --private-key $PRIVATE_KEY --broadcast --verify

# Verify an existing deployment
forge verify-contract <council_address> src/Council.sol:Council --chain sepolia --constructor-args <encoded_constructor_args> --watch

# Verify external libraries
forge verify-contract <library_address> lib/zk-kit.solidity/packages/lean-imt-plus/contracts/LeanIMTPlus.sol:LeanIMTPlus --chain sepolia --watch
```
