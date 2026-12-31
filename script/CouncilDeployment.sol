// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {DisputeTemplateRegistry} from "@kleros/arbitration/DisputeTemplateRegistry.sol";
import {IArbitratorV2} from "@kleros/arbitration/interfaces/IArbitratorV2.sol";
import {Council} from "src/Council.sol";
import {IEvidenceModule} from "src/disputes/IEvidenceModule.sol";
import {KlerosDisputes} from "src/disputes/KlerosDisputes.sol";

/// @title CouncilDeployment
/// @notice Deploys a Council wired to any Kleros V2 deployment.
contract CouncilDeployment {
    struct Parameters {
        IArbitratorV2 arbitrator;
        IEvidenceModule evidenceModule;
        DisputeTemplateRegistry templateRegistry;
        uint256 courtId;
        uint256 disputeKitId;
        uint256 minJurors;
    }

    string private constant REQUEST_TEMPLATE_TAG = "council";
    string private constant REQUEST_TEMPLATE_DATA =
        '{"question":"Accept the Council blacklist update?","answers":[1,2]}';
    string private constant REQUEST_TEMPLATE_MAPPINGS = "{}";

    /// @notice Registers the Council dispute template and deploys Council.
    /// @param parameters The Kleros deployment and court configuration Council will use.
    function deploy(Parameters memory parameters) external returns (Council council) {
        uint256 requestTemplateId = parameters.templateRegistry
            .setDisputeTemplate(
                REQUEST_TEMPLATE_TAG, REQUEST_TEMPLATE_DATA, REQUEST_TEMPLATE_MAPPINGS
            );

        bytes memory arbitratorExtraData =
            abi.encode(parameters.courtId, parameters.minJurors, parameters.disputeKitId);

        KlerosDisputes.DisputeConfig memory config = KlerosDisputes.DisputeConfig({
            arbitrator: parameters.arbitrator,
            evidenceModule: parameters.evidenceModule,
            arbitratorExtraData: arbitratorExtraData,
            requestTemplateId: requestTemplateId
        });

        council = new Council(config);
    }
}
