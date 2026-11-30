// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {LeanIMTPlusProof} from "@zk-kit/lean-imt-plus/LeanIMTPlus.sol";

/// @title IBlacklist
/// @notice Single place for the events and external signatures shared by PublicBlacklist,
/// PrivateBlacklist and Blacklist.
interface IBlacklist {
    // ---------------------------------------------------------------- Public

    event AddressBlacklisted(address indexed addr);
    event AddressUnblacklisted(address indexed addr);

    /// @notice Whether an address is in the public mapping
    function isBlacklisted(address addr) external view returns (bool);

    // --------------------------------------------------------------- Private

    event LeafInserted(uint256 indexed leafIndex, uint256 newRoot);
    event LeafRemoved(uint256 indexed leafIndex, uint256 newRoot);
    event RootUpdated(uint256 indexed newRoot, uint256 indexed oldRoot);

    function getRoot() external view returns (uint256);
    function getRootHistory() external view returns (uint256[] memory);
    function getBlacklistSize() external view returns (uint256);
    function verifyNonMembershipProof(LeanIMTPlusProof memory proof) external view returns (bool);
    function verifyProofAgainstHistoricalRoot(LeanIMTPlusProof memory proof, uint256 historicalRoot)
        external
        view
        returns (bool);

    // --------------------------------------------------------------- Unified

    /// @notice Blacklist an address in the public mapping and the private tree
    /// @param addr The address to blacklist
    /// @param lowLeafIndex PRIVATE: physical index of the predecessor leaf in the LeanIMT+ sorted list
    function add(address addr, uint256 lowLeafIndex) external;

    /// @notice Remove an address from the public mapping and the private tree
    /// @param addr The address to remove
    /// @param predecessorIndex PRIVATE: physical index of the leaf whose nextValue is `addr`
    function remove(address addr, uint256 predecessorIndex) external;
}
