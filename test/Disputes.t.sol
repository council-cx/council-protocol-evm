// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Vm} from "forge-std/Vm.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {IDisputes} from "src/disputes/IDisputes.sol";
import {IArbitrableV2} from "@kleros/arbitration/interfaces/IArbitrableV2.sol";
import {CouncilFixture} from "./CouncilFixture.sol";

/// @title DisputesTest
/// @notice Tests for the Kleros dispute flow: requests, rulings and governance
contract DisputesTest is CouncilFixture {
    event Evidence(uint256 indexed _arbitratorDisputeID, address indexed _party, string _evidence);

    // ------------------------------------------------------------- Requests

    function test_RequestCreatesDisputeAndStoresCommitment() public {
        address[] memory list = _range(0x100, 0x100, 3);
        uint256 disputeID = arbitrator.nextDisputeID();
        uint256 requestId = _requestAdd(list);

        (
            IDisputes.RequestType requestType,
            IDisputes.RequestStatus status,
            address reqRequester,
            uint64 approvalSeq,
            uint32 count,
            uint32 cursor,
            uint256 reqDisputeID,
            bytes32 addressesHash,
            bytes32 remainingHash
        ) = council.requests(requestId);
        assertEq(requestId, 1);
        assertEq(uint256(requestType), uint256(IDisputes.RequestType.Add));
        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Pending));
        assertEq(reqRequester, requester);
        assertEq(approvalSeq, 0);
        assertEq(count, 3);
        assertEq(cursor, 0);
        assertEq(reqDisputeID, disputeID);
        assertEq(addressesHash, _hashFrom(list, 0));
        assertEq(remainingHash, addressesHash);
        assertEq(council.disputeToRequestId(disputeID), requestId);
        assertEq(arbitrator.lastNumberOfChoices(), 2);
        assertEq(arbitrator.lastValue(), cost);
        assertEq(address(arbitrator).balance, cost);
    }

    function test_RequestEmitsEvents() public {
        _blacklistAll(_two(addr1, addr3));
        address[] memory list = _two(addr1, addr3);
        uint256 disputeID = arbitrator.nextDisputeID();
        bytes32 listHash = _hashFrom(list, 0);

        vm.expectEmit(true, true, false, false, address(evidenceModule));
        emit Evidence(disputeID, address(council), "");
        vm.expectEmit(true, true, false, true, address(council));
        emit IArbitrableV2.DisputeRequest(arbitrator, disputeID, REMOVE_TEMPLATE);
        vm.expectEmit(true, true, true, true, address(council));
        emit IDisputes.RequestCreated(2, IDisputes.RequestType.Remove, disputeID, requester, EVIDENCE, 2, listHash);
        vm.expectEmit(true, true, false, true, address(council));
        emit IDisputes.AddressRequested(2, addr1, IDisputes.RequestType.Remove);
        vm.expectEmit(true, true, false, true, address(council));
        emit IDisputes.AddressRequested(2, addr3, IDisputes.RequestType.Remove);
        _requestRemove(list);
    }

    function test_EvidenceJsonCarriesCountAndHashButNotTheList() public {
        address[] memory list = _two(addr1, addr2);
        vm.recordLogs();
        _requestAdd(list);
        Vm.Log[] memory logs = vm.getRecordedLogs();

        string memory evidence;
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].emitter == address(evidenceModule)) evidence = abi.decode(logs[i].data, (string));
        }
        assertEq(
            evidence,
            string.concat(
                '{"name":"Request to add","description":"Submitted by 0x0000000000000000000000000000000000000002',
                " to add 2 address(es). List hash ",
                Strings.toHexString(uint256(_hashFrom(list, 0)), 32),
                '","fileURI":"',
                EVIDENCE,
                '"}'
            )
        );
    }

    function test_EachRequestGetsItsOwnIdAndDispute() public {
        uint256 first = _requestAdd(_one(addr1));
        uint256 second = _requestAdd(_one(addr2));

        assertEq(first, 1);
        assertEq(second, 2);
        assertEq(council.requestCount(), 2);
        assertEq(council.disputeToRequestId(arbitrator.nextDisputeID() - 1), second);
    }

    function test_OverlappingOpenRequestsAreAllowed() public {
        uint256 first = _requestAdd(_two(addr1, addr2));
        uint256 second = _requestAdd(_two(addr2, addr3));

        assertEq(uint256(_status(first)), uint256(IDisputes.RequestStatus.Pending));
        assertEq(uint256(_status(second)), uint256(IDisputes.RequestStatus.Pending));
    }

    function test_MaxSizeRequestIsAccepted() public {
        uint256 max = council.MAX_ADDRESSES_PER_REQUEST();
        address[] memory list = _range(0x1000, 1, max);

        uint256 gasBefore = gasleft();
        uint256 requestId = _requestAdd(list);
        uint256 creationGas = gasBefore - gasleft();

        (,,,, uint32 count,,,,) = council.requests(requestId);
        assertEq(count, max);
        emit log_named_uint("gas to create a max-size request", creationGas);
        assertLt(creationGas, 1_500_000, "creating the largest request stays cheap");
    }

    function testFuzz_RequestAcceptsAnySortedUniqueList(uint256 seed, uint256 n) public {
        address[] memory list = _sortedList(seed, n);
        uint256 requestId = _requestAdd(list);

        (,,,, uint32 count,,, bytes32 addressesHash,) = council.requests(requestId);
        assertEq(count, list.length);
        assertEq(addressesHash, _hashFrom(list, 0));
    }

    // ------------------------------------------------------ Request reverts

    function test_CannotRequestEmptyList() public {
        address[] memory list = new address[](0);
        vm.prank(requester);
        vm.expectRevert("Empty request");
        council.addRequest{value: cost}(list, EVIDENCE);

        vm.prank(requester);
        vm.expectRevert("Empty request");
        council.removeRequest{value: cost}(list, EVIDENCE);
    }

    function test_CannotRequestOversizedList() public {
        address[] memory list = _range(0x1000, 1, council.MAX_ADDRESSES_PER_REQUEST() + 1);
        vm.prank(requester);
        vm.expectRevert("Too many addresses");
        council.addRequest{value: cost}(list, EVIDENCE);
    }

    function test_CannotRequestZeroAddress() public {
        address[] memory list = _two(address(0), addr1);
        vm.prank(requester);
        vm.expectRevert("Zero address");
        council.addRequest{value: cost}(list, EVIDENCE);

        list = _one(address(0));
        vm.prank(requester);
        vm.expectRevert("Zero address");
        council.removeRequest{value: cost}(list, EVIDENCE);
    }

    function test_CannotRequestUnsortedList() public {
        address[] memory list = _two(addr2, addr1);
        vm.prank(requester);
        vm.expectRevert("Addresses not strictly ascending");
        council.addRequest{value: cost}(list, EVIDENCE);
    }

    function test_CannotRequestDuplicateAddress() public {
        address[] memory list = _two(addr1, addr1);
        vm.prank(requester);
        vm.expectRevert("Addresses not strictly ascending");
        council.addRequest{value: cost}(list, EVIDENCE);
    }

    function test_CannotRequestAddIfAnyAddressIsListed() public {
        _blacklist(addr2);

        address[] memory list = _two(addr1, addr2);
        vm.prank(requester);
        vm.expectRevert("Already blacklisted");
        council.addRequest{value: cost}(list, EVIDENCE);
    }

    function test_CannotRequestRemoveIfAnyAddressIsNotListed() public {
        _blacklist(addr1);

        address[] memory list = _two(addr1, addr2);
        vm.prank(requester);
        vm.expectRevert("Not blacklisted");
        council.removeRequest{value: cost}(list, EVIDENCE);
    }

    function test_CannotRequestWithEmptyEvidence() public {
        address[] memory list = _one(addr1);
        vm.prank(requester);
        vm.expectRevert("Empty evidence");
        council.addRequest{value: cost}(list, "");
    }

    function test_CannotRequestWithUnsafeEvidence() public {
        address[] memory list = _one(addr1);
        string[3] memory bad = ['/ipfs/Qm"x', "/ipfs/Qm\\x", "/ipfs/Qm\nx"];
        for (uint256 i = 0; i < bad.length; i++) {
            vm.prank(requester);
            vm.expectRevert("Invalid evidence URI");
            council.addRequest{value: cost}(list, bad[i]);
        }
    }

    function test_CannotRequestWithoutFee() public {
        address[] memory list = _one(addr1);
        uint256 lowFee = cost - 1;
        vm.prank(requester);
        vm.expectRevert("fee too low");
        council.addRequest{value: lowFee}(list, EVIDENCE);

        assertEq(council.requestCount(), 0);
    }

    function testFuzz_CannotRequestListWithAnOrderViolation(uint256 seed, uint256 n, uint256 at) public {
        address[] memory list = _sortedList(seed, n);
        vm.assume(list.length >= 2);
        at = bound(at, 1, list.length - 1);
        list[at] = list[at - 1]; // duplicate of its predecessor breaks strict ascent

        vm.prank(requester);
        vm.expectRevert("Addresses not strictly ascending");
        council.addRequest{value: cost}(list, EVIDENCE);
    }

    // -------------------------------------------------------------- Rulings

    function test_AcceptRulingApprovesWholeRequest() public {
        uint256 requestId = _requestAdd(_two(addr1, addr2));
        _rule(requestId, ACCEPT);

        assertEq(uint256(_status(requestId)), uint256(IDisputes.RequestStatus.Approved));
    }

    function test_RejectedRequestIsKeptAsRecordAndNothingChanges() public {
        address[] memory list = _two(addr1, addr2);
        uint256 requestId = _requestAdd(list);
        (,,,,,, uint256 disputeID,,) = council.requests(requestId);
        _rule(requestId, REJECT);

        (, IDisputes.RequestStatus status,,, uint32 count,, uint256 keptDisputeID, bytes32 addressesHash,) =
            council.requests(requestId);
        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Rejected));
        assertEq(count, 2);
        assertEq(keptDisputeID, disputeID);
        assertEq(addressesHash, _hashFrom(list, 0));
        assertEq(council.disputeToRequestId(disputeID), requestId);
        assertFalse(council.isBlacklisted(addr1));
        assertFalse(council.isBlacklisted(addr2));
    }

    function test_RefusedToRuleEndsRejected() public {
        uint256 requestId = _requestAdd(_one(addr1));
        _rule(requestId, REFUSE);

        assertEq(uint256(_status(requestId)), uint256(IDisputes.RequestStatus.Rejected));
    }

    function test_RejectedAddressesCanBeRequestedAgainAsNewId() public {
        address[] memory list = _two(addr1, addr2);
        uint256 first = _requestAdd(list);
        _rule(first, REJECT);

        uint256 second = _requestAdd(list);

        assertEq(second, first + 1);
        assertEq(uint256(_status(first)), uint256(IDisputes.RequestStatus.Rejected));
        assertEq(uint256(_status(second)), uint256(IDisputes.RequestStatus.Pending));
    }

    function test_RulingEmitsEvent() public {
        uint256 requestId = _requestAdd(_one(addr1));
        (,,,,,, uint256 disputeID,,) = council.requests(requestId);

        vm.expectEmit(true, true, false, true, address(council));
        emit IArbitrableV2.Ruling(arbitrator, disputeID, ACCEPT);
        arbitrator.giveRuling(disputeID, ACCEPT);
    }

    function test_RuleOnlyByArbitrator() public {
        uint256 requestId = _requestAdd(_one(addr1));
        (,,,,,, uint256 disputeID,,) = council.requests(requestId);

        vm.prank(stranger);
        vm.expectRevert("Only arbitrator");
        council.rule(disputeID, ACCEPT);
    }

    function test_RuleRevertsOnUnknownDispute() public {
        vm.prank(address(arbitrator));
        vm.expectRevert("No pending dispute");
        council.rule(42, ACCEPT);
    }

    function test_RuleRevertsOnAlreadyRuledDispute() public {
        uint256 requestId = _requestAdd(_one(addr1));
        _rule(requestId, ACCEPT);
        (,,,,,, uint256 disputeID,,) = council.requests(requestId);

        vm.expectRevert("No pending dispute");
        arbitrator.giveRuling(disputeID, REJECT);
    }

    function test_RuleRevertsOutOfBounds() public {
        uint256 requestId = _requestAdd(_one(addr1));
        (,,,,,, uint256 disputeID,,) = council.requests(requestId);

        vm.expectRevert("Ruling out of bounds");
        arbitrator.giveRuling(disputeID, 3);
    }

    function testFuzz_OnlyAcceptRulingApproves(uint256 ruling) public {
        ruling = bound(ruling, 0, 2);
        uint256 requestId = _requestAdd(_one(addr1));
        _rule(requestId, ruling);

        IDisputes.RequestStatus expected =
            ruling == ACCEPT ? IDisputes.RequestStatus.Approved : IDisputes.RequestStatus.Rejected;
        assertEq(uint256(_status(requestId)), uint256(expected));
    }

    function testFuzz_RuleRevertsAboveChoices(uint256 ruling) public {
        ruling = bound(ruling, 3, type(uint256).max);
        uint256 requestId = _requestAdd(_one(addr1));
        (,,,,,, uint256 disputeID,,) = council.requests(requestId);

        vm.expectRevert("Ruling out of bounds");
        arbitrator.giveRuling(disputeID, ruling);
    }

    // ----------------------------------------------------------- Governance

    function test_OwnerCanUpdateExtraDataAndTemplates() public {
        vm.startPrank(owner);
        council.setArbitratorExtraData(hex"1234");
        council.setTemplateIds(11, 12);
        vm.stopPrank();

        assertEq(council.arbitratorExtraData(), hex"1234");
        assertEq(council.addTemplateId(), 11);
        assertEq(council.removeTemplateId(), 12);
    }

    function test_OnlyOwnerCanUpdateGovernance() public {
        vm.startPrank(stranger);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        council.setArbitratorExtraData(hex"1234");
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, stranger));
        council.setTemplateIds(1, 2);
        vm.stopPrank();
    }
}
