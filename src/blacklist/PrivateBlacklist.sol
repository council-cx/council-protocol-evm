// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {IBlacklist} from "./IBlacklist.sol";
import {
    LeanIMTPlus,
    LeanIMTPlusData,
    LeanIMTPlusProof
} from "@zk-kit/lean-imt-plus/LeanIMTPlus.sol";

/// @title PrivateBlacklist
/// @notice LeanIMT+ tree of blacklisted addresses for private proofs
/// @dev Mutators are internal so they can only be reached through the
/// access-controlled Blacklist. Zero-value, duplicate and missing-leaf checks
/// are enforced by the LeanIMT+ library.
///
/// Roots: the tree root is recorded once per transaction (`_recordRoot`, called
/// by the Council after its loop), in a ring of the last 3 roots with
/// timestamps. Verifiers choose their own staleness tolerance via
/// `isKnownRoot`.
abstract contract PrivateBlacklist is IBlacklist {
    using LeanIMTPlus for LeanIMTPlusData;

    struct RootRecord {
        uint256 root;
        uint64 appliedAt;
        uint64 supersededAt;
    }

    uint256 private constant NON_MEMBERSHIP_PROOF_TYPE = 1;
    uint256 private constant ROOT_RING_SIZE = 3;

    LeanIMTPlusData private tree;

    /// @dev Ring of the last ROOT_RING_SIZE recorded roots. `currentSlot` is
    /// the newest, valid once `recordedRoots > 0`.
    RootRecord[ROOT_RING_SIZE] private rootRing;
    uint8 private currentSlot;
    uint8 private recordedRoots; // saturates at ROOT_RING_SIZE

    /// @dev Tree update only. Call `_recordRoot` once after all the updates
    // forge-lint: disable-next-item(calls-loop)
    function _add(address addr, uint256 lowLeafIndex) internal {
        uint256 value = uint256(uint160(addr));
        uint256 leafIndex = tree.insert(value, lowLeafIndex);

        // forge-lint: disable-next-line(reentrancy-events)
        emit LeafInserted(leafIndex, tree.root());
    }

    /// @dev Tree update only. Call `_recordRoot` once after all the updates
    // forge-lint: disable-next-item(calls-loop)
    function _remove(address addr, uint256 predecessorIndex) internal {
        uint256 value = uint256(uint160(addr));

        uint256 leafIndex = tree.indexOf(value);
        tree.remove(value, predecessorIndex);

        // forge-lint: disable-next-line(reentrancy-events)
        emit LeafRemoved(leafIndex, tree.root());
    }

    /// @dev Records the tree root as the new current root. Intermediate roots
    /// of a transaction are never observable, so only this one is recorded.
    /// Does nothing if the root is the empty tree's (zero) or did not
    /// change. O(1): the oldest record of the ring is overwritten.
    function _recordRoot() internal {
        uint256 newRoot = tree.root();
        uint256 oldRoot = _currentRoot();

        if (newRoot == 0 || newRoot == oldRoot) {
            return;
        }

        // casting to 'uint64' is safe because block timestamps fit in uint64 in
        // production.

        // forge-lint: disable-next-line(unsafe-typecast)
        uint64 currentTimestamp = uint64(block.timestamp);

        uint256 slot = 0;
        if (recordedRoots > 0) {
            rootRing[currentSlot].supersededAt = currentTimestamp;
            slot = (currentSlot + 1) % ROOT_RING_SIZE;
        }

        rootRing[slot] = RootRecord({
            root: newRoot, appliedAt: currentTimestamp, supersededAt: 0
        });

        // casting to 'uint8' is safe because `slot` is modulo ROOT_RING_SIZE
        // (3), so it is always 0..2.

        // forge-lint: disable-next-line(unsafe-typecast)
        currentSlot = uint8(slot);

        if (recordedRoots < ROOT_RING_SIZE) {
            recordedRoots++;
        }

        // forge-lint: disable-next-line(reentrancy-events)
        emit RootUpdated(newRoot, oldRoot);
    }

    /// @notice Verify a non-membership proof against the current root
    function verifyNonMembershipProof(LeanIMTPlusProof memory proof)
        external
        view
        override
        returns (bool)
    {
        return _verifyProofAgainstRoot(proof, _currentRoot());
    }

    /// @notice Verify a non-membership proof against a recorded root that was
    /// superseded at most `maxStaleness` seconds ago (0 = current root only). A
    /// root that was never recorded is rejected.
    function verifyProofAgainstHistoricalRoot(
        LeanIMTPlusProof memory proof,
        uint256 historicalRoot,
        uint256 maxStaleness
    ) external view override returns (bool) {
        return _verifyProofAgainstRoot(proof, historicalRoot)
            && _isKnownRoot(historicalRoot, maxStaleness);
    }

    /// @notice Whether `root` was recorded and is within the caller's
    /// tolerance: it is the current root, or it was superseded at most
    /// `maxStaleness` seconds ago (inclusive). Every integrator passes its own
    /// tolerance;
    /// 0 accepts the current root only.
    function isKnownRoot(uint256 root, uint256 maxStaleness)
        external
        view
        override
        returns (bool)
    {
        return _isKnownRoot(root, maxStaleness);
    }

    /// @notice When `root` became current and when it stopped being current (0
    /// while it is current). Both are 0 for a root that is not in the ring.
    function rootTimestamp(uint256 root)
        external
        view
        override
        returns (uint64 appliedAt, uint64 supersededAt)
    {
        if (root == 0) {
            return (0, 0);
        }

        for (uint256 age = 0; age < recordedRoots; age++) {
            RootRecord storage record = _recordFromNewest(age);

            if (record.root == root) {
                return (record.appliedAt, record.supersededAt);
            }
        }
    }

    function getRoot() external view override returns (uint256) {
        return _currentRoot();
    }

    /// @notice The recorded roots still in the ring (at most 3): oldest first,
    /// the current root last.
    function getRootHistory()
        external
        view
        override
        returns (uint256[] memory history)
    {
        history = new uint256[](recordedRoots);

        for (uint256 age = 0; age < history.length; age++) {
            history[history.length - 1 - age] = _recordFromNewest(age).root;
        }
    }

    /// @notice Number of active leaves in the tree
    function getBlacklistSize() external view override returns (uint256) {
        return tree.size;
    }

    function _verifyProofAgainstRoot(
        LeanIMTPlusProof memory proof,
        uint256 root
    ) internal pure returns (bool) {
        if (proof.proofType != NON_MEMBERSHIP_PROOF_TYPE) {
            revert InvalidProofType();
        }

        return LeanIMTPlus.verifyProof(proof) && proof.root == root;
    }

    function _isKnownRoot(uint256 root, uint256 maxStaleness)
        private
        view
        returns (bool)
    {
        if (root == 0) {
            return false;
        }

        for (uint256 age = 0; age < recordedRoots; age++) {
            RootRecord storage record = _recordFromNewest(age);

            if (record.root != root) {
                continue;
            }

            // A root can sit twice in the ring (A, B, A): any record of it
            // inside the tolerance is enough.
            if (record.supersededAt == 0) {
                return true;
            }

            // maxStaleness 0 means current root only, even within the block
            // that superseded the root. supersededAt <= block.timestamp always,
            // so the subtraction cannot underflow.

            // forge-lint: disable-next-item(block-timestamp)
            if (
                maxStaleness != 0
                    && block.timestamp - record.supersededAt <= maxStaleness
            ) {
                return true;
            }
        }

        return false;
    }

    function _currentRoot() private view returns (uint256) {
        return recordedRoots == 0 ? 0 : rootRing[currentSlot].root;
    }

    /// @dev age 0 = current record, 1 = before it, and so on. age<recordedRoots
    function _recordFromNewest(uint256 age)
        private
        view
        returns (RootRecord storage)
    {
        return rootRing[(currentSlot + ROOT_RING_SIZE - age) % ROOT_RING_SIZE];
    }
}
