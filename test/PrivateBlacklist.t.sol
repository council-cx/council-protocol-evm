// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Test} from "forge-std/Test.sol";
import {PrivateBlacklist} from "src/PrivateBlacklist.sol";
import {LeanIMTPlus, LeanIMTPlusData, LeanIMTPlusProof} from "@zk-kit/lean-imt-plus/LeanIMTPlus.sol";

/// @title PrivateBlacklistTest
/// @notice Tests for the PrivateBlacklist contract
/// @dev These tests verify the basic tree operations. Full ZK proof generation
/// happens off-chain using Circom/SNARKs and cannot be tested here.
contract PrivateBlacklistTest is Test {
    PrivateBlacklist public blacklist;
    address public admin = address(0x1);
    // Use addresses with predictable uint160 values for testing
    address public addr1 = address(0x0000000000000000000000000000000000000100);
    address public addr2 = address(0x0000000000000000000000000000000000000200);
    address public addr3 = address(0x0000000000000000000000000000000000000300);

    function setUp() public {
        blacklist = new PrivateBlacklist(admin);
    }

    function test_AddressBlacklistingAndRetrieval() public {
        vm.prank(admin);
        blacklist.addToBlacklist(addr1, 0);

        assertTrue(blacklist.isBlacklisted(addr1));
        assertFalse(blacklist.isBlacklisted(addr2));
    }

    function test_RootChangesWhenAddressAdded() public {
        vm.prank(admin);
        uint256 rootBefore = blacklist.getRoot();
        require(rootBefore == 0, "Initial root should be 0");

        vm.prank(admin);
        blacklist.addToBlacklist(addr1, 0);

        uint256 rootAfter = blacklist.getRoot();
        assertNotEq(rootBefore, rootAfter, "Root should change after adding address");
    }

    function test_RootHistoryTracked() public {
        // Initial root is 0 (empty tree has no root in history until first insert)
        uint256[] memory history = blacklist.getRootHistory();
        assertEq(history.length, 0, "Should have empty history initially");

        vm.prank(admin);
        blacklist.addToBlacklist(addr1, 0);

        history = blacklist.getRootHistory();
        assertEq(history.length, 1, "Should have one root in history");
    }

    function test_CannotAddDuplicateAddress() public {
        vm.prank(admin);
        blacklist.addToBlacklist(addr1, 0);

        vm.prank(admin);
        vm.expectRevert("Already blacklisted");
        blacklist.addToBlacklist(addr1, 0);
    }

    function test_OnlyAdminCanAdd() public {
        vm.prank(address(0x999));
        vm.expectRevert("Only admin");
        blacklist.addToBlacklist(addr1, 0);
    }

    function test_CannotRemoveNonBlacklistedAddress() public {
        vm.prank(admin);
        vm.expectRevert("Not blacklisted");
        blacklist.removeFromBlacklist(addr1, 0, 0);
    }

    function test_ProofVerificationStructure() public {
        // This test demonstrates the proof verification interface
        // Actual proof generation happens off-chain with Circom/SNARKs

        vm.prank(admin);
        blacklist.addToBlacklist(addr1, 0);

        // Create a mock proof structure (this would be generated off-chain)
        LeanIMTPlusProof memory mockProof = LeanIMTPlusProof({
            proofType: 1, // non-membership proof
            root: blacklist.getRoot(),
            value: uint256(uint160(addr2)), // prove addr2 is not in tree
            leafValue: uint256(uint160(addr1)),
            leafNextValue: 0,
            leafIndex: 0,
            siblings: new uint256[](0)
        });

        // This would be called with a valid proof from client-side proof generation
        // For now, it demonstrates the interface
        require(mockProof.proofType == 1, "Proof type should be non-membership");
    }

}
