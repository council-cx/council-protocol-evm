// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {console} from "forge-std/console.sol";
import {IDisputes} from "src/disputes/IDisputes.sol";
import {CouncilFixture} from "./fixtures/CouncilFixture.sol";

/// @title CouncilE2ETest
/// @notice End-to-end flows through request, Kleros ruling and chunked blacklist execution
contract CouncilE2ETest is CouncilFixture {
    function test_E2E_MixedRequestCanRemoveAndAddInSameExecution() public {
        _blacklist(addr1);

        IDisputes.Action[] memory actions = new IDisputes.Action[](2);
        actions[0] = IDisputes.Action({addr: addr1, requiredIndex: 0, actionType: IDisputes.ActionType.Remove});
        actions[1] = IDisputes.Action({addr: addr2, requiredIndex: 0, actionType: IDisputes.ActionType.Add});
        uint256 requestId = _request(actions);
        _approve(requestId);

        IDisputes.Action[] memory chunk = new IDisputes.Action[](2);
        chunk[0] = IDisputes.Action({addr: addr1, requiredIndex: 0, actionType: IDisputes.ActionType.Remove});
        chunk[1] = IDisputes.Action({addr: addr2, requiredIndex: 0, actionType: IDisputes.ActionType.Add});
        council.executeRequest(requestId, chunk, bytes32(0));

        assertFalse(council.isBlacklisted(addr1));
        assertTrue(council.isBlacklisted(addr2));

        (IDisputes.RequestStatus status,,,,,,,) = council.requests(requestId);
        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Executed));
    }

    function test_E2E_AddThenRemoveLifecycle() public {
        address[] memory list = _two(addr1, addr2);
        uint256 addId = _requestAdd(list);
        assertFalse(council.isBlacklisted(addr1));

        _rule(addId, ACCEPT);
        assertFalse(council.isBlacklisted(addr1)); // ruling alone does not mutate the list

        executor = stranger;
        _executeAdd(addId, list);
        executor = address(0);
        assertTrue(council.isBlacklisted(addr1));
        assertTrue(council.isBlacklisted(addr2));
        assertEq(council.getBlacklistSize(), 2);

        (IDisputes.RequestStatus status,,,,,,,) = council.requests(addId);
        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Executed));

        uint256 removeId = _approveRemove(list);
        executor = stranger;
        _executeRemove(removeId, list);
        executor = address(0);
        assertFalse(council.isBlacklisted(addr1));
        assertFalse(council.isBlacklisted(addr2));

        (IDisputes.RequestStatus removeStatus,,,,,,,) = council.requests(removeId);
        (IDisputes.RequestStatus addStatus,,,,,,,) = council.requests(addId);
        assertEq(uint256(removeStatus), uint256(IDisputes.RequestStatus.Executed));
        assertEq(uint256(addStatus), uint256(IDisputes.RequestStatus.Executed)); // old record untouched
    }

    function test_E2E_ChunkedExecutionAcrossTransactionsAndCallers() public {
        address[] memory list = _range(0x100, 0x10, 7);
        uint256 requestId = _approveAdd(list);

        executor = stranger;
        _executeAddChunk(requestId, list, 0, 3);

        (IDisputes.RequestStatus statusInChunk1,,,, uint32 cursor,,,) = council.requests(requestId);

        assertEq(cursor, 3);
        assertEq(uint256(statusInChunk1), uint256(IDisputes.RequestStatus.Approved));

        executor = requester;
        _executeAddChunk(requestId, list, 3, 4);
        (IDisputes.RequestStatus statusInChunk2,,,,,,,) = council.requests(requestId);
        assertEq(uint256(statusInChunk2), uint256(IDisputes.RequestStatus.Approved));

        executor = addr1;
        _executeAddChunk(requestId, list, 4, 7);

        (IDisputes.RequestStatus statusInChunk3,,,,,,,) = council.requests(requestId);
        assertEq(uint256(statusInChunk3), uint256(IDisputes.RequestStatus.Executed));

        assertEq(council.getBlacklistSize(), 7);
        for (uint256 i = 0; i < list.length; i++) {
            assertTrue(council.isBlacklisted(list[i]));
        }
    }

    function test_E2E_RejectedRequestLeavesRecordAndSameSetCanBeRequestedAnew() public {
        address[] memory list = _two(addr1, addr2);
        uint256 first = _requestAdd(list);
        _rule(first, REJECT);

        uint256 second = _blacklistAll(list);

        (IDisputes.RequestStatus statusOfRejected,,,,,,,) = council.requests(first);
        assertEq(uint256(statusOfRejected), uint256(IDisputes.RequestStatus.Rejected));

        (IDisputes.RequestStatus statusOfExecuted,,,,,,,) = council.requests(second);
        assertEq(uint256(statusOfExecuted), uint256(IDisputes.RequestStatus.Executed));
        assertTrue(council.isBlacklisted(addr1));
        assertTrue(council.isBlacklisted(addr2));
    }

    function test_E2E_RejectedRemoveKeepsAddressesListed() public {
        address[] memory list = _two(addr1, addr2);
        _blacklistAll(list);

        uint256 removeId = _requestRemove(list);
        _rule(removeId, REJECT);

        assertTrue(council.isBlacklisted(addr1));
        assertTrue(council.isBlacklisted(addr2));

        (IDisputes.RequestStatus statusOfRejectedRemove,,,,,,,) = council.requests(removeId);
        assertEq(uint256(statusOfRejectedRemove), uint256(IDisputes.RequestStatus.Rejected));
    }

    function test_E2E_ConcurrentDisputesResolveIndependently() public {
        uint256 r1 = _requestAdd(_one(addr1));
        uint256 r2 = _requestAdd(_one(addr2));
        uint256 r3 = _requestAdd(_one(addr3));

        _rule(r2, ACCEPT);
        _rule(r1, REJECT);
        _rule(r3, ACCEPT);

        _executeAdd(r2, _one(addr2));
        _executeAdd(r3, _one(addr3));

        assertFalse(council.isBlacklisted(addr1));
        assertTrue(council.isBlacklisted(addr2));
        assertTrue(council.isBlacklisted(addr3));
        assertEq(council.getBlacklistSize(), 2);
    }

    function test_E2E_OverlappingRequestsSecondExecutesWithSkips() public {
        address[] memory a = _range(0x100, 0x100, 4); // 100..400
        address[] memory b = _range(0x300, 0x100, 4); // 300..600
        uint256 idA = _approveAdd(a);
        uint256 idB = _approveAdd(b);

        _executeAdd(idA, a);
        _executeAddChunk(idB, b, 0, 2); // 300 and 400 are skipped
        _executeAddChunk(idB, b, 2, 4);

        (IDisputes.RequestStatus statusOfB,,,,,,,) = council.requests(idB);
        assertEq(uint256(statusOfB), uint256(IDisputes.RequestStatus.Executed));

        assertEq(council.getBlacklistSize(), 6);
        assertTrue(council.isBlacklisted(address(0x600)));
    }

    function test_E2E_RootHistoryGrowsWithEachExecutedChunk() public {
        _blacklist(addr1);
        uint256 rootAfterFirst = council.getRoot();

        _blacklist(addr2);

        assertNotEq(council.getRoot(), rootAfterFirst);
        assertEq(council.getRootHistory().length, 2);
        assertEq(council.getBlacklistSize(), 2);
    }

    function test_E2E_FeesAccumulateInArbitrator() public {
        _blacklist(addr1);
        _approveRemove(_one(addr1));

        assertEq(address(arbitrator).balance, cost * 2);
        assertEq(address(council).balance, 0);
    }

    function test_E2E_GasOfNineAddressesInTwoChunks() public {
        address[] memory list = _range(0x100, 0x100, 9);
        uint256 requestId = _approveAdd(list);

        uint256 gasBefore = gasleft();
        _executeAddChunk(requestId, list, 0, 4);
        uint256 firstChunk = gasBefore - gasleft();
        gasBefore = gasleft();
        _executeAddChunk(requestId, list, 4, 9);
        uint256 secondChunk = gasBefore - gasleft();

        console.log("gas first 4-address chunk (incl. test mirror):", firstChunk);
        console.log("gas second 5-address chunk (incl. test mirror):", secondChunk);

        (IDisputes.RequestStatus status,,,,,,,) = council.requests(requestId);
        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Executed));
    }

    // ----------------------------------------------------------------- Fuzz

    /// forge-config: default.fuzz.runs = 32
    function testFuzz_E2E_AnyChunkSplitExecutesTheWholeList(uint256 seed, uint256 n) public {
        address[] memory list = _sortedList(seed, n);
        uint256 requestId = _approveAdd(list);

        uint256 from;
        uint256 step;
        while (from < list.length) {
            uint256 size = 1 + (uint256(keccak256(abi.encode(seed, step++))) % (list.length - from));
            executor = address(uint160(0x5000 + step)); // a different caller each time
            _executeAddChunk(requestId, list, from, from + size);
            from += size;

            (,,,, uint32 cursor,,,) = council.requests(requestId);
            assertEq(cursor, from);
        }

        (IDisputes.RequestStatus status,,,,,,,) = council.requests(requestId);
        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Executed));
        assertEq(council.getBlacklistSize(), list.length);

        for (uint256 i = 0; i < list.length; i++) {
            assertTrue(council.isBlacklisted(list[i]));
        }
    }

    /// forge-config: default.fuzz.runs = 32
    function testFuzz_E2E_AddThenRemoveSplitList(uint256 seed, uint256 n) public {
        address[] memory list = _sortedList(seed, n);
        _blacklistAll(list);

        uint256 removeId = _approveRemove(list);
        uint256 half = list.length / 2;
        if (half > 0) _executeRemoveChunk(removeId, list, 0, half);
        _executeRemoveChunk(removeId, list, half, list.length);

        (IDisputes.RequestStatus status,,,,,,,) = council.requests(removeId);
        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Executed));
        assertEq(council.getBlacklistSize(), 0);

        for (uint256 i = 0; i < list.length; i++) {
            assertFalse(council.isBlacklisted(list[i]));
        }
    }

    /// forge-config: default.fuzz.runs = 32
    function testFuzz_E2E_OverlappingRequestsAlwaysFinish(uint16 maskA, uint16 maskB) public {
        maskA = uint16(bound(maskA, 1, 511)); // 9 bits: at most MAX_ADDRESSES_PER_REQUEST addresses
        maskB = uint16(bound(maskB, 1, 511));
        address[] memory a = _fromMask(maskA);
        address[] memory b = _fromMask(maskB);
        uint256 idA = _approveAdd(a);
        uint256 idB = _approveAdd(b);

        _executeAdd(idA, a);
        _executeAdd(idB, b);

        (IDisputes.RequestStatus statusB,,,,,,,) = council.requests(idB);
        assertEq(uint256(statusB), uint256(IDisputes.RequestStatus.Executed));
        assertEq(council.getBlacklistSize(), _popcount(uint256(maskA) | uint256(maskB)));

        for (uint256 i = 0; i < b.length; i++) {
            assertTrue(council.isBlacklisted(b[i]));
        }
    }

    /// @dev Address `0x100 * (i + 1)` is in the list when bit `i` is set; the list stays ascending.
    function _fromMask(uint16 mask) private pure returns (address[] memory list) {
        list = new address[](_popcount(mask));
        uint256 k;
        for (uint256 i = 0; i < 16; i++) {
            if (mask & (1 << i) != 0) list[k++] = address(uint160(0x100 * (i + 1)));
        }
    }

    function _popcount(uint256 x) private pure returns (uint256 count) {
        for (; x != 0; x >>= 1) {
            count += x & 1;
        }
    }
}
