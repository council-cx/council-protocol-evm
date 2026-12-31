// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {CouncilFixture} from "./fixtures/CouncilFixture.sol";
import {IDisputes} from "src/disputes/IDisputes.sol";

/// @title PrivateBlacklistTest
/// @notice Tests focused on private-tree execution and mixed public/private
/// behavior.
/// @dev ZK proof generation and verification happen off-chain, so only the tree
/// state is checked here.
contract PrivateBlacklistTest is CouncilFixture {
    function test_AddWritesPublicMappingAndTree() public {
        _blacklist(addr1);

        assertTrue(council.isBlacklisted(addr1));
        assertEq(council.getBlacklistSize(), 1);
        assertNotEq(council.getRoot(), 0);
    }

    function test_RootIsRecordedOncePerChunkNotPerAddress() public {
        _blacklistAll(_range(0x100, 0x100, 3));

        assertEq(council.getRootHistory().length, 1);
        assertEq(council.getBlacklistSize(), 3);
    }

    function test_RemoveSubsetKeepsOthersListed() public {
        _blacklistAll(_range(0x100, 0x100, 4));

        address[] memory subset = _createList(address(0x200), address(0x400));
        _executeRemove(_approveRemove(subset), subset);

        assertTrue(council.isBlacklisted(addr1));
        assertFalse(council.isBlacklisted(addr2));
        assertTrue(council.isBlacklisted(addr3));
        assertFalse(council.isBlacklisted(address(0x400)));
        assertEq(council.getBlacklistSize(), 2);
    }

    function test_CannotExecuteEmptyChunk() public {
        uint256 requestId = _approveAdd(_createList(addr1));
        bytes32 whole = _hashFromAdd(_createList(addr1), 0);

        vm.expectRevert(IDisputes.EmptyChunk.selector);
        council.executeRequest(requestId, new IDisputes.Action[](0), whole);
    }

    function test_CannotExecuteChunkWithWrongActionType() public {
        _blacklist(addr1);
        address[] memory list = _createList(addr2);
        uint256 requestId = _approveAdd(list);
        uint256[] memory hints = new uint256[](1);

        vm.expectRevert(IDisputes.ChunkMismatch.selector);
        council.executeRequest(
            requestId,
            _items(list, hints, IDisputes.ActionType.Remove),
            bytes32(0)
        );
    }

    function test_CannotExecuteChunkThatDoesNotMatchRequestCommitment() public {
        address[] memory list = _createList(addr1, addr2);
        uint256 requestId = _approveAdd(list);
        uint256[] memory hints = new uint256[](1);

        vm.expectRevert(IDisputes.ChunkMismatch.selector);
        council.executeRequest(
            requestId,
            _items(_createList(addr1), hints, IDisputes.ActionType.Add),
            bytes32(0)
        );
    }

    function test_CannotExecuteWrongAddress() public {
        address[] memory list = _createList(addr1, addr2);
        uint256 requestId = _approveAdd(list);
        address[] memory wrong = _createList(addr1, addr3);
        uint256[] memory hints = new uint256[](2);

        vm.expectRevert(IDisputes.ChunkMismatch.selector);
        council.executeRequest(
            requestId,
            _items(wrong, hints, IDisputes.ActionType.Add),
            bytes32(0)
        );
        assertFalse(council.isBlacklisted(addr1));
    }

    function test_CannotExecuteWrongOrder() public {
        address[] memory list = _createList(addr1, addr2);
        uint256 requestId = _approveAdd(list);
        address[] memory swapped = _createList(addr2, addr1);
        uint256[] memory hints = new uint256[](2);

        vm.expectRevert(IDisputes.ChunkMismatch.selector);
        council.executeRequest(
            requestId,
            _items(swapped, hints, IDisputes.ActionType.Add),
            bytes32(0)
        );
    }

    function test_CannotExecuteWrongFirstChunkOfLongerRequest() public {
        // Each chunk is verified before it is applied, so an unapproved address
        // never reaches the blacklist
        address[] memory list = _range(0x100, 0x100, 4);
        uint256 requestId = _approveAdd(list);
        address[] memory wrong = _createList(addr1, address(0x999));
        uint256[] memory hints = new uint256[](2);

        vm.expectRevert(IDisputes.ChunkMismatch.selector);
        council.executeRequest(
            requestId,
            _items(wrong, hints, IDisputes.ActionType.Add),
            _hashFromAdd(list, 2)
        );
        assertFalse(council.isBlacklisted(addr1));
    }

    function test_CannotExecuteWithWrongRemainingHash() public {
        address[] memory list = _range(0x100, 0x100, 4);
        uint256 requestId = _approveAdd(list);
        address[] memory chunk = _slice(list, 0, 2);
        uint256[] memory hints = new uint256[](2);

        vm.expectRevert(IDisputes.ChunkMismatch.selector);
        council.executeRequest(
            requestId,
            _items(chunk, hints, IDisputes.ActionType.Add),
            bytes32(uint256(1))
        );
    }

    function test_CannotExecuteExtraAddressesBeyondTheList() public {
        address[] memory list = _createList(addr1, addr2);
        uint256 requestId = _approveAdd(list);
        address[] memory extra = new address[](3);
        extra[0] = addr1;
        extra[1] = addr2;
        extra[2] = addr3;
        uint256[] memory hints = new uint256[](3);

        vm.expectRevert(IDisputes.ChunkExceedsRequest.selector);
        council.executeRequest(
            requestId,
            _items(extra, hints, IDisputes.ActionType.Add),
            bytes32(0)
        );
    }

    function test_LastChunkCannotCarryRemainingHash() public {
        address[] memory list = _createList(addr1, addr2);
        uint256 requestId = _approveAdd(list);
        uint256[] memory hints = new uint256[](2);

        vm.expectRevert(IDisputes.ChunkMismatch.selector);
        council.executeRequest(
            requestId,
            _items(list, hints, IDisputes.ActionType.Add),
            bytes32(uint256(1))
        );
    }

    function test_ChunkMustStartAtCursor() public {
        address[] memory list = _range(0x100, 0x100, 4);
        uint256 requestId = _approveAdd(list);
        _executeAddChunk(requestId, list, 0, 2);

        (,,,, uint32 cursor,,,) = council.requests(requestId);
        assertEq(cursor, 2);

        // re-posting the first chunk, or skipping ahead, does not match the
        // stored remaining hash
        address[] memory replay = _slice(list, 0, 2);
        address[] memory ahead = _slice(list, 3, 4);
        uint256[] memory hints2 = new uint256[](2);
        uint256[] memory hints1 = new uint256[](1);
        bytes32 afterFirst = _hashFromAdd(list, 2);
        bytes32 end = bytes32(0);

        vm.expectRevert(IDisputes.ChunkMismatch.selector);
        council.executeRequest(
            requestId,
            _items(replay, hints2, IDisputes.ActionType.Add),
            afterFirst
        );
        vm.expectRevert(IDisputes.ChunkMismatch.selector);
        council.executeRequest(
            requestId, _items(ahead, hints1, IDisputes.ActionType.Add), end
        );
    }

    function test_PartialExecutionKeepsRequestApproved() public {
        address[] memory list = _range(0x100, 0x100, 4);
        uint256 requestId = _approveAdd(list);
        _executeAddChunk(requestId, list, 0, 3);

        (IDisputes.RequestStatus status,,,,,,,) = council.requests(requestId);
        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Approved));

        (,,,, uint32 cursor,,,) = council.requests(requestId);
        assertEq(cursor, 3);
        assertTrue(council.isBlacklisted(address(0x300)));
        assertFalse(council.isBlacklisted(address(0x400)));
    }

    function test_WrongTreeHintRevertsAndKeepsRequestUsable() public {
        address[] memory list = _createList(addr1, addr2);
        uint256 requestId = _approveAdd(list);
        uint256[] memory badHints = new uint256[](2);
        badHints[1] = 5; // addr2 has predecessor leaf 1, index 5 does not exist

        vm.expectRevert();
        council.executeRequest(
            requestId,
            _items(list, badHints, IDisputes.ActionType.Add),
            bytes32(0)
        );

        (,,,, uint32 cursor,,,) = council.requests(requestId);
        assertEq(cursor, 0);

        _executeAdd(requestId, list);
        assertTrue(council.isBlacklisted(addr2));
    }

    function test_AddSkipsAddressListedByAnotherRequest() public {
        address[] memory first = _createList(addr1, addr2);
        address[] memory second = _createList(addr2, addr3);
        uint256 firstId = _approveAdd(first);
        uint256 secondId = _approveAdd(second); // allowed: nothing is listed
        // yet
        _executeAdd(firstId, first);

        vm.expectEmit(true, true, false, false, address(council));
        emit IDisputes.AddressSkipped(secondId, addr2);
        _executeAdd(secondId, second);

        (IDisputes.RequestStatus status,,,,,,,) = council.requests(secondId);
        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Executed));
        assertTrue(council.isBlacklisted(addr3));
        assertEq(council.getBlacklistSize(), 3);
    }

    function test_RemoveSkipsAddressAlreadyRemoved() public {
        address[] memory all = _createList(addr1, addr2);
        _blacklistAll(all);
        uint256 firstId = _approveRemove(all);
        uint256 secondId = _approveRemove(_createList(addr2));
        _executeRemove(firstId, all);

        vm.expectEmit(true, true, false, false, address(council));
        emit IDisputes.AddressSkipped(secondId, addr2);
        _executeRemove(secondId, _createList(addr2));

        (IDisputes.RequestStatus status,,,,,,,) = council.requests(secondId);
        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Executed));
        assertEq(council.getBlacklistSize(), 0);
    }

    function test_FullySkippedRequestStillFinishes() public {
        address[] memory list = _createList(addr1, addr2);
        uint256 firstId = _approveAdd(list);
        uint256 secondId = _approveAdd(list);
        _executeAdd(firstId, list);
        uint256 rootBefore = council.getRoot();

        _executeAdd(secondId, list);

        (IDisputes.RequestStatus status,,,,,,,) = council.requests(secondId);
        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Executed));
        assertEq(council.getRoot(), rootBefore);
    }

    function test_RootChangesWhenAddressAdded() public {
        uint256 rootBefore = council.getRoot();
        assertEq(rootBefore, 0, "Initial root should be 0");

        _blacklist(addr1);

        assertNotEq(
            rootBefore,
            council.getRoot(),
            "Root should change after adding address"
        );
    }

    function test_RootHistoryTracked() public {
        assertEq(
            council.getRootHistory().length,
            0,
            "Should have empty history initially"
        );

        _blacklist(addr1);

        assertEq(
            council.getRootHistory().length,
            1,
            "Should have one root in history"
        );
    }
}
