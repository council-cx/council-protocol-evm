// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {CouncilDeployment} from "../../script/CouncilDeployment.sol";
import {ERC20Deployment} from "../../script/ERC20Deployment.sol";
import {KlerosDeployment} from "../../script/KlerosDeployment.sol";
import {IArbitratorV2} from "@kleros/arbitration/interfaces/IArbitratorV2.sol";
import {ISortitionModule} from "@kleros/arbitration/interfaces/ISortitionModule.sol";
import {DISPUTE_KIT_CLASSIC, GENERAL_COURT} from "@kleros/libraries/Constants.sol";
import {Test} from "forge-std/Test.sol";
import {Council} from "src/Council.sol";
import {IDisputes} from "src/disputes/IDisputes.sol";
import {IEvidenceModule} from "src/disputes/IEvidenceModule.sol";

/// @title CouncilKlerosE2ETest
/// @notice Exercises the live Council - Kleros E2E pipeline
contract CouncilKlerosE2ETest is Test {
    uint256 private constant MIN_JURORS = 1;
    uint256 private constant MIN_STAKE = 1000 ether;
    uint256 private constant ALPHA = 10_000;
    uint256 private constant FEE_FOR_JUROR = 0.03 ether;
    uint256 private constant JURORS_FOR_COURT_JUMP = 3;
    uint256 private constant EVIDENCE_PERIOD = 60;
    uint256 private constant COMMIT_PERIOD = 120;
    uint256 private constant VOTE_PERIOD = 180;
    uint256 private constant APPEAL_PERIOD = 240;
    uint256 private constant MIN_STAKING_TIME = 18;
    uint256 private constant MAX_DRAWING_TIME = 24;
    uint256 private constant RNG_LOOKAHEAD = 30;
    uint256 private constant RNG_BLOCK_ADVANCE = 5;
    uint256 private constant MAIN_ROUND_ID = 0;
    uint256 private constant NO_SALT = 0;
    uint256 private constant TREE_SENTINEL_INDEX = 0;
    uint256 private constant FIRST_LEAF_INDEX = 1;
    uint256 private constant REQUESTER_FUNDS = 100 ether;
    bytes32 private constant NO_REMAINING_HASH = bytes32(0);
    string private constant EVIDENCE_URI =
        "/ipfs/QmWQV5ZFFhEJiW8Lm7ay2zLxC2XS4wx1b2W7FfdrLMyQQc";

    address private constant REQUESTER = address(0x2);
    address private constant JUROR = address(0x3);
    address private constant EXECUTOR = address(0x999);
    address private constant FIRST_ADDRESS = address(0x100);
    address private constant SECOND_ADDRESS = address(0x200);

    Council private council;
    KlerosDeployment.Deployment private kleros;

    function setUp() public {
        ERC20Deployment tokenDeployer = new ERC20Deployment();
        ERC20Deployment.Deployment memory tokens = tokenDeployer.deploy(address(this));

        KlerosDeployment.Parameters memory parameters = KlerosDeployment.Parameters({
            owner: address(this),
            guardian: address(this),
            pinakion: tokens.pinakion,
            wNative: address(tokens.wNative),
            minStake: MIN_STAKE,
            alpha: ALPHA,
            feeForJuror: FEE_FOR_JUROR,
            jurorsForCourtJump: JURORS_FOR_COURT_JUMP,
            timesPerPeriod: [EVIDENCE_PERIOD, COMMIT_PERIOD, VOTE_PERIOD, APPEAL_PERIOD],
            minStakingTime: MIN_STAKING_TIME,
            maxDrawingTime: MAX_DRAWING_TIME,
            rngLookahead: RNG_LOOKAHEAD,
            hiddenVotes: false
        });
        KlerosDeployment deployer = new KlerosDeployment();
        kleros = deployer.deploy(parameters);

        CouncilDeployment.Parameters memory councilParameters = CouncilDeployment.Parameters({
            arbitrator: IArbitratorV2(address(kleros.core)),
            evidenceModule: IEvidenceModule(address(kleros.evidenceModule)),
            templateRegistry: kleros.templateRegistry,
            courtId: uint256(GENERAL_COURT),
            disputeKitId: uint256(DISPUTE_KIT_CLASSIC),
            minJurors: MIN_JURORS
        });
        CouncilDeployment councilDeployer = new CouncilDeployment();
        council = councilDeployer.deploy(councilParameters);

        vm.deal(REQUESTER, REQUESTER_FUNDS);
        _stakeJuror();
    }

    function test_E2E_AddThenRemoveThroughRealKleros() public {
        IDisputes.Action[] memory addActions = _addActions();
        uint256 addRequestId = _createRequest(addActions);
        uint256 addDisputeID = _disputeIdForRequest(addRequestId);
        _resolveDispute(addDisputeID, uint256(IDisputes.DisputeRuling.Accept));

        (IDisputes.RequestStatus addStatusBeforeExecution,,,,,,,) =
            council.requests(addRequestId);
        assertEq(
            uint256(addStatusBeforeExecution),
            uint256(IDisputes.RequestStatus.Approved),
            "request should be approved by ruling"
        );
        assertFalse(council.isBlacklisted(FIRST_ADDRESS));

        vm.prank(EXECUTOR);
        council.executeRequest(addRequestId, addActions, NO_REMAINING_HASH);

        assertTrue(council.isBlacklisted(FIRST_ADDRESS), "first address should be visible");
        assertTrue(council.isBlacklisted(SECOND_ADDRESS), "second address should be visible");
        assertEq(council.getBlacklistSize(), 2);
        (IDisputes.RequestStatus addStatusAfterExecution,,,,,,,) =
            council.requests(addRequestId);
        assertEq(
            uint256(addStatusAfterExecution),
            uint256(IDisputes.RequestStatus.Executed),
            "add request should be executed"
        );

        IDisputes.Action[] memory removeActions = _removeActions();
        uint256 removeRequestId = _createRequest(removeActions);
        uint256 removeDisputeID = _disputeIdForRequest(removeRequestId);
        _resolveDispute(removeDisputeID, uint256(IDisputes.DisputeRuling.Accept));

        (IDisputes.RequestStatus removeStatusBeforeExecution,,,,,,,) =
            council.requests(removeRequestId);
        assertEq(
            uint256(removeStatusBeforeExecution),
            uint256(IDisputes.RequestStatus.Approved),
            "remove request should be approved by ruling"
        );

        vm.prank(EXECUTOR);
        council.executeRequest(removeRequestId, removeActions, NO_REMAINING_HASH);

        assertFalse(council.isBlacklisted(FIRST_ADDRESS), "first address should be removed");
        assertFalse(council.isBlacklisted(SECOND_ADDRESS), "second address should be removed");
        assertEq(council.getBlacklistSize(), 0);
        (IDisputes.RequestStatus removeStatusAfterExecution,,,,,,,) =
            council.requests(removeRequestId);
        assertEq(
            uint256(removeStatusAfterExecution),
            uint256(IDisputes.RequestStatus.Executed),
            "remove request should be executed"
        );
    }

    function test_E2E_RejectedRequestLeavesBlacklistUnchanged() public {
        IDisputes.Action[] memory addActions = _addActions();
        uint256 requestId = _createRequest(addActions);
        uint256 disputeID = _disputeIdForRequest(requestId);
        _resolveDispute(disputeID, uint256(IDisputes.DisputeRuling.Reject));

        (IDisputes.RequestStatus status,,,,,,,) = council.requests(requestId);

        assertEq(
            uint256(status),
            uint256(IDisputes.RequestStatus.Rejected),
            "request should be rejected"
        );
        assertFalse(council.isBlacklisted(FIRST_ADDRESS));
        assertFalse(council.isBlacklisted(SECOND_ADDRESS));
        assertEq(council.getBlacklistSize(), 0);
    }

    function _stakeJuror() private {
        kleros.pinakion.transfer(JUROR, MIN_STAKE);

        vm.startPrank(JUROR);
        kleros.pinakion.approve(address(kleros.core), MIN_STAKE);
        kleros.core.setStake(GENERAL_COURT, MIN_STAKE);
        vm.stopPrank();
    }

    function _createRequest(IDisputes.Action[] memory actions)
        private
        returns (uint256 requestId)
    {
        uint256 arbitrationFee = kleros.core.arbitrationCost(council.arbitratorExtraData());

        vm.prank(REQUESTER);
        council.createRequest{value: arbitrationFee}(actions, EVIDENCE_URI);
        requestId = council.requestCount();
    }

    function _disputeIdForRequest(uint256 requestId) private view returns (uint256 disputeID) {
        (,,,,, disputeID,,) = council.requests(requestId);
    }

    function _resolveDispute(uint256 disputeID, uint256 ruling) private {
        _enterDrawingPhase();

        uint256 voteCount = kleros.core.getNumberOfVotes(disputeID, MAIN_ROUND_ID);
        uint256 drawnJurors = kleros.core.draw(disputeID, voteCount);
        assertEq(drawnJurors, voteCount, "all votes should be drawn");

        vm.warp(vm.getBlockTimestamp() + EVIDENCE_PERIOD);
        kleros.core.passPeriod(disputeID);
        _castVotes(disputeID, voteCount, ruling);
        kleros.core.passPeriod(disputeID);

        vm.warp(vm.getBlockTimestamp() + APPEAL_PERIOD);
        kleros.core.passPeriod(disputeID);
        kleros.core.executeRuling(disputeID);
    }

    function _enterDrawingPhase() private {
        ISortitionModule.Phase phase = kleros.sortitionModule.phase();

        if (phase == ISortitionModule.Phase.drawing) {
            _warpToAtLeast(kleros.sortitionModule.lastPhaseChange() + MAX_DRAWING_TIME);
            kleros.sortitionModule.passPhase();
            phase = kleros.sortitionModule.phase();
        }

        if (phase == ISortitionModule.Phase.staking) {
            _warpToAtLeast(kleros.sortitionModule.lastPhaseChange() + MIN_STAKING_TIME);
            kleros.sortitionModule.passPhase();
            phase = kleros.sortitionModule.phase();
        }

        if (phase == ISortitionModule.Phase.generating) {
            _warpToAtLeast(kleros.sortitionModule.lastPhaseChange() + RNG_LOOKAHEAD);
            vm.roll(vm.getBlockNumber() + RNG_BLOCK_ADVANCE);
            kleros.sortitionModule.passPhase();
        }
    }

    function _warpToAtLeast(uint256 targetTimestamp) private {
        if (vm.getBlockTimestamp() < targetTimestamp) {
            vm.warp(targetTimestamp);
        }
    }

    function _castVotes(uint256 disputeID, uint256 voteCount, uint256 ruling) private {
        for (uint256 voteID = 0; voteID < voteCount; voteID++) {
            (address jurorAccount,,,) =
                kleros.disputeKit.getVoteInfo(disputeID, MAIN_ROUND_ID, voteID);

            uint256[] memory voteIDs = new uint256[](1);
            voteIDs[0] = voteID;

            vm.prank(jurorAccount);
            kleros.disputeKit.castVote(disputeID, voteIDs, ruling, NO_SALT, "");
        }
    }

    function _addActions() private pure returns (IDisputes.Action[] memory actions) {
        actions = new IDisputes.Action[](2);
        actions[0] = IDisputes.Action({
            addr: FIRST_ADDRESS,
            requiredIndex: TREE_SENTINEL_INDEX,
            actionType: IDisputes.ActionType.Add
        });
        actions[1] = IDisputes.Action({
            addr: SECOND_ADDRESS,
            requiredIndex: FIRST_LEAF_INDEX,
            actionType: IDisputes.ActionType.Add
        });
    }

    function _removeActions() private pure returns (IDisputes.Action[] memory actions) {
        actions = new IDisputes.Action[](2);
        actions[0] = IDisputes.Action({
            addr: FIRST_ADDRESS,
            requiredIndex: TREE_SENTINEL_INDEX,
            actionType: IDisputes.ActionType.Remove
        });
        actions[1] = IDisputes.Action({
            addr: SECOND_ADDRESS,
            requiredIndex: TREE_SENTINEL_INDEX,
            actionType: IDisputes.ActionType.Remove
        });
    }
}
