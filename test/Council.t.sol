// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {Test} from "forge-std/Test.sol";
import {Vm} from "forge-std/Vm.sol";
import {Council} from "src/Council.sol";
import {IDisputes} from "src/disputes/IDisputes.sol";
import {IArbitrableV2} from "@kleros/arbitration/interfaces/IArbitrableV2.sol";
import {LeanIMTPlus, LeanIMTPlusData, LeanIMTPlusProof} from "@zk-kit/lean-imt-plus/LeanIMTPlus.sol";
import {MockArbitrator, MockEvidenceModule} from "./mocks/MockKleros.sol";

/// @title CouncilTest
/// @notice Tests for the Council contract: blacklist plus Kleros dispute flow
/// @dev These tests verify the basic tree operations. Full ZK proof generation
/// happens off-chain using Circom/SNARKs and cannot be tested here.
contract CouncilTest is Test {
    event Evidence(uint256 indexed _arbitratorDisputeID, address indexed _party, string _evidence);
    event RequestCreated(
        address indexed addr,
        IDisputes.RequestType indexed requestType,
        uint256 indexed disputeID,
        address requester,
        string evidenceURI
    );

    uint256 internal constant ACCEPT = 1;
    uint256 internal constant REJECT = 2;
    uint256 internal constant ADD_TEMPLATE = 7;
    uint256 internal constant REMOVE_TEMPLATE = 8;
    string internal constant EVIDENCE = "/ipfs/QmWQV5ZFFhEJiW8Lm7ay2zLxC2XS4wx1b2W7FfdrLMyQQc";

    uint256 internal cost;
    Council public council;
    MockArbitrator public arbitrator;
    MockEvidenceModule public evidenceModule;
    address public owner = address(0x1);
    address public requester = address(0x2);
    address public stranger = address(0x999);
    // Use addresses with predictable uint160 values for testing
    address public addr1 = address(0x0000000000000000000000000000000000000100);
    address public addr2 = address(0x0000000000000000000000000000000000000200);
    address public addr3 = address(0x0000000000000000000000000000000000000300);

    function setUp() public {
        arbitrator = new MockArbitrator();
        evidenceModule = new MockEvidenceModule();
        council = new Council(
            owner,
            arbitrator,
            evidenceModule,
            abi.encode(uint256(1), uint256(3), uint256(1)),
            ADD_TEMPLATE,
            REMOVE_TEMPLATE
        );
        cost = arbitrator.COST();
        vm.deal(requester, 10 ether);
    }

    // ---------------------------------------------------------------- Helpers

    function _request(address addr, bool isAdd) internal returns (uint256 disputeID) {
        disputeID = arbitrator.nextDisputeID();
        vm.prank(requester);
        if (isAdd) {
            council.addRequest{value: cost}(addr, EVIDENCE);
        } else {
            council.removeRequest{value: cost}(addr, EVIDENCE);
        }
    }

    function _approve(address addr, bool isAdd) internal {
        uint256 disputeID = _request(addr, isAdd);
        arbitrator.giveRuling(disputeID, ACCEPT);
    }

    function _requestStatus(address addr) internal view returns (IDisputes.RequestStatus status) {
        (, status,) = council.requests(addr);
    }

    function _blacklist(address addr) internal {
        _approve(addr, true);
        council.add(addr, 0);
    }

    // -------------------------------------------------------- Add / remove flow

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

    function test_RemoveClearsMapping() public {
        _blacklist(addr1);
        _approve(addr1, false);

        council.remove(addr1, 0);

        assertFalse(council.isBlacklisted(addr1));
    }

    function test_AnyoneCanRemoveAfterApproval() public {
        _blacklist(addr1);
        _approve(addr1, false);

        vm.prank(stranger);
        council.remove(addr1, 0);

        assertFalse(council.isBlacklisted(addr1));
    }

    function test_CannotAddZeroAddress() public {
        vm.prank(requester);
        vm.expectRevert("Zero address");
        council.addRequest{value: cost}(address(0), EVIDENCE);

        vm.expectRevert("No positive ruling");
        council.add(address(0), 0);
    }

    function test_RootChangesWhenAddressAdded() public {
        uint256 rootBefore = council.getRoot();
        require(rootBefore == 0, "Initial root should be 0");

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

    function test_CannotRequestAddForListedAddress() public {
        _blacklist(addr1);

        vm.prank(requester);
        vm.expectRevert("Already blacklisted");
        council.addRequest{value: cost}(addr1, EVIDENCE);
    }

    function test_AnyoneCanAddAfterApproval() public {
        _approve(addr1, true);

        vm.prank(stranger);
        council.add(addr1, 0);

        assertTrue(council.isBlacklisted(addr1));
    }

    function test_StrangerCannotAddOrRemoveWithoutRuling() public {
        vm.startPrank(stranger);
        vm.expectRevert("No positive ruling");
        council.add(addr1, 0);
        vm.expectRevert("No positive ruling");
        council.remove(addr1, 0);
        vm.stopPrank();
    }

    function test_CannotRequestRemoveForNonBlacklistedAddress() public {
        vm.prank(requester);
        vm.expectRevert("Not blacklisted");
        council.removeRequest{value: cost}(addr1, EVIDENCE);
    }

    function test_ProofVerificationStructure() public {
        // This test demonstrates the proof verification interface
        // Actual proof generation happens off-chain with Circom/SNARKs

        _blacklist(addr1);

        // Create a mock proof structure (this would be generated off-chain)
        LeanIMTPlusProof memory mockProof = LeanIMTPlusProof({
            proofType: 1, // non-membership proof
            root: council.getRoot(),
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

    // ------------------------------------------------------------- Requests

    function test_RequestCreatesDisputeAndSubmitsEvidence() public {
        uint256 disputeID = _request(addr1, true);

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
        _request(addr1, false);
    }

    function test_EvidenceJsonContainsIpfsUri() public {
        vm.recordLogs();
        _request(addr1, true);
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
        _request(addr1, true);

        vm.prank(requester);
        vm.expectRevert("Request already open");
        council.addRequest{value: cost}(addr1, EVIDENCE);
    }

    function test_CannotOpenSecondRequestWhileApproved() public {
        _approve(addr1, true);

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

    // ---------------------------------------------------------------- Rulings

    function test_AddRevertsWithoutRequest() public {
        vm.expectRevert("No positive ruling");
        council.add(addr1, 0);
    }

    function test_AddRevertsWhileDisputePending() public {
        _request(addr1, true);

        vm.expectRevert("No positive ruling");
        council.add(addr1, 0);
    }

    function test_AddRevertsOnRefusedOrRejectedRuling() public {
        uint256 disputeID = _request(addr1, true);
        arbitrator.giveRuling(disputeID, 0); // refused to rule

        vm.expectRevert("No positive ruling");
        council.add(addr1, 0);

        disputeID = _request(addr1, true); // rejected request frees the slot
        arbitrator.giveRuling(disputeID, REJECT);

        vm.expectRevert("No positive ruling");
        council.add(addr1, 0);
        assertFalse(council.isBlacklisted(addr1));
    }

    function test_RemoveRevertsWithAddApproval() public {
        _blacklist(addr1);
        _approve(addr2, true);

        // addr2 only has an Add approval, so a remove cannot ride on it
        vm.expectRevert("No positive ruling");
        council.remove(addr2, 0);
    }

    function test_ApprovalCannotBeReplayed() public {
        _blacklist(addr1);

        vm.expectRevert("No positive ruling");
        council.add(addr1, 0);

        assertEq(uint256(_requestStatus(addr1)), uint256(IDisputes.RequestStatus.None));
    }

    function test_RequestSlotClearedAfterConsume() public {
        uint256 disputeID = arbitrator.nextDisputeID();
        _blacklist(addr1);

        assertEq(council.disputeToAddress(disputeID), address(0));
        _request(addr1, false); // a remove request can now be opened
    }

    function test_RuleOnlyByArbitrator() public {
        uint256 disputeID = _request(addr1, true);

        vm.prank(address(0x999));
        vm.expectRevert("Only arbitrator");
        council.rule(disputeID, ACCEPT);
    }

    function test_RuleRevertsOnUnknownOrAlreadyRuledDispute() public {
        vm.prank(address(arbitrator));
        vm.expectRevert("No pending dispute");
        council.rule(42, ACCEPT);

        uint256 disputeID = _request(addr1, true);
        arbitrator.giveRuling(disputeID, ACCEPT);

        vm.expectRevert("No pending dispute");
        arbitrator.giveRuling(disputeID, ACCEPT);
    }

    function test_RuleRevertsOutOfBounds() public {
        uint256 disputeID = _request(addr1, true);

        vm.expectRevert("Ruling out of bounds");
        arbitrator.giveRuling(disputeID, 3);
    }

    function testFuzz_OnlyAcceptRulingUnlocksAdd(uint256 ruling) public {
        ruling = bound(ruling, 0, 2);
        uint256 disputeID = _request(addr1, true);
        arbitrator.giveRuling(disputeID, ruling);
        vm.prank(owner);
        if (ruling != ACCEPT) vm.expectRevert("No positive ruling");
        council.add(addr1, 0);

        assertEq(council.isBlacklisted(addr1), ruling == ACCEPT);
    }

    function testFuzz_RuleRevertsAboveChoices(uint256 ruling) public {
        ruling = bound(ruling, 3, type(uint256).max);
        uint256 disputeID = _request(addr1, true);

        vm.expectRevert("Ruling out of bounds");
        arbitrator.giveRuling(disputeID, ruling);
    }

    // ------------------------------------------------------------ Governance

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
        vm.startPrank(address(0x999));
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, address(0x999)));
        council.setArbitratorExtraData(hex"1234");
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, address(0x999)));
        council.setTemplateIds(1, 2);
        vm.stopPrank();
    }
}
