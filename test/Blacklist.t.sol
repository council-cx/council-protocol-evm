// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {IBlacklist} from "src/blacklist/IBlacklist.sol";
import {CouncilFixture} from "./CouncilFixture.sol";

/// @title BlacklistTest
/// @notice Tests for the public mapping and private tree changes made by `add` / `remove`
/// @dev ZK proof generation and verification happen off-chain, so only the tree state is checked here.
contract BlacklistTest is CouncilFixture {
    // ------------------------------------------------------------------ Add

    function test_AddressBlacklistingAndRetrieval() public {
        _blacklist(addr1);

        assertTrue(council.isBlacklisted(addr1));
        assertFalse(council.isBlacklisted(addr2));
    }

    function test_AddWritesPublicMappingAndTree() public {
        _blacklist(addr1);

        assertTrue(council.isBlacklisted(addr1));
        assertEq(council.getBlacklistSize(), 1);
        assertNotEq(council.getRoot(), 0);
    }

    function test_AnyoneCanAddAfterApproval() public {
        _approveAdd(addr1);

        vm.prank(stranger);
        council.add(addr1, SENTINEL_INDEX);

        assertTrue(council.isBlacklisted(addr1));
    }

    function test_CannotAddZeroAddress() public {
        vm.prank(requester);
        vm.expectRevert("Zero address");
        council.addRequest{value: cost}(address(0), EVIDENCE);

        vm.expectRevert("No positive ruling");
        council.add(address(0), SENTINEL_INDEX);
    }

    function test_CannotRequestAddForListedAddress() public {
        _blacklist(addr1);

        vm.prank(requester);
        vm.expectRevert("Already blacklisted");
        council.addRequest{value: cost}(addr1, EVIDENCE);
    }

    // --------------------------------------------------------------- Remove

    function test_RemoveClearsMapping() public {
        _blacklist(addr1);
        _unblacklist(addr1);

        assertFalse(council.isBlacklisted(addr1));
    }

    function test_RemoveNonFirstLeafUsesItsPredecessorIndex() public {
        _blacklist(addr1);
        _approveAdd(addr2);
        council.add(addr2, FIRST_LEAF_INDEX);

        _approveRemove(addr2);
        council.remove(addr2, FIRST_LEAF_INDEX);

        assertFalse(council.isBlacklisted(addr2));
        assertTrue(council.isBlacklisted(addr1));
    }

    function test_RemoveFirstLeafWhileOthersListed() public {
        _blacklist(addr1);
        _approveAdd(addr2);
        council.add(addr2, FIRST_LEAF_INDEX);

        _unblacklist(addr1);

        assertFalse(council.isBlacklisted(addr1));
        assertTrue(council.isBlacklisted(addr2));
    }

    function test_AddAndRemoveEmitBlacklistEvents() public {
        _approveAdd(addr1);
        vm.expectEmit(true, false, false, false, address(council));
        emit IBlacklist.AddressBlacklisted(addr1);
        council.add(addr1, SENTINEL_INDEX);

        _approveRemove(addr1);
        vm.expectEmit(true, false, false, false, address(council));
        emit IBlacklist.AddressUnblacklisted(addr1);
        council.remove(addr1, SENTINEL_INDEX);
    }

    function testFuzz_AddThenRemoveAnyAddress(address addr) public {
        vm.assume(addr != address(0));

        _blacklist(addr);
        assertTrue(council.isBlacklisted(addr));

        _unblacklist(addr);
        assertFalse(council.isBlacklisted(addr));
    }

    function test_AnyoneCanRemoveAfterApproval() public {
        _blacklist(addr1);
        _approveRemove(addr1);

        vm.prank(stranger);
        council.remove(addr1, SENTINEL_INDEX);

        assertFalse(council.isBlacklisted(addr1));
    }

    function test_CannotRequestRemoveForNonBlacklistedAddress() public {
        vm.prank(requester);
        vm.expectRevert("Not blacklisted");
        council.removeRequest{value: cost}(addr1, EVIDENCE);
    }

    function test_StrangerCannotAddOrRemoveWithoutRuling() public {
        vm.startPrank(stranger);
        vm.expectRevert("No positive ruling");
        council.add(addr1, SENTINEL_INDEX);
        vm.expectRevert("No positive ruling");
        council.remove(addr1, SENTINEL_INDEX);
        vm.stopPrank();
    }

    // ----------------------------------------------------------------- Tree

    function test_RootChangesWhenAddressAdded() public {
        uint256 rootBefore = council.getRoot();
        assertEq(rootBefore, 0, "Initial root should be 0");

        _blacklist(addr1);

        uint256 rootAfter = council.getRoot();
        assertNotEq(rootBefore, rootAfter, "Root should change after adding address");
    }

    function test_RootHistoryTracked() public {
        // Initial root is 0 (empty tree has no root in history until first insert)
        uint256[] memory history = council.getRootHistory();
        assertEq(history.length, 0, "Should have empty history initially");

        _blacklist(addr1);

        history = council.getRootHistory();
        assertEq(history.length, 1, "Should have one root in history");
    }
}
