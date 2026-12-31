// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Vm} from "../lib/forge-std/src/Vm.sol";
import {CouncilFixture} from "./fixtures/CouncilFixture.sol";
import {IDisputes} from "src/disputes/IDisputes.sol";

/// @title ExecutionOrderTest
/// @notice Approved requests are executed one at a time, in the order of their
/// final rulings
contract ExecutionOrderTest is CouncilFixture {
    address private constant X = address(0x500);
    address private constant W = address(0x600);

    function _seq(uint256 requestId) private view returns (uint64 seq) {
        (,, seq,,,,,) = council.requests(requestId);
    }

    /// @dev Calls `executeRequest` with placeholder add items: only the queue
    /// check can make it revert this way.
    function _tryAddOutOfOrder(uint256 requestId) private {
        uint256[] memory hints = new uint256[](1);
        IDisputes.Action[] memory chunk =
            _items(_createList(addr1), hints, IDisputes.ActionType.Add);
        vm.expectRevert(IDisputes.OutOfOrder.selector);
        council.executeRequest(requestId, chunk, bytes32(0));
    }

    // ---------------------------------------------------------- Sequence ids

    function test_QueueStartsAtOne() public view {
        assertEq(council.nextToExecute(), 1);
        assertEq(council.approvedCount(), 0);
    }

    function test_ApprovalSeqIsAssignedInRulingOrderNotCreationOrder() public {
        uint256 first = _requestAdd(_createList(addr1));
        uint256 second = _requestAdd(_createList(addr2));
        uint256 third = _requestAdd(_createList(addr3));

        _rule(second, IDisputes.DisputeRuling.Accept);
        _rule(third, IDisputes.DisputeRuling.Accept);
        _rule(first, IDisputes.DisputeRuling.Accept);

        assertEq(_seq(second), 1);
        assertEq(_seq(third), 2);
        assertEq(_seq(first), 3);
        assertEq(council.approvedCount(), 3);
    }

    function test_OnlyAcceptingRulingsTakeASequenceNumber() public {
        uint256 pending = _requestAdd(_createList(addr1));
        uint256 rejected = _requestAdd(_createList(addr2));
        uint256 refused = _requestAdd(_createList(addr3));
        uint256 accepted = _requestAdd(_createList(address(0x400)));

        _rule(rejected, IDisputes.DisputeRuling.Reject);
        _rule(refused, IDisputes.DisputeRuling.RefuseToArbitrate);
        _rule(accepted, IDisputes.DisputeRuling.Accept);

        assertEq(_seq(pending), 0);
        assertEq(_seq(rejected), 0);
        assertEq(_seq(refused), 0);
        assertEq(_seq(accepted), 1);
        assertEq(council.approvedCount(), 1);
    }

    // -------------------------------------------------------------- Ordering

    function test_OutOfOrderExecutionRevertsUntilTheHeadFinishes() public {
        address[] memory a = _createList(addr1);
        address[] memory b = _createList(addr2);
        uint256 idA = _approveAdd(a);
        uint256 idB = _approveAdd(b);

        _tryAddOutOfOrder(idB);
        assertEq(council.nextToExecute(), 1);

        _executeAdd(idA, a);
        assertEq(council.nextToExecute(), 2);
        _executeAdd(idB, b);
        assertEq(council.nextToExecute(), 3);
        assertTrue(council.isBlacklisted(addr1));
        assertTrue(council.isBlacklisted(addr2));
    }

    function test_OutOfOrderRemoveReverts() public {
        _blacklistAll(_createList(addr1, addr2));
        uint256 first = _approveRemove(_createList(addr1));
        uint256 second = _approveRemove(_createList(addr2));
        uint256[] memory hints = new uint256[](1);

        vm.expectRevert(IDisputes.OutOfOrder.selector);
        council.executeRequest(
            second,
            _items(_createList(addr2), hints, IDisputes.ActionType.Remove),
            bytes32(0)
        );

        _executeRemove(first, _createList(addr1));
        _executeRemove(second, _createList(addr2));
        assertFalse(council.isBlacklisted(addr1));
        assertFalse(council.isBlacklisted(addr2));
    }

    function test_RulingOrderDecidesNotCreationOrder() public {
        address[] memory a = _createList(addr1);
        address[] memory b = _createList(addr2);
        uint256 idA = _requestAdd(a); // created first
        uint256 idB = _requestAdd(b);
        _rule(idB, IDisputes.DisputeRuling.Accept); // ruled first
        _rule(idA, IDisputes.DisputeRuling.Accept);

        _tryAddOutOfOrder(idA);
        _executeAdd(idB, b);
        _executeAdd(idA, a);
        assertEq(council.nextToExecute(), 3);
    }

    function test_RejectedRequestsDoNotBlock() public {
        uint256 rejected = _requestAdd(_createList(addr1));
        uint256 approved = _requestAdd(_createList(addr2));
        _rule(rejected, IDisputes.DisputeRuling.Reject);
        _rule(approved, IDisputes.DisputeRuling.Accept);

        _executeAdd(approved, _createList(addr2));

        (IDisputes.RequestStatus status,,,,,,,) = council.requests(approved);
        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Executed));
        assertEq(council.nextToExecute(), 2);
    }

    function test_PendingRequestsDoNotBlock() public {
        _requestAdd(_createList(addr1)); // never ruled
        uint256 approved = _approveAdd(_createList(addr2));

        _executeAdd(approved, _createList(addr2));

        assertTrue(council.isBlacklisted(addr2));
        assertEq(council.nextToExecute(), 2);
    }

    function test_PartiallyExecutedHeadBlocksTheNextUntilItsLastChunk() public {
        address[] memory head = _range(0x100, 0x100, 4);
        address[] memory next = _createList(address(0x900));
        uint256 headId = _approveAdd(head);
        uint256 nextId = _approveAdd(next);

        _executeAddChunk(headId, head, 0, 3);
        assertEq(council.nextToExecute(), 1, "head still has one address left");
        _tryAddOutOfOrder(nextId);

        _executeAddChunk(headId, head, 3, 4);
        assertEq(council.nextToExecute(), 2);
        _executeAdd(nextId, next);
        assertTrue(council.isBlacklisted(address(0x900)));
    }

    function test_FullySkippedHeadStillPassesTheTurn() public {
        address[] memory list = _createList(addr1, addr2);
        uint256 firstId = _approveAdd(list);
        uint256 skippedId = _approveAdd(list);
        uint256 lastId = _approveAdd(_createList(addr3));
        _executeAdd(firstId, list);
        _executeAdd(skippedId, list); // every address skipped

        assertEq(council.nextToExecute(), 3);
        _executeAdd(lastId, _createList(addr3));
    }

    function test_AnyoneCanFinishAStuckHead() public {
        address[] memory head = _range(0x100, 0x100, 3);
        uint256 headId = _approveAdd(head);
        uint256 nextId = _approveAdd(_createList(addr3));
        _executeAddChunk(headId, head, 0, 1); // the first caller stops here

        executor = stranger;
        _executeAddChunk(headId, head, 1, 3);
        _executeAdd(nextId, _createList(addr3));
        executor = address(0);

        assertEq(council.nextToExecute(), 3);
    }

    function test_ExecutedRequestKeepsItsSequenceNumber() public {
        uint256 id = _blacklist(addr1);

        assertEq(_seq(id), 1);
        assertEq(council.nextToExecute(), 2);
    }

    function test_ExecutedRequestCannotBeReplayedAfterTheTurnMovedOn() public {
        address[] memory list = _createList(addr1);
        uint256 id = _blacklist(addr1);
        uint256[] memory hints = new uint256[](1);

        vm.expectRevert(IDisputes.NoPositiveRuling.selector);
        council.executeRequest(
            id, _items(list, hints, IDisputes.ActionType.Add), bytes32(0)
        );
    }

    function test_UnapprovedRequestIsNeverFirstInQueue() public {
        // a pending request has approvalSeq 0 and nextToExecute is at least 1:
        // status check comes first anyway
        uint256 id = _requestAdd(_createList(addr1));
        uint256[] memory hints = new uint256[](1);

        vm.expectRevert(IDisputes.NoPositiveRuling.selector);
        council.executeRequest(
            id,
            _items(_createList(addr1), hints, IDisputes.ActionType.Add),
            bytes32(0)
        );
    }

    // ------------------------------------------------- Stale approval scenario

    /// @dev Z lists X and W. A (add X) was created before X was listed and is
    /// approved after Z. C removes X later. A's ruling precedes C's, so C is
    /// the last word: X must end unlisted. Without the queue, C executes first
    /// and A would then re-list X.
    function test_StaleApprovalCannotRelistAfterALaterRemoval() public {
        address[] memory a = _createList(X);
        address[] memory z = _createList(X, W);
        uint256 idA = _requestAdd(a);
        uint256 idZ = _requestAdd(z);

        _rule(idZ, IDisputes.DisputeRuling.Accept);
        _executeAdd(idZ, z);
        _rule(idA, IDisputes.DisputeRuling.Accept); // approved, not executed
        // yet

        uint256 idC = _approveRemove(_createList(X)); // X is listed, so the
        // removal can be requested
        assertEq(_seq(idC), 3);

        uint256[] memory hints = new uint256[](1);
        vm.expectRevert(IDisputes.OutOfOrder.selector);
        council.executeRequest(
            idC,
            _items(_createList(X), hints, IDisputes.ActionType.Remove),
            bytes32(0)
        ); // C cannot jump ahead of A

        _executeAdd(idA, a); // X is already listed: skipped
        _executeRemove(idC, _createList(X));

        assertFalse(council.isBlacklisted(X), "the last ruling (remove) wins");
        assertTrue(council.isBlacklisted(W));
    }

    /// @dev Same requests, but A is the LAST ruling: its decision is the
    /// latest, so X ends listed.
    function test_RequestRuledLastWinsEvenIfCreatedFirst() public {
        address[] memory a = _createList(X);
        address[] memory z = _createList(X, W);
        uint256 idA = _requestAdd(a); // created first
        uint256 idZ = _requestAdd(z);

        _rule(idZ, IDisputes.DisputeRuling.Accept);
        _executeAdd(idZ, z);
        uint256 idC = _approveRemove(_createList(X));
        _rule(idA, IDisputes.DisputeRuling.Accept); // ruled after C

        _tryAddOutOfOrder(idA);
        _executeRemove(idC, _createList(X));
        assertFalse(council.isBlacklisted(X));
        _executeAdd(idA, a);

        assertTrue(council.isBlacklisted(X), "the last ruling (add) wins");
    }

    // ---------------------------------------------------------------- Events

    function test_RequestConsumedIsEmittedInRulingOrder() public {
        uint256 first = _requestAdd(_createList(addr1));
        uint256 second = _requestAdd(_createList(addr2));
        _rule(second, IDisputes.DisputeRuling.Accept);
        _rule(first, IDisputes.DisputeRuling.Accept);

        vm.recordLogs();
        _executeAdd(second, _createList(addr2));
        _executeAdd(first, _createList(addr1));
        Vm.Log[] memory logs = vm.getRecordedLogs();

        uint256[] memory consumed = new uint256[](2);
        uint256 n;
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].topics[0] == IDisputes.RequestConsumed.selector) {
                consumed[n++] = uint256(logs[i].topics[1]);
            }
        }
        assertEq(n, 2);
        assertEq(consumed[0], second);
        assertEq(consumed[1], first);
    }

    function test_OutOfOrderRevertEmitsNothingAndChangesNothing() public {
        uint256 idA = _approveAdd(_createList(addr1));
        uint256 idB = _approveAdd(_createList(addr2));

        vm.recordLogs();
        _tryAddOutOfOrder(idB);
        assertEq(vm.getRecordedLogs().length, 0);

        (,,,, uint32 cursorB,,,) = council.requests(idB);
        assertEq(cursorB, 0);

        assertEq(council.nextToExecute(), 1);

        (IDisputes.RequestStatus statusA,,,,,,,) = council.requests(idA);
        assertEq(uint256(statusA), uint256(IDisputes.RequestStatus.Approved));
    }

    // ------------------------------------------------------------------ Fuzz

    /// forge-config: default.fuzz.runs = 32
    function testFuzz_RandomRulingOrderAndChunkSplitsExecuteInRulingOrder(
        uint256 seed,
        uint256 n
    ) public {
        n = bound(n, 2, 5);
        address[][] memory lists = new address[][](n);
        uint256[] memory ids = new uint256[](n);
        for (uint256 i = 0; i < n; i++) {
            // overlapping lists: addresses 0x100 * (offset + 1 .. offset + len)
            uint256 offset = uint256(keccak256(abi.encode(seed, "o", i))) % 6;
            uint256 len = 1 + (uint256(keccak256(abi.encode(seed, "l", i))) % 6);
            lists[i] = _range(uint160(0x100 * (offset + 1)), 0x100, len);
            ids[i] = _requestAdd(lists[i]);
        }

        uint256[] memory order = _permutation(seed, n);
        for (uint256 pos = 0; pos < n; pos++) {
            _rule(ids[order[pos]], IDisputes.DisputeRuling.Accept);
            assertEq(_seq(ids[order[pos]]), pos + 1);
        }

        vm.recordLogs();
        for (uint256 pos = 0; pos < n; pos++) {
            uint256 id = ids[order[pos]];
            if (pos + 1 < n) {
                _tryAddOutOfOrder(ids[order[n - 1]]); // anyone behind the head
                // must wait
            }
            _executeInRandomChunks(
                id, lists[order[pos]], uint256(keccak256(abi.encode(seed, pos)))
            );

            (IDisputes.RequestStatus status,,,,,,,) = council.requests(id);
            assertEq(uint256(status), uint256(IDisputes.RequestStatus.Executed));
            assertEq(council.nextToExecute(), pos + 2);
        }
        Vm.Log[] memory logs = vm.getRecordedLogs();

        uint256 k;
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].topics[0] != IDisputes.RequestConsumed.selector) {
                continue;
            }
            assertEq(
                uint256(logs[i].topics[1]),
                ids[order[k++]],
                "consumed in ruling order"
            );
        }
        assertEq(k, n);
        for (uint256 i = 0; i < n; i++) {
            for (uint256 j = 0; j < lists[i].length; j++) {
                assertTrue(council.isBlacklisted(lists[i][j]));
            }
        }
    }

    function _executeInRandomChunks(
        uint256 id,
        address[] memory list,
        uint256 seed
    ) private {
        uint256 from;
        uint256 step;
        while (from < list.length) {
            uint256 size = 1
                + (uint256(keccak256(abi.encode(seed, step++)))
                    % (list.length - from));
            _executeAddChunk(id, list, from, from + size);
            from += size;
        }
    }

    /// @dev Fisher-Yates shuffle of 0..n-1 driven by `seed`.
    function _permutation(uint256 seed, uint256 n)
        private
        pure
        returns (uint256[] memory order)
    {
        order = new uint256[](n);
        for (uint256 i = 0; i < n; i++) {
            order[i] = i;
        }
        for (uint256 i = n - 1; i > 0; i--) {
            uint256 j = uint256(keccak256(abi.encode(seed, "p", i))) % (i + 1);
            (order[i], order[j]) = (order[j], order[i]);
        }
    }
}
