// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Vm} from "forge-std/Vm.sol";
import {IDisputes} from "src/disputes/IDisputes.sol";
import {IArbitrableV2} from "@kleros/arbitration/interfaces/IArbitrableV2.sol";
import {CouncilFixture} from "./CouncilFixture.sol";

/// @title DisputesTest
/// @notice Tests for the Kleros dispute flow: requests, rulings and governance
contract DisputesTest is CouncilFixture {
    event Evidence(uint256 indexed _arbitratorDisputeID, address indexed _party, string _evidence);
    event RequestCreated(
        address indexed addr,
        IDisputes.RequestType indexed requestType,
        uint256 indexed disputeID,
        address requester,
        string evidenceURI
    );

    // ------------------------------------------------------------- Requests

    function test_RequestCreatesDisputeAndSubmitsEvidence() public {
        uint256 disputeID = _requestAdd(addr1);

        (IDisputes.RequestType requestType, IDisputes.RequestStatus status, uint256 requestDisputeID) =
            council.requests(addr1);
        assertEq(uint256(requestType), uint256(IDisputes.RequestType.Add));
        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Pending));
        assertEq(requestDisputeID, disputeID);
        assertEq(council.disputeToAddress(disputeID), addr1);
        assertEq(arbitrator.lastNumberOfChoices(), 2);
        assertEq(arbitrator.lastValue(), cost);
        assertEq(address(arbitrator).balance, cost);
    }

    function test_RequestEmitsEvents() public {
        _blacklist(addr1);
        uint256 disputeID = arbitrator.nextDisputeID();

        vm.expectEmit(true, true, false, false, address(evidenceModule));
        emit Evidence(disputeID, address(council), "");
        vm.expectEmit(true, true, false, true, address(council));
        emit IArbitrableV2.DisputeRequest(arbitrator, disputeID, REMOVE_TEMPLATE);
        vm.expectEmit(true, true, true, true, address(council));
        emit RequestCreated(addr1, IDisputes.RequestType.Remove, disputeID, requester, EVIDENCE);
        _requestRemove(addr1);
    }

    function test_EvidenceJsonContainsIpfsUri() public {
        vm.recordLogs();
        _requestAdd(addr1);
        Vm.Log[] memory logs = vm.getRecordedLogs();

        string memory evidence;
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].emitter == address(evidenceModule)) evidence = abi.decode(logs[i].data, (string));
        }
        assertEq(
            evidence,
            string.concat(
                '{"name":"Request to add","description":"Submitted by 0x0000000000000000000000000000000000000002',
                ' to add 0x0000000000000000000000000000000000000100","fileURI":"',
                EVIDENCE,
                '"}'
            )
        );
    }

    function test_CannotOpenSecondRequestWhilePending() public {
        _requestAdd(addr1);

        vm.prank(requester);
        vm.expectRevert("Request already open");
        council.addRequest{value: cost}(addr1, EVIDENCE);
    }

    function test_CannotOpenSecondRequestWhileApproved() public {
        _approveAdd(addr1);

        vm.prank(requester);
        vm.expectRevert("Request already open");
        council.addRequest{value: cost}(addr1, EVIDENCE);
    }

    function test_CannotRequestWithEmptyEvidence() public {
        vm.prank(requester);
        vm.expectRevert("Empty evidence");
        council.addRequest{value: cost}(addr1, "");
    }

    function test_CannotRequestWithUnsafeEvidence() public {
        string[3] memory bad = ['/ipfs/Qm"x', "/ipfs/Qm\\x", "/ipfs/Qm\nx"];
        for (uint256 i = 0; i < bad.length; i++) {
            vm.prank(requester);
            vm.expectRevert("Invalid evidence URI");
            council.addRequest{value: cost}(addr1, bad[i]);
        }
    }

    function test_CannotRequestWithoutFee() public {
        vm.prank(requester);
        vm.expectRevert("fee too low");
        council.addRequest{value: cost - 1}(addr1, EVIDENCE);

        assertEq(uint256(_requestStatus(addr1)), uint256(IDisputes.RequestStatus.None));
    }

    // -------------------------------------------------------------- Rulings

    function test_AddRevertsWithoutRequest() public {
        vm.expectRevert("No positive ruling");
        council.add(addr1, SENTINEL_INDEX);
    }

    function test_AddRevertsWhileDisputePending() public {
        _requestAdd(addr1);

        vm.expectRevert("No positive ruling");
        council.add(addr1, SENTINEL_INDEX);
    }

    function test_AddRevertsOnRefusedOrRejectedRuling() public {
        uint256 disputeID = _requestAdd(addr1);
        arbitrator.giveRuling(disputeID, REFUSE);

        vm.expectRevert("No positive ruling");
        council.add(addr1, SENTINEL_INDEX);

        disputeID = _requestAdd(addr1); // rejected request frees the slot
        arbitrator.giveRuling(disputeID, REJECT);

        vm.expectRevert("No positive ruling");
        council.add(addr1, SENTINEL_INDEX);
        assertFalse(council.isBlacklisted(addr1));
    }

    function test_RemoveRevertsWithAddApproval() public {
        _blacklist(addr1);
        _approveAdd(addr2);

        // addr2 only has an Add approval, so a remove cannot ride on it
        vm.expectRevert("No positive ruling");
        council.remove(addr2, SENTINEL_INDEX);
    }

    function test_RulingAndConsumptionEmitEvents() public {
        uint256 disputeID = _requestAdd(addr1);

        vm.expectEmit(true, true, false, true, address(council));
        emit IArbitrableV2.Ruling(arbitrator, disputeID, ACCEPT);
        arbitrator.giveRuling(disputeID, ACCEPT);

        vm.expectEmit(true, true, false, false, address(council));
        emit IDisputes.RequestConsumed(addr1, IDisputes.RequestType.Add);
        council.add(addr1, SENTINEL_INDEX);
    }

    function test_ApprovalCannotBeReplayed() public {
        _blacklist(addr1);

        vm.expectRevert("No positive ruling");
        council.add(addr1, SENTINEL_INDEX);

        assertEq(uint256(_requestStatus(addr1)), uint256(IDisputes.RequestStatus.None));
    }

    function test_RequestSlotClearedAfterConsume() public {
        uint256 disputeID = arbitrator.nextDisputeID();
        _blacklist(addr1);

        assertEq(council.disputeToAddress(disputeID), address(0));
        _requestRemove(addr1); // a remove request can now be opened
    }

    function test_RuleOnlyByArbitrator() public {
        uint256 disputeID = _requestAdd(addr1);

        vm.prank(stranger);
        vm.expectRevert("Only arbitrator");
        council.rule(disputeID, ACCEPT);
    }

    function test_RuleRevertsOnUnknownOrAlreadyRuledDispute() public {
        vm.prank(address(arbitrator));
        vm.expectRevert("No pending dispute");
        council.rule(42, ACCEPT);

        uint256 disputeID = _requestAdd(addr1);
        arbitrator.giveRuling(disputeID, ACCEPT);

        vm.expectRevert("No pending dispute");
        arbitrator.giveRuling(disputeID, ACCEPT);
    }

    function test_RuleRevertsOutOfBounds() public {
        uint256 disputeID = _requestAdd(addr1);

        vm.expectRevert("Ruling out of bounds");
        arbitrator.giveRuling(disputeID, 3);
    }

    function testFuzz_OnlyAcceptRulingUnlocksAdd(uint256 ruling) public {
        ruling = bound(ruling, 0, 2);
        uint256 disputeID = _requestAdd(addr1);
        arbitrator.giveRuling(disputeID, ruling);
        vm.prank(stranger);
        if (ruling != ACCEPT) vm.expectRevert("No positive ruling");
        council.add(addr1, SENTINEL_INDEX);

        assertEq(council.isBlacklisted(addr1), ruling == ACCEPT);
    }

    function testFuzz_RuleRevertsAboveChoices(uint256 ruling) public {
        ruling = bound(ruling, 3, type(uint256).max);
        uint256 disputeID = _requestAdd(addr1);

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
