// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Vm} from "../lib/forge-std/src/Vm.sol";
import {CouncilFixture} from "./fixtures/CouncilFixture.sol";
import {IArbitrableV2} from "@kleros/arbitration/interfaces/IArbitrableV2.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {IDisputes} from "src/disputes/IDisputes.sol";

/// @title DisputesTest
/// @notice Tests for the Kleros dispute flow: requests, rulings and governance
contract DisputesTest is CouncilFixture {
    event Evidence(
        uint256 indexed _arbitratorDisputeID, address indexed _party, string _evidence
    );

    // ------------------------------------------------------------- Requests

    function test_RequestCreatesDisputeAndStoresCommitment() public {
        uint256 numberOfAddresses = 3;
        address[] memory list = _range(0x100, 0x100, numberOfAddresses);
        uint256 disputeID = arbitrator.nextDisputeID();
        uint256 requestId = _requestAdd(list);

        (
            IDisputes.RequestStatus status,
            address reqRequester,
            uint64 approvalSeq,
            uint32 count,
            uint32 cursor,
            uint256 reqDisputeID,
            bytes32 actionsHash,
            bytes32 remainingHash
        ) = council.requests(requestId);

        assertEq(requestId, 1);
        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Pending));
        assertEq(reqRequester, requester);
        assertEq(approvalSeq, 0);
        assertEq(count, numberOfAddresses);
        assertEq(cursor, 0);
        assertEq(reqDisputeID, disputeID);
        assertEq(actionsHash, _hashFromAdd(list, 0));
        assertEq(remainingHash, actionsHash);
        assertEq(council.disputeToRequestId(disputeID), requestId);
        assertEq(arbitrator.lastNumberOfChoices(), 2);
        assertEq(arbitrator.lastValue(), cost);
        assertEq(address(arbitrator).balance, cost);
    }

    function test_RequestEmitsEvents() public {
        _blacklistAll(_createList(addr1, addr3));
        address[] memory list = _createList(addr1, addr3);
        uint256 disputeID = arbitrator.nextDisputeID();
        bytes32 listHash = _hashFromRemove(list, 0);

        vm.expectEmit(true, true, true, true, address(council));
        emit IDisputes.RequestCreated(2, disputeID, requester, EVIDENCE, 2, listHash);
        vm.expectEmit(true, true, false, true, address(council));
        emit IDisputes.AddressRequested(2, addr1, IDisputes.ActionType.Remove);
        vm.expectEmit(true, true, false, true, address(council));
        emit IDisputes.AddressRequested(2, addr3, IDisputes.ActionType.Remove);
        vm.expectEmit(true, true, false, false, address(evidenceModule));
        emit Evidence(disputeID, address(council), "");

        _requestRemove(list);
    }

    function test_EvidenceJsonCarriesCountAndHashButNotTheList() public {
        address[] memory list = _createList(addr1, addr2);
        vm.recordLogs();
        _requestAdd(list);
        Vm.Log[] memory logs = vm.getRecordedLogs();

        string memory evidence;
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].emitter == address(evidenceModule)) {
                evidence = abi.decode(logs[i].data, (string));
            }
        }

        assertEq(
            evidence,
            string.concat(
                '{"name":"Request to update blacklist","description":"Created by 0x0000000000000000000000000000000000000002',
                " to update 2 address(es). List hash ",
                Strings.toHexString(uint256(_hashFromAdd(list, 0)), 32),
                '","fileURI":"',
                EVIDENCE,
                '"}'
            )
        );
    }

    function test_EachRequestGetsItsOwnIdAndDispute() public {
        uint256 first = _requestAdd(_createList(addr1));
        uint256 second = _requestAdd(_createList(addr2));

        assertEq(first, 1);
        assertEq(second, 2);
        assertEq(council.requestCount(), 2);
        assertEq(council.disputeToRequestId(arbitrator.nextDisputeID() - 1), second);
        assertEq(council.disputeToRequestId(arbitrator.nextDisputeID() - 2), first);
    }

    function test_OverlappingOpenRequestsAreAllowed() public {
        uint256 first = _requestAdd(_createList(addr1, addr2));
        uint256 second = _requestAdd(_createList(addr2, addr3));

        (IDisputes.RequestStatus statusFirst,,,,,,,) = council.requests(first);
        (IDisputes.RequestStatus statusSecond,,,,,,,) = council.requests(second);

        assertEq(uint256(statusFirst), uint256(IDisputes.RequestStatus.Pending));
        assertEq(uint256(statusSecond), uint256(IDisputes.RequestStatus.Pending));
    }

    function test_MaxSizeRequestIsAccepted() public {
        uint256 max = council.MAX_ADDRESSES_PER_REQUEST();
        address[] memory list = _range(0x1000, 1, max);

        uint256 gasBefore = gasleft();
        uint256 requestId = _requestAdd(list);
        uint256 creationGas = gasBefore - gasleft();

        (,,, uint32 count,,,,) = council.requests(requestId);
        assertEq(count, max);
        emit log_named_uint("gas to create a max-size request", creationGas);
        assertLt(creationGas, 1_500_000, "creating the largest request stays cheap");
    }

    function testFuzz_RequestAcceptsAnySortedUniqueList(uint256 seed, uint256 n) public {
        address[] memory list = _sortedList(seed, n);
        uint256 requestId = _requestAdd(list);

        (,,, uint32 count,,, bytes32 actionsHash,) = council.requests(requestId);
        assertEq(count, list.length);
        assertEq(actionsHash, _hashFromAdd(list, 0));
    }

    // ------------------------------------------------------ Request reverts

    function test_CannotRequestEmptyList() public {
        address[] memory list = new address[](0);
        vm.prank(requester);
        vm.expectRevert(IDisputes.EmptyRequest.selector);
        council.createRequest{value: cost}(_addActions(list), EVIDENCE);

        vm.prank(requester);
        vm.expectRevert(IDisputes.EmptyRequest.selector);
        council.createRequest{value: cost}(_removeActions(list), EVIDENCE);
    }

    function test_CannotRequestOversizedList() public {
        address[] memory list = _range(0x1000, 1, council.MAX_ADDRESSES_PER_REQUEST() + 1);
        vm.prank(requester);
        vm.expectRevert(IDisputes.TooManyAddresses.selector);
        council.createRequest{value: cost}(_addActions(list), EVIDENCE);
    }

    function test_CannotRequestZeroAddress() public {
        address[] memory list = _createList(address(0), addr1);
        vm.prank(requester);
        vm.expectRevert(IDisputes.ZeroAddress.selector);
        council.createRequest{value: cost}(_addActions(list), EVIDENCE);

        list = _createList(address(0));
        vm.prank(requester);
        vm.expectRevert(IDisputes.ZeroAddress.selector);
        council.createRequest{value: cost}(_removeActions(list), EVIDENCE);
    }

    function test_CannotRequestUnsortedList() public {
        address[] memory list = _createList(addr2, addr1);
        vm.prank(requester);
        vm.expectRevert(IDisputes.AddressesNotStrictlyAscending.selector);
        council.createRequest{value: cost}(_addActions(list), EVIDENCE);
    }

    function test_CannotRequestDuplicateAddress() public {
        address[] memory list = _createList(addr1, addr1);
        vm.prank(requester);
        vm.expectRevert(IDisputes.AddressesNotStrictlyAscending.selector);
        council.createRequest{value: cost}(_addActions(list), EVIDENCE);
    }

    function test_CannotRequestWithEmptyEvidence() public {
        address[] memory list = _createList(addr1);
        vm.prank(requester);
        vm.expectRevert(IDisputes.EmptyEvidence.selector);
        council.createRequest{value: cost}(_addActions(list), "");
    }

    function test_CannotRequestWithUnsafeEvidence() public {
        address[] memory list = _createList(addr1);
        string[3] memory bad = ['/ipfs/Qm"x', "/ipfs/Qm\\x", "/ipfs/Qm\nx"];
        for (uint256 i = 0; i < bad.length; i++) {
            vm.prank(requester);
            vm.expectRevert(IDisputes.InvalidEvidenceURI.selector);
            council.createRequest{value: cost}(_addActions(list), bad[i]);
        }
    }

    function test_CannotRequestWithoutFee() public {
        address[] memory list = _createList(addr1);
        uint256 lowFee = cost - 1;
        vm.prank(requester);
        vm.expectRevert("fee too low");
        council.createRequest{value: lowFee}(_addActions(list), EVIDENCE);

        assertEq(council.requestCount(), 0);
    }

    function testFuzz_CannotRequestListWithAnOrderViolation(
        uint256 seed,
        uint256 n,
        uint256 position
    ) public {
        address[] memory list = _sortedList(seed, n);
        vm.assume(list.length >= 2);
        position = bound(position, 1, list.length - 1);

        // duplicating the predecessor value breaks strict ascent
        list[position] = list[position - 1];

        vm.prank(requester);
        vm.expectRevert(IDisputes.AddressesNotStrictlyAscending.selector);
        council.createRequest{value: cost}(_addActions(list), EVIDENCE);
    }

    // -------------------------------------------------------------- Rulings

    function test_AcceptRulingApprovesWholeRequest() public {
        uint256 requestId = _requestAdd(_createList(addr1, addr2));
        _rule(requestId, IDisputes.DisputeRuling.Accept);

        (IDisputes.RequestStatus status,,,,,,,) = council.requests(requestId);
        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Approved));
    }

    function test_RejectedRequestIsKeptAsRecordAndNothingChanges() public {
        address[] memory list = _createList(addr1, addr2);
        uint256 requestId = _requestAdd(list);
        (,,,,, uint256 disputeID,,) = council.requests(requestId);
        _rule(requestId, IDisputes.DisputeRuling.Reject);

        (
            IDisputes.RequestStatus status,,,
            uint32 count,,
            uint256 keptDisputeID,
            bytes32 actionsHash,
        ) = council.requests(requestId);

        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Rejected));
        assertEq(count, 2);
        assertEq(keptDisputeID, disputeID);
        assertEq(actionsHash, _hashFromAdd(list, 0));
        assertEq(council.disputeToRequestId(disputeID), requestId);
        assertFalse(council.isBlacklisted(addr1));
        assertFalse(council.isBlacklisted(addr2));
    }

    function test_RefusedToRuleEndsRejected() public {
        uint256 requestId = _requestAdd(_createList(addr1));
        _rule(requestId, IDisputes.DisputeRuling.RefuseToArbitrate);

        (IDisputes.RequestStatus status,,,,,,,) = council.requests(requestId);
        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Rejected));
    }

    function test_RejectedAddressesCanBeRequestedAgainAsNewId() public {
        address[] memory list = _createList(addr1, addr2);
        uint256 first = _requestAdd(list);
        _rule(first, IDisputes.DisputeRuling.Reject);

        uint256 second = _requestAdd(list);

        (IDisputes.RequestStatus statusFirst,,,,,,,) = council.requests(first);
        (IDisputes.RequestStatus statusSecond,,,,,,,) = council.requests(second);

        assertEq(second, first + 1);
        assertEq(uint256(statusFirst), uint256(IDisputes.RequestStatus.Rejected));
        assertEq(uint256(statusSecond), uint256(IDisputes.RequestStatus.Pending));
    }

    function test_RulingEmitsEvent() public {
        uint256 requestId = _requestAdd(_createList(addr1));
        (,,,,, uint256 disputeID,,) = council.requests(requestId);

        vm.expectEmit(true, true, false, true, address(council));
        emit IArbitrableV2.Ruling(
            arbitrator, disputeID, uint256(IDisputes.DisputeRuling.Accept)
        );
        arbitrator.giveRuling(disputeID, uint256(IDisputes.DisputeRuling.Accept));
    }

    function test_RuleOnlyByArbitrator() public {
        uint256 requestId = _requestAdd(_createList(addr1));
        (,,,,, uint256 disputeID,,) = council.requests(requestId);

        vm.prank(stranger);
        vm.expectRevert(IDisputes.OnlyArbitrator.selector);
        council.rule(disputeID, uint256(IDisputes.DisputeRuling.Accept));
    }

    function test_RuleRevertsOnUnknownDispute() public {
        vm.prank(address(arbitrator));
        vm.expectRevert(IDisputes.NoPendingDispute.selector);
        council.rule(42, uint256(IDisputes.DisputeRuling.Accept));
    }

    function test_RuleRevertsOnAlreadyRuledDispute() public {
        uint256 requestId = _requestAdd(_createList(addr1));
        _rule(requestId, IDisputes.DisputeRuling.Accept);
        (,,,,, uint256 disputeID,,) = council.requests(requestId);

        vm.expectRevert(IDisputes.NoPendingDispute.selector);
        arbitrator.giveRuling(disputeID, uint256(IDisputes.DisputeRuling.Reject));
    }

    function test_RuleRevertsOutOfBounds() public {
        uint256 requestId = _requestAdd(_createList(addr1));
        (,,,,, uint256 disputeID,,) = council.requests(requestId);

        vm.expectRevert(IDisputes.RulingOutOfBounds.selector);
        arbitrator.giveRuling(disputeID, uint256(IDisputes.DisputeRuling.Reject) + 1);
    }

    function test_InvalidActionTypeIsRejectedOnCreate() public {
        IDisputes.Action[] memory actions = new IDisputes.Action[](1);
        actions[0] = IDisputes.Action({
            addr: addr1, requiredIndex: 0, actionType: IDisputes.ActionType.None
        });

        vm.prank(requester);
        vm.expectRevert(IDisputes.InvalidActionType.selector);
        council.createRequest{value: cost}(actions, EVIDENCE);
    }

    function testFuzz_RulingAndRequestStatusMatchAfterRuling(uint256 ruling) public {
        ruling = bound(ruling, 0, uint256(IDisputes.DisputeRuling.Reject));
        uint256 requestId = _requestAdd(_createList(addr1));
        _rule(requestId, IDisputes.DisputeRuling(ruling));

        IDisputes.RequestStatus expected = ruling == uint256(IDisputes.DisputeRuling.Accept)
            ? IDisputes.RequestStatus.Approved
            : IDisputes.RequestStatus.Rejected;

        (IDisputes.RequestStatus status,,,,,,,) = council.requests(requestId);
        assertEq(uint256(status), uint256(expected));
    }

    function testFuzz_RuleRevertsAboveChoices(uint256 ruling) public {
        ruling = bound(ruling, uint256(IDisputes.DisputeRuling.Reject) + 1, type(uint256).max);
        uint256 requestId = _requestAdd(_createList(addr1));
        (,,,,, uint256 disputeID,,) = council.requests(requestId);

        vm.expectRevert(IDisputes.RulingOutOfBounds.selector);
        arbitrator.giveRuling(disputeID, ruling);
    }
}
