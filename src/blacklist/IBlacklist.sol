// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {LeanIMTPlusProof} from "@zk-kit/lean-imt-plus/LeanIMTPlus.sol";

/// @title IBlacklist
/// @notice Single place for the events and external signatures shared by blacklist implementations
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
}
