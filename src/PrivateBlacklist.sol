// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {LeanIMTPlus, LeanIMTPlusData, LeanIMTPlusProof} from "@zk-kit/lean-imt-plus/LeanIMTPlus.sol";

/// @title PrivateBlacklist
/// @notice Manages a Merkle tree of blacklisted addresses for private, ZK-based queries.
/// Users can generate non-membership proofs to prove their address is not blacklisted
/// without revealing the address itself.
contract PrivateBlacklist {
    using LeanIMTPlus for LeanIMTPlusData;

    // Placeholder for removed addresses: a large uint256 that represents "removed"
    // This avoids zero (sentinel) while ensuring it sorts after most addresses
    uint256 private constant REMOVED_PLACEHOLDER = type(uint256).max;
    uint256 private constant ROOT_HISTORY_SIZE = 100;

    LeanIMTPlusData private tree;

    uint256 public currentRoot;
    uint256[] public rootHistory;

    address public admin;

    event AddressBlacklisted(uint256 indexed leafIndex, uint256 newRoot);
    event AddressRemoved(uint256 indexed leafIndex, uint256 newRoot);
    event RootUpdated(uint256 indexed newRoot, uint256 indexed oldRoot);

    modifier onlyAdmin() {
        require(msg.sender == admin, "Only admin");
        _;
    }

    constructor(address _admin) {
        admin = _admin;
    }

    /// @notice Add an address to the blacklist
    /// @param addressToBlacklist The address to blacklist (converted to uint256)
    /// @param lowLeafIndex The physical index of the predecessor leaf in the sorted list
    function addToBlacklist(address addressToBlacklist, uint256 lowLeafIndex) external onlyAdmin {
        uint256 value = uint256(uint160(addressToBlacklist));
        require(value != 0, "Cannot blacklist zero address");
        require(!tree.has(value), "Already blacklisted");

        uint256 oldRoot = tree.root();
        tree.insert(value, lowLeafIndex);
        uint256 newRoot = tree.root();

        _updateRoot(newRoot, oldRoot);
        emit AddressBlacklisted(tree.indexOf(value), newRoot);
    }

    /// @notice Remove an address from the blacklist by replacing it with a placeholder
    /// @param addressToRemove The address to remove
    /// @param predecessorIndex The physical index of the leaf whose nextValue points to this address
    /// @param newPredecessorIndex The physical index of the predecessor in the sorted list after removal
    function removeFromBlacklist(
        address addressToRemove,
        uint256 predecessorIndex,
        uint256 newPredecessorIndex
    ) external onlyAdmin {
        uint256 value = uint256(uint160(addressToRemove));
        require(tree.has(value), "Not blacklisted");

        uint256 oldRoot = tree.root();
        uint256 oldLeafIndex = tree.indexOf(value);

        // Replace with REMOVED_PLACEHOLDER to mark as removed while maintaining tree structure
        tree.update(value, REMOVED_PLACEHOLDER, predecessorIndex, newPredecessorIndex);

        uint256 newRoot = tree.root();
        _updateRoot(newRoot, oldRoot);
        emit AddressRemoved(oldLeafIndex, newRoot);
    }

    /// @notice Verify a non-membership proof (proof that an address is NOT blacklisted)
    /// @param proof The LeanIMT+ proof from client-side proof generation
    /// @return True if the proof is valid and the address is not in the current tree
    function verifyNonMembershipProof(LeanIMTPlusProof memory proof) external view returns (bool) {
        return _verifyProofAgainstRoot(proof, currentRoot);
    }

    /// @notice Verify a non-membership proof against a historical root
    /// @param proof The LeanIMT+ proof
    /// @param historicalRoot The root to verify against
    /// @return True if the proof is valid against the historical root
    function verifyProofAgainstHistoricalRoot(
        LeanIMTPlusProof memory proof,
        uint256 historicalRoot
    ) external view returns (bool) {
        return _verifyProofAgainstRoot(proof, historicalRoot);
    }

    /// @notice Get the current merkle root
    /// @return The current root of the tree
    function getRoot() external view returns (uint256) {
        return currentRoot;
    }

    /// @notice Get root history
    /// @return Array of recent roots
    function getRootHistory() external view returns (uint256[] memory) {
        return rootHistory;
    }

    /// @notice Check if an address is currently blacklisted
    /// @param addressToCheck The address to check
    /// @return True if the address is blacklisted
    function isBlacklisted(address addressToCheck) external view returns (bool) {
        uint256 value = uint256(uint160(addressToCheck));
        return tree.has(value);
    }

    /// @notice Get the number of blacklisted addresses (excluding zero placeholders)
    /// @return The count of active blacklisted addresses
    function getBlacklistSize() external view returns (uint256) {
        return tree.size;
    }

    // Internal helper to verify proofs against a specific root
    function _verifyProofAgainstRoot(LeanIMTPlusProof memory proof, uint256 root) internal pure returns (bool) {
        // Proof type 1 is non-membership proof
        require(proof.proofType == 1, "Invalid proof type, expected non-membership proof");

        // Stateless verification - must check proof's root matches expected root
        bool proofValid = LeanIMTPlus.verifyProof(proof);
        bool rootMatches = proof.root == root;

        return proofValid && rootMatches;
    }

    // Internal helper to update root and maintain history
    function _updateRoot(uint256 newRoot, uint256 oldRoot) internal {
        currentRoot = newRoot;

        // Maintain root history
        if (rootHistory.length == ROOT_HISTORY_SIZE) {
            // Shift history and add new root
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
