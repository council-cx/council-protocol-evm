// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Script, console} from "forge-std/Script.sol";
import {Blacklist} from "src/Blacklist.sol";

/// @notice Deploys Blacklist. The owner is read from the BLACKLIST_OWNER env var.
contract DeployBlacklist is Script {
    function run() external returns (Blacklist blacklist) {
        address owner = vm.envAddress("BLACKLIST_OWNER");

        vm.startBroadcast();
        blacklist = new Blacklist(owner);
        vm.stopBroadcast();

        console.log("Blacklist deployed at:", address(blacklist));
        console.log("Owner:", owner);
    }
}
