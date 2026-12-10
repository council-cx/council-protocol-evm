// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {LeanIMTPlus, LeanIMTPlusData, LeanIMTPlusProof} from "@zk-kit/lean-imt-plus/LeanIMTPlus.sol";
import {IBlacklist} from "./IBlacklist.sol";

/// @notice Patched PrivateBlacklist: O(1) root history (ring buffer + membership mapping) and a
/// historical-root verifier that actually checks the root was a real, recent root of THIS tree.
abstract contract PrivateBlacklistFixed is IBlacklist {
    using LeanIMTPlus for LeanIMTPlusData;

    uint256 private constant ROOT_HISTORY_SIZE = 100;

    LeanIMTPlusData private tree;

    uint256 public currentRoot;
    uint256[ROOT_HISTORY_SIZE] private _ring; // chronological ring of the last <=100 roots
    uint256 private _head;                    // next slot to write (monotonic counter; slot = _head % SIZE)
    mapping(uint256 root => uint256 refs) private _rootRefs; // how many ring slots hold `root` (handles duplicates)

    function _add(address addr, uint256 lowLeafIndex) internal {
        uint256 value = uint256(uint160(addr));
        uint256 oldRoot = tree.root();
        tree.insert(value, lowLeafIndex);
        uint256 newRoot = tree.root();
        _updateRoot(newRoot, oldRoot);
        emit LeafInserted(tree.indexOf(value), newRoot);
    }

    function _remove(address addr, uint256 predecessorIndex) internal {
        uint256 value = uint256(uint160(addr));
        uint256 oldRoot = tree.root();
        uint256 leafIndex = tree.indexOf(value);
        tree.remove(value, predecessorIndex);
        uint256 newRoot = tree.root();
        _updateRoot(newRoot, oldRoot);
        emit LeafRemoved(leafIndex, newRoot);
    }

    function verifyNonMembershipProof(LeanIMTPlusProof memory proof) external view override returns (bool) {
        return _verifyProofAgainstRoot(proof, currentRoot);
    }

    /// @notice `view`, not `pure`: reads the root set. Rejects any root that is not currently in the window.
    function verifyProofAgainstHistoricalRoot(LeanIMTPlusProof memory proof, uint256 historicalRoot)
        external
        view
        override
        returns (bool)
    {
        if (!isKnownRoot(historicalRoot)) return false;
        return _verifyProofAgainstRoot(proof, historicalRoot);
    }

    /// @notice O(1) membership in the last ROOT_HISTORY_SIZE roots. Root 0 (empty tree) is never accepted.
    function isKnownRoot(uint256 root) public view returns (bool) {
        return root != 0 && _rootRefs[root] != 0;
    }

    function getRoot() external view override returns (uint256) { return currentRoot; }

    /// @notice Roots oldest -> newest (view helper for clients; not used on-chain).
    function getRootHistory() external view override returns (uint256[] memory out) {
        uint256 n = _head < ROOT_HISTORY_SIZE ? _head : ROOT_HISTORY_SIZE;
        out = new uint256[](n);
        for (uint256 i = 0; i < n; i++) out[i] = _ring[(_head - n + i) % ROOT_HISTORY_SIZE];
    }

    function getBlacklistSize() external view override returns (uint256) { return tree.size; }

    function _verifyProofAgainstRoot(LeanIMTPlusProof memory proof, uint256 root) internal pure returns (bool) {
        require(proof.proofType == 1, "Invalid proof type, expected non-membership proof");
        return LeanIMTPlus.verifyProof(proof) && proof.root == root;
    }

    /// @dev O(1): one ring write, one refcount decrement for the evicted root, one increment for the new root.
    function _updateRoot(uint256 newRoot, uint256 oldRoot) internal {
        currentRoot = newRoot;
        uint256 slot = _head % ROOT_HISTORY_SIZE;
        uint256 evicted = _ring[slot];
        if (evicted != 0) _rootRefs[evicted] -= 1;
        _ring[slot] = newRoot;
        _rootRefs[newRoot] += 1;
        _head += 1;
        emit RootUpdated(newRoot, oldRoot);
    }
}
