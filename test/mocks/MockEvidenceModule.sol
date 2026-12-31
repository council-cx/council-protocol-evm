// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {IEvidenceModule} from "src/disputes/IEvidenceModule.sol";

contract MockEvidenceModule is IEvidenceModule {
    event Evidence(
        uint256 indexed _arbitratorDisputeID,
        address indexed _party,
        string _evidence
    );

    function submitEvidence(
        uint256 arbitratorDisputeID,
        string calldata evidence
    ) external override {
        emit Evidence(arbitratorDisputeID, msg.sender, evidence);
    }
}
