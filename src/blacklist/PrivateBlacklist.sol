// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {LeanIMTPlus, LeanIMTPlusData, LeanIMTPlusProof} from "@zk-kit/lean-imt-plus/LeanIMTPlus.sol";
import {IBlacklist} from "./IBlacklist.sol";

/// @title PrivateBlacklist
/// @notice LeanIMT+ tree of blacklisted addresses for private, ZK-based non-membership proofs.
/// @dev Mutators are internal so they can only be reached through the access-controlled Blacklist.
/// Zero-value, duplicate and missing-leaf checks are enforced by the LeanIMT+ library.
abstract contract PrivateBlacklist is IBlacklist {
    using LeanIMTPlus for LeanIMTPlusData;

    uint256 private constant ROOT_HISTORY_SIZE = 100;

    LeanIMTPlusData private tree;

    uint256 public currentRoot;
    uint256[] public rootHistory;

    // PRIVATE signature: takes the LeanIMT+ predecessor index
    function _add(address addr, uint256 lowLeafIndex) internal {
        uint256 value = uint256(uint160(addr));

        uint256 oldRoot = tree.root();
        tree.insert(value, lowLeafIndex);
        uint256 newRoot = tree.root();

        _updateRoot(newRoot, oldRoot);
        emit LeafInserted(tree.indexOf(value), newRoot);
    }

    // PRIVATE signature: takes the LeanIMT+ predecessor index
    function _remove(address addr, uint256 predecessorIndex) internal {
        uint256 value = uint256(uint160(addr));

        uint256 oldRoot = tree.root();
        uint256 leafIndex = tree.indexOf(value);
        tree.remove(value, predecessorIndex);
        uint256 newRoot = tree.root();

        _updateRoot(newRoot, oldRoot);
        emit LeafRemoved(leafIndex, newRoot);
    }

    /// @notice Verify a non-membership proof against the current root
    function verifyNonMembershipProof(LeanIMTPlusProof memory proof) external view override returns (bool) {
        return _verifyProofAgainstRoot(proof, currentRoot);
    }

    /// @notice Verify a non-membership proof against a historical root
    function verifyProofAgainstHistoricalRoot(LeanIMTPlusProof memory proof, uint256 historicalRoot)
        external
        pure
        override
        returns (bool)
    {
        return _verifyProofAgainstRoot(proof, historicalRoot);
    }

    function getRoot() external view override returns (uint256) {
        return currentRoot;
    }

    function getRootHistory() external view override returns (uint256[] memory) {
        return rootHistory;
    }

    /// @notice Number of active leaves in the tree
    function getBlacklistSize() external view override returns (uint256) {
        return tree.size;
    }

    function _verifyProofAgainstRoot(LeanIMTPlusProof memory proof, uint256 root) internal pure returns (bool) {
        // Proof type 1 is non-membership proof
        require(proof.proofType == 1, "Invalid proof type, expected non-membership proof");
        return LeanIMTPlus.verifyProof(proof) && proof.root == root;
    }

    function _updateRoot(uint256 newRoot, uint256 oldRoot) internal {
        currentRoot = newRoot;

        if (rootHistory.length == ROOT_HISTORY_SIZE) {
            for (uint256 i = 0; i < ROOT_HISTORY_SIZE - 1; i++) {
                rootHistory[i] = rootHistory[i + 1];
            }
            rootHistory[ROOT_HISTORY_SIZE - 1] = newRoot;
        } else {
            rootHistory.push(newRoot);
        }

        emit RootUpdated(newRoot, oldRoot);
    }
}
