// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {LeanIMTPlusProof} from "@zk-kit/lean-imt-plus/LeanIMTPlus.sol";

/// @title IBlacklist
/// @notice Holders for the events & signatures shared by blacklist
interface IBlacklist {
    error InvalidProofType();
    error ZeroBlacklistAddress();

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
    /// @notice The kept roots (at most 3): oldest first, the current root last
    function getRootHistory() external view returns (uint256[] memory);
    function getBlacklistSize() external view returns (uint256);
    /// @notice Whether `root` is the current root or was superseded at most
    /// `maxStaleness` seconds ago. `maxStaleness` 0 accepts the current root
    /// only. The zero root and never recorded roots are rejected.
    function isKnownRoot(uint256 root, uint256 maxStaleness)
        external
        view
        returns (bool);
    /// @notice (appliedAt, supersededAt) of a root in the ring; supersededAt is
    /// 0 while current. Zeros if unknown.
    function rootTimestamp(uint256 root)
        external
        view
        returns (uint64 appliedAt, uint64 supersededAt);
    function verifyNonMembershipProof(LeanIMTPlusProof memory proof)
        external
        view
        returns (bool);
    /// @notice A valid proof against `historicalRoot`
    function verifyProofAgainstHistoricalRoot(
        LeanIMTPlusProof memory proof,
        uint256 historicalRoot,
        uint256 maxStaleness
    ) external view returns (bool);
}
