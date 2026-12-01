// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IArbitrableV2} from "@kleros/arbitration/interfaces/IArbitrableV2.sol";
import {IArbitratorV2} from "@kleros/arbitration/interfaces/IArbitratorV2.sol";
import {IEvidenceModule} from "src/disputes/IEvidenceModule.sol";

/// @notice Stand-in for KlerosCore: fixed fee, incrementing dispute IDs and a helper to deliver rulings.
contract MockArbitrator is IArbitratorV2 {
    uint256 public constant COST = 0.1 ether;

    uint256 public nextDisputeID;
    mapping(uint256 => IArbitrableV2) public arbitrables;
    uint256 public lastNumberOfChoices;
    bytes public lastExtraData;
    uint256 public lastValue;

    function createDispute(uint256 numberOfChoices, bytes calldata extraData)
        external
        payable
        override
        returns (uint256 disputeID)
    {
        require(msg.value >= COST, "fee too low");
        disputeID = nextDisputeID++;
        arbitrables[disputeID] = IArbitrableV2(msg.sender);
        lastNumberOfChoices = numberOfChoices;
        lastExtraData = extraData;
        lastValue = msg.value;
        emit DisputeCreation(disputeID, IArbitrableV2(msg.sender));
    }

    function createDispute(uint256, bytes calldata, IERC20, uint256) external pure override returns (uint256) {
        revert("ERC20 fees unsupported");
    }

    function arbitrationCost(bytes calldata) external pure override returns (uint256) {
        return COST;
    }

    function arbitrationCost(bytes calldata, IERC20) external pure override returns (uint256) {
        return COST;
    }

    function currentRuling(uint256) external pure override returns (uint256, bool, bool) {
        return (0, false, false);
    }

    /// @dev Mirrors KlerosCore.executeRuling.
    function giveRuling(uint256 disputeID, uint256 ruling) external {
        arbitrables[disputeID].rule(disputeID, ruling);
    }
}

contract MockEvidenceModule is IEvidenceModule {
    event Evidence(uint256 indexed _arbitratorDisputeID, address indexed _party, string _evidence);

    function submitEvidence(uint256 arbitratorDisputeID, string calldata evidence) external override {
        emit Evidence(arbitratorDisputeID, msg.sender, evidence);
    }
}
