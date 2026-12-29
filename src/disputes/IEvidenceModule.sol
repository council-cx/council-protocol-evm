// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

/// @title IEvidenceModule
/// @notice Minimal view of Kleros V2's EvidenceModule
interface IEvidenceModule {
    function submitEvidence(uint256 arbitratorDisputeID, string calldata evidence) external;
}
