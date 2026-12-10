# Private Blacklist with Zero-Knowledge Proofs

## Overview

The Private Blacklist system allows users to prove their address is **not** blacklisted without revealing the address itself. This implements "Proof of Innocence" as described in the technical proposal.

## Architecture

### Two-Layer System

The blacklist is the single source of truth. `add` / `remove` are gated by Kleros: they only succeed for a request that Kleros jurors approved (see [Kleros Integration](/context/KLEROS_INTEGRATION)). Anyone can execute an approved request; nobody can edit the list directly. Each call updates both views:

1. **Public mapping** (`isBlacklisted`)
   - Anyone can query if an address is blacklisted
   - Public, transparent, used for real-time checks

2. **Private LeanIMT+ tree**
   - Uses Incremental Merkle Tree Plus (LeanIMT+) to manage addresses as a merkle tree
   - Maintains a 3-root history with timestamps for proofs against recent states
   - Supports ZK non-membership proofs
   - Used for private queries without revealing queried address

## How It Works

### Tree Structure

The `Blacklist` contract uses `LeanIMTPlus` to maintain a sorted linked list of blacklisted addresses as a merkle tree:

```
Root
├── Node
│   ├── Node
│   │   ├── Leaf(addr1)
│   │   └── Leaf(addr2)
│   └── Node
│       └── Leaf(addr3)
└── Node
    └── ...
```

Each leaf contains:
- `value`: The address (as uint256)
- `nextValue`: The next address in sorted order (linked list)

### Key Operations

#### Adding an Address

```solidity
add(address _addr, uint256 lowLeafIndex)
```

The `lowLeafIndex` is the physical index of the predecessor leaf (the leaf whose `nextValue` will point to the new address). This must be calculated off-chain by:

1. Sorting existing addresses
2. Finding where the new address fits
3. Identifying the predecessor's leaf index

**Example**: If tree has addresses [0x100, 0x300], adding 0x200:
- lowLeafIndex = index of leaf containing 0x100 (since 0x100 < 0x200 < 0x300)

#### Removing an Address

```solidity
remove(address _addr, uint256 predecessorIndex)
```

The public mapping entry is cleared and the leaf is tombstoned (`{0, 0}`) via LeanIMT+ `remove`; the predecessor is relinked to the removed leaf's `nextValue`. This:
- Keeps Merkle positions stable (no shifting or rebalancing)
- Leaves older roots recognisable for as long as they stay in the 3-root ring
- Never reuses the slot

#### Verifying Proofs

```solidity
verifyNonMembershipProof(LeanIMTPlusProof memory proof) returns (bool)
```

Verifies that a user's proof is valid against the current tree root. The proof claims the user's address is **not** in the tree.

Optionally verify against a recent root:
```solidity
verifyProofAgainstHistoricalRoot(LeanIMTPlusProof memory proof, uint256 historicalRoot, uint256 maxStaleness)
```

This accepts proofs generated against an older tree state, accommodating delays in proof generation. Each integrator picks its own `maxStaleness` in seconds; the contract hardcodes no window. `maxStaleness = 0` accepts the current root only.

## Root History Management

The contract keeps a ring of the 3 most recent roots, each with timestamps:

- **`RootRecord`**: `{ root, appliedAt, supersededAt }`. `supersededAt` is zero while the root is current.
- **`getRoot()`** returns the current root and **`getRootHistory()`** returns up to 3 roots, oldest first, current last.
- **`rootTimestamp(root)`** returns `(appliedAt, supersededAt)`.
- **`isKnownRoot(root, maxStaleness)`** is true when the root is current, or was superseded at most `maxStaleness` seconds ago and is still in the ring.
- A root is recorded once per transaction (`RootUpdated(newRoot, oldRoot)`), even when one `add` inserts several addresses.

A count alone does not bound time, so the timestamps matter: an address added after a root was superseded must not keep using a clean proof from that root. Integrators that want tight security use `maxStaleness = 0`.

This handles the scenario where:
1. User downloads tree and starts proof generation
2. During generation, new addresses are added/removed (root changes)
3. User can prove against any recent root without invalidating the proof

## Synchronization with Public Blacklist

The contracts are independent but coordinate:

```
Public Blacklist                Private Blacklist
    isBlacklisted[addr]      ←→     Merkle Tree
         (simple)                   (cryptographic)

Same addresses, different queries
```

Operational workflow:
1. **Detection**: Address is flagged as malicious and a request with evidence is filed
2. **Ruling**: Kleros jurors approve the request
3. **Addition**: Anyone calls `add` for the approved request, which updates the public mapping and the merkle tree atomically
4. **Off-chain Sync**: Off-chain service reads the new root and leaf indices
5. **Off-chain Generation**: Users can now download tree and generate proofs
6. **Verification**: Users submit proofs to `Blacklist`

## ZK Proof System (Circom/Groth16)

### Not Yet Implemented

The contract exposes the proof verification interface but requires:

1. **Circom Circuit** (`blacklist.circom`)
   ```circom
   pragma circom 2.0;
   include "circuits/lean-imt-plus/non-membership-proof.circom";

   template BlacklistProofOfInnocence() {
     signal input address;
     signal input leafValue;
     signal input leafNextValue;
     signal input leafIndex;
     signal input siblings[DEPTH];
     signal input root;

     // Prove: address < leafValue < root (non-membership)
     // And: Merkle path from leaf to root is valid
   }
   ```

2. **Powers of Tau Ceremony**
   - Run using p0tion or cabure for community-trusted setup
   - Generates `.zkey` (proving key) and `.wasm` (witness generator)

3. **Off-chain Prover**
   ```typescript
   import { buildWitness, groth16 } from "snarkjs";

   const proof = await groth16.fullProve(
     {
       address: userAddress,
       leafValue: predecessorValue,
       leafNextValue: successorValue,
       leafIndex: leafIndex,
       siblings: merkleProof,
       root: tree.root()
     },
     "circuit.wasm",
     "circuit.zkey"
   );
   ```

4. **Contract Verifier**
   - Generated by `snarkjs` from the `.zkey`
   - Verifies Groth16 proofs on-chain
   - Can be standalone or integrated into `Blacklist`

## Integration Guide

### For Verifier Integration

Update `Blacklist` to integrate the Groth16 verifier:

```solidity
import {Groth16Verifier} from "./verifiers/BlacklistVerifier.sol";

contract Blacklist {
    Groth16Verifier public verifier;

    function verifyZKProof(
        uint[2] calldata pA,
        uint[2][2] calldata pB,
        uint[2] calldata pC,
        uint[2] calldata pubSignals
    ) external view returns (bool) {
        return verifier.verifyProof(pA, pB, pC, pubSignals);
    }
}
```

### For Multiple Tree Sizes

> **Superseded (research, not yet adopted):** measurements show per-size circuits are not worth their artifact and ceremony cost, and this design does not scale past roughly 10M addresses. See [Scaling the Private Blacklist](/context/PRIVATE_BLACKLIST_SCALING).

As mentioned in the proposal, create separate circuits for different tree sizes:

```
circuits/
├── blacklist-5.circom    // 5 addresses
├── blacklist-10.circom   // 10 addresses
├── blacklist-20.circom   // 20 addresses
└── blacklist-100.circom  // 100 addresses
```

Each has different depth and proves against the appropriate tree size.

## Security Considerations

### Tree Integrity
- LeanIMTPlus uses domain-separated Poseidon hashes
- Leaf hashes include `TAG_LEAF` for domain separation
- Internal nodes use different hash function (PoseidonT3 vs PoseidonT4)

### Proof Validity
- Non-membership proofs require proof of predecessor's correctness
- Root must be accepted by `isKnownRoot(root, maxStaleness)`
- Stateless verification without tree pinning will accept attacker-crafted roots

### Post-Quantum
- Current system uses Groth16 (not post-quantum)
- PQ risk is primarily false validation, not HNDL attacks
- Migration path ready when better methods emerge

## Operational Requirements

### Off-Chain Services Needed

1. **Tree Manager**
   - Maintains synchronized copy of tree
   - Provides API for downloading tree snapshots
   - Tracks root history

2. **Proof Generator**
   - Receives address from user
   - Generates non-membership proof locally
   - Returns proof for submission

3. **Execution Helper**
   - Computes `lowLeafIndex` / `predecessorIndex` for approved requests
   - Submits `add` / `remove` once Kleros has approved a request
   - Tracks root history

### Gas Optimization

Adding an address:
- First insertion: ~200k gas (tree structure creation)
- Subsequent: ~100k-150k gas (tree updates)

Removing (by replacement):
- ~100k-150k gas (tree update)

Proof verification:
- ~300k-400k gas on-chain (Groth16 verification)

## Testing

Run tests:
```bash
forge test --match-contract BlacklistTest -vv
```

Tests cover:
- ✅ Adding addresses
- ✅ Removing addresses  
- ✅ Root updates
- ✅ Root history
- ✅ Access control
- ⚠️ Full proof verification (requires Circom circuit)

## Future Enhancements

1. **Rotortree Optimization**: Evaluate n-ary trees for faster updates
2. **Batch Operations**: Add `removeMany` for efficient bulk operations
3. **Different Hashing**: Support alternative Poseidon variants
4. **Rollup Integration**: Deploy on L2 for reduced costs
5. **Privacy Pool**: Combine with privacy pool for user privacy

## References

- [LeanIMT+ Paper](https://github.com/zk-kit/zk-kit.solidity)
- [Poseidon Hash](https://www.poseidon-hash.info/)
- [Groth16](https://arxiv.org/abs/1604.00311)
- [p0tion Setup Ceremony](https://github.com/privacy-scaling-explorations/p0tion)
