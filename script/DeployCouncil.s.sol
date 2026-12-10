// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Script, console} from "forge-std/Script.sol";
import {Council} from "src/Council.sol";
import {IArbitratorV2} from "@kleros/arbitration/interfaces/IArbitratorV2.sol";
import {IEvidenceModule} from "src/disputes/IEvidenceModule.sol";

/// @notice Deploys Council on a chain where Kleros V2 lives (Arbitrum One / Arbitrum Sepolia).
/// Env vars:
/// - COUNCIL_OWNER: owner allowed to change the arbitrator extra data and the template ids
/// - KLEROS_CORE: KlerosCore proxy (the arbitrator)
/// - KLEROS_EVIDENCE_MODULE: EvidenceModule proxy
/// - KLEROS_COURT_ID, KLEROS_MIN_JURORS, KLEROS_DISPUTE_KIT_ID: encoded into the arbitrator extraData
/// - ADD_TEMPLATE_ID, REMOVE_TEMPLATE_ID: ids returned by DisputeTemplateRegistry.setDisputeTemplate
contract DeployCouncil is Script {
    function run() external returns (Council council) {
        address owner = vm.envAddress("COUNCIL_OWNER");
        bytes memory extraData = abi.encode(
            vm.envUint("KLEROS_COURT_ID"), vm.envUint("KLEROS_MIN_JURORS"), vm.envUint("KLEROS_DISPUTE_KIT_ID")
        );

        vm.startBroadcast();
        council = new Council(
            owner,
            IArbitratorV2(vm.envAddress("KLEROS_CORE")),
            IEvidenceModule(vm.envAddress("KLEROS_EVIDENCE_MODULE")),
            extraData,
            vm.envUint("ADD_TEMPLATE_ID"),
            vm.envUint("REMOVE_TEMPLATE_ID")
        );
        vm.stopBroadcast();

        console.log("Council deployed at:", address(council));
        console.log("Owner:", owner);
    }
}
