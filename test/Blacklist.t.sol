// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Test} from "forge-std/Test.sol";
import {Blacklist} from "src/Blacklist.sol";
import {LeanIMTPlus, LeanIMTPlusData, LeanIMTPlusProof} from "@zk-kit/lean-imt-plus/LeanIMTPlus.sol";

/// @title BlacklistTest
/// @notice Tests for the Blacklist contract
/// @dev These tests verify the basic tree operations. Full ZK proof generation
/// happens off-chain using Circom/SNARKs and cannot be tested here.
contract BlacklistTest is Test {
    Blacklist public blacklist;
    address public owner = address(0x1);
    // Use addresses with predictable uint160 values for testing
    address public addr1 = address(0x0000000000000000000000000000000000000100);
    address public addr2 = address(0x0000000000000000000000000000000000000200);
    address public addr3 = address(0x0000000000000000000000000000000000000300);

    function setUp() public {
        blacklist = new Blacklist(owner);
    }

    function test_AddressBlacklistingAndRetrieval() public {
        vm.prank(owner);
        blacklist.add(addr1, 0);

        assertTrue(blacklist.isBlacklisted(addr1));
        assertFalse(blacklist.isBlacklisted(addr2));
    }

    function test_AddWritesPublicMappingAndTree() public {
        vm.prank(owner);
        blacklist.add(addr1, 0);

        assertTrue(blacklist.isBlacklisted(addr1));
        assertEq(blacklist.getBlacklistSize(), 1);
        assertNotEq(blacklist.getRoot(), 0);
    }

    function test_RemoveClearsMapping() public {
        vm.startPrank(owner);
        blacklist.add(addr1, 0);
        blacklist.remove(addr1, 0);
        vm.stopPrank();

        assertFalse(blacklist.isBlacklisted(addr1));
    }

    function test_OnlyOwnerCanRemove() public {
        vm.prank(owner);
        blacklist.add(addr1, 0);

        vm.prank(address(0x999));
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, address(0x999)));
        blacklist.remove(addr1, 0);
    }

    function test_CannotAddZeroAddress() public {
        vm.prank(owner);
        vm.expectRevert("Cannot blacklist zero address");
        blacklist.add(address(0), 0);
    }

    function test_RootChangesWhenAddressAdded() public {
        vm.prank(owner);
        uint256 rootBefore = blacklist.getRoot();
        require(rootBefore == 0, "Initial root should be 0");

        vm.prank(owner);
        blacklist.add(addr1, 0);

        uint256 rootAfter = blacklist.getRoot();
        assertNotEq(rootBefore, rootAfter, "Root should change after adding address");
    }

    function test_RootHistoryTracked() public {
        // Initial root is 0 (empty tree has no root in history until first insert)
        uint256[] memory history = blacklist.getRootHistory();
        assertEq(history.length, 0, "Should have empty history initially");

        vm.prank(owner);
        blacklist.add(addr1, 0);

        history = blacklist.getRootHistory();
        assertEq(history.length, 1, "Should have one root in history");
    }

    function test_CannotAddDuplicateAddress() public {
        vm.prank(owner);
        blacklist.add(addr1, 0);

        vm.prank(owner);
        vm.expectRevert("Already blacklisted");
        blacklist.add(addr1, 0);
    }

    function test_OnlyOwnerCanAdd() public {
        vm.prank(address(0x999));
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, address(0x999)));
        blacklist.add(addr1, 0);
    }

    function test_CannotRemoveNonBlacklistedAddress() public {
        vm.prank(owner);
        vm.expectRevert("Not blacklisted");
        blacklist.remove(addr1, 0);
    }

    function test_ProofVerificationStructure() public {
        // This test demonstrates the proof verification interface
        // Actual proof generation happens off-chain with Circom/SNARKs

        vm.prank(owner);
        blacklist.add(addr1, 0);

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
