// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {CouncilFixture} from "./fixtures/CouncilFixture.sol";
import {IBlacklist} from "src/blacklist/IBlacklist.sol";
import {IDisputes} from "src/disputes/IDisputes.sol";

/// @title PublicBlacklistTest
/// @notice Tests focused on public blacklist state and execution gating.
contract PublicBlacklistTest is CouncilFixture {
    function test_AnyoneCanExecuteAfterApproval() public {
        address[] memory list = _createList(addr1, addr2);
        uint256 requestId = _approveAdd(list);

        executor = stranger;
        _executeAdd(requestId, list);
        executor = address(0);

        assertTrue(council.isBlacklisted(addr1));
        assertTrue(council.isBlacklisted(addr2));
        assertFalse(council.isBlacklisted(addr3));
    }

    function test_AddEmitsBlacklistAndConsumedEvents() public {
        uint256 requestId = _approveAdd(_createList(addr1));

        vm.expectEmit(true, true, false, false, address(council));
        emit IDisputes.RequestConsumed(requestId);

        vm.expectEmit(true, false, false, false, address(council));
        emit IBlacklist.AddressBlacklisted(addr1);

        _executeAdd(requestId, _createList(addr1));
    }

    function test_RemoveClearsBlacklist() public {
        _blacklist(addr1);
        _unblacklist(addr1);

        assertFalse(council.isBlacklisted(addr1));
        assertEq(council.getBlacklistSize(), 0);
    }

    function test_RemoveEmitsUnblacklistAndConsumedEvents() public {
        _blacklist(addr1);
        uint256 requestId = _approveRemove(_createList(addr1));

        vm.expectEmit(true, true, false, false, address(council));
        emit IDisputes.RequestConsumed(requestId);
        vm.expectEmit(true, false, false, false, address(council));
        emit IBlacklist.AddressUnblacklisted(addr1);

        _executeRemove(requestId, _createList(addr1));
    }

    function test_RemovedAddressCanBeAddedAgainByNewRequest() public {
        _blacklist(addr1);
        _unblacklist(addr1);
        _blacklist(addr1);

        assertTrue(council.isBlacklisted(addr1));
        assertEq(council.getBlacklistSize(), 1);
    }

    function testFuzz_AddThenRemoveAnyAddress(address addr) public {
        vm.assume(addr != address(0));

        _blacklist(addr);
        assertTrue(council.isBlacklisted(addr));

        _unblacklist(addr);
        assertFalse(council.isBlacklisted(addr));
    }

    function test_StrangerCannotExecuteWithoutRuling() public {
        address[] memory list = _createList(addr1);
        uint256 requestId = _requestAdd(list);
        uint256[] memory hints = new uint256[](1);

        executor = stranger;

        vm.expectRevert(IDisputes.NoPositiveRuling.selector);
        council.executeRequest(
            requestId, _items(list, hints, IDisputes.ActionType.Add), bytes32(0)
        );
        vm.expectRevert(IDisputes.NoPositiveRuling.selector);
        council.executeRequest(
            requestId,
            _items(list, hints, IDisputes.ActionType.Remove),
            bytes32(0)
        );

        executor = address(0);
    }

    function test_CannotExecutePendingRequest() public {
        address[] memory list = _createList(addr1);
        uint256 requestId = _requestAdd(list);
        uint256[] memory hints = new uint256[](1);

        vm.expectRevert(IDisputes.NoPositiveRuling.selector);
        council.executeRequest(
            requestId, _items(list, hints, IDisputes.ActionType.Add), bytes32(0)
        );
    }

    function test_CannotExecuteRejectedOrRefusedRequest() public {
        address[] memory list = _createList(addr1);
        uint256[] memory hints = new uint256[](1);
        uint256 rejected = _requestAdd(list);
        uint256 refused = _requestAdd(list);

        _rule(refused, IDisputes.DisputeRuling.RefuseToArbitrate);
        _rule(rejected, IDisputes.DisputeRuling.Reject);

        vm.expectRevert(IDisputes.NoPositiveRuling.selector);
        council.executeRequest(
            rejected, _items(list, hints, IDisputes.ActionType.Add), bytes32(0)
        );
        vm.expectRevert(IDisputes.NoPositiveRuling.selector);
        council.executeRequest(
            refused, _items(list, hints, IDisputes.ActionType.Add), bytes32(0)
        );

        assertFalse(council.isBlacklisted(addr1));
    }

    function test_CannotReExecuteRequest() public {
        address[] memory list = _createList(addr1);
        // Creates an add request and execute it
        uint256 requestId = _blacklist(addr1);
        uint256[] memory hints = new uint256[](1);

        vm.expectRevert(IDisputes.NoPositiveRuling.selector);
        council.executeRequest(
            requestId, _items(list, hints, IDisputes.ActionType.Add), bytes32(0)
        );

        (IDisputes.RequestStatus status,,,,,,,) = council.requests(requestId);
        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Executed));
    }

    function test_ExecutedRequestRecordIsKept() public {
        address[] memory list = _createList(addr1, addr2);
        uint256 requestId = _blacklistAll(list);

        (
            ,,
            uint64 approvalSeq,
            uint32 count,
            uint32 cursor,,
            bytes32 actionsHash,
            bytes32 remainingHash
        ) = council.requests(requestId);

        assertEq(approvalSeq, 1);
        assertEq(count, 2);
        assertEq(cursor, 2);
        assertEq(actionsHash, _hashFromAdd(list, 0));
        assertEq(remainingHash, bytes32(0));
    }
}
