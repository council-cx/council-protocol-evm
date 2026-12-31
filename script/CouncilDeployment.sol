// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {KlerosDeployment} from "./KlerosDeployment.sol";
import {IArbitratorV2} from "@kleros/arbitration/interfaces/IArbitratorV2.sol";
import {DISPUTE_KIT_CLASSIC, GENERAL_COURT} from "@kleros/libraries/Constants.sol";
import {Council} from "src/Council.sol";
import {IEvidenceModule} from "src/disputes/IEvidenceModule.sol";
import {KlerosDisputes} from "src/disputes/KlerosDisputes.sol";

/// @title CouncilDeployment
/// @notice Deploys a Council wired to a Kleros V2 deployment.
contract CouncilDeployment {
    string private constant REQUEST_TEMPLATE_TAG = "council";
    string private constant REQUEST_TEMPLATE_DATA =
        '{"question":"Accept the Council blacklist update?","answers":[1,2]}';
    string private constant REQUEST_TEMPLATE_MAPPINGS = "{}";

    /// @notice Registers the Council dispute template and deploys Council.
    /// @param kleros The Kleros v2 deployment Council will use.
    /// @param minJurors The minimum number of jurors for a Council dispute.
    function deploy(KlerosDeployment.Deployment memory kleros, uint256 minJurors)
        external
        returns (Council council)
    {
        uint256 requestTemplateId = kleros.templateRegistry
            .setDisputeTemplate(
                REQUEST_TEMPLATE_TAG, REQUEST_TEMPLATE_DATA, REQUEST_TEMPLATE_MAPPINGS
            );

        bytes memory arbitratorExtraData =
            abi.encode(uint256(GENERAL_COURT), minJurors, uint256(DISPUTE_KIT_CLASSIC));

        KlerosDisputes.DisputeConfig memory config = KlerosDisputes.DisputeConfig({
            arbitrator: IArbitratorV2(address(kleros.core)),
            evidenceModule: IEvidenceModule(address(kleros.evidenceModule)),
            arbitratorExtraData: arbitratorExtraData,
            requestTemplateId: requestTemplateId
        });

        council = new Council(config);
    }
}
