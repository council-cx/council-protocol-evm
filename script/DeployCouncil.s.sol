// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {IArbitratorV2} from "@kleros/arbitration/interfaces/IArbitratorV2.sol";
import {Script, console} from "forge-std/Script.sol";
import {Council} from "src/Council.sol";
import {IEvidenceModule} from "src/disputes/IEvidenceModule.sol";
import {KlerosDisputes} from "src/disputes/KlerosDisputes.sol";

/// @notice Deploys Council on a chain where Kleros V2 lives
contract DeployCouncil is Script {
    function run() external returns (Council council) {
        bytes memory extraData = abi.encode(
            vm.envUint("KLEROS_COURT_ID"),
            vm.envUint("KLEROS_MIN_JURORS"),
            vm.envUint("KLEROS_DISPUTE_KIT_ID")
        );
        KlerosDisputes.DisputeConfig memory config = KlerosDisputes.DisputeConfig({
            arbitrator: IArbitratorV2(vm.envAddress("KLEROS_CORE")),
            evidenceModule: IEvidenceModule(
                vm.envAddress("KLEROS_EVIDENCE_MODULE")
            ),
            arbitratorExtraData: extraData,
            requestTemplateId: vm.envUint("REQUEST_TEMPLATE_ID")
        });

        vm.startBroadcast();
        council = new Council(config);
        vm.stopBroadcast();

        console.log("Council deployed at:", address(council));
    }
}
