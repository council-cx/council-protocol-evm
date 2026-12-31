// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {CouncilDeployment} from "./CouncilDeployment.sol";
import {KlerosDeployment} from "./KlerosDeployment.sol";
import {Script, console} from "forge-std/Script.sol";
import {Council} from "src/Council.sol";

/// @notice Deploys a fresh Kleros V2 instance and a Council wired to it.
contract DeployCouncilKleros is Script {
    uint256 private constant ONE_BASIS_POINT = 10_000;
    uint256 private constant GENERAL_COURT_MIN_STAKE = 1000 ether;
    uint256 private constant FEE_FOR_JUROR = 0.03 ether;
    uint256 private constant JURORS_FOR_COURT_JUMP = 3;
    uint256 private constant EVIDENCE_PERIOD = 60;
    uint256 private constant COMMIT_PERIOD = 120;
    uint256 private constant VOTE_PERIOD = 180;
    uint256 private constant APPEAL_PERIOD = 240;
    uint256 private constant MIN_STAKING_TIME = 18;
    uint256 private constant MAX_DRAWING_TIME = 24;
    uint256 private constant RNG_LOOKAHEAD = 30;
    uint256 private constant DEFAULT_MIN_JURORS = 1;

    function run()
        external
        returns (KlerosDeployment.Deployment memory kleros, Council council)
    {
        address owner = vm.envOr("OWNER", msg.sender);
        uint256 minJurors = vm.envOr("KLEROS_MIN_JURORS", DEFAULT_MIN_JURORS);

        vm.startBroadcast();
        kleros = _deployKleros(owner);
        council = _deployCouncil(kleros, minJurors);
        vm.stopBroadcast();

        console.log("KlerosCore:", address(kleros.core));
        console.log("SortitionModule:", address(kleros.sortitionModule));
        console.log("DisputeKitClassic:", address(kleros.disputeKit));
        console.log("EvidenceModule:", address(kleros.evidenceModule));
        console.log("DisputeTemplateRegistry:", address(kleros.templateRegistry));
        console.log("Council:", address(council));
    }

    function _deployKleros(address owner)
        private
        returns (KlerosDeployment.Deployment memory kleros)
    {
        KlerosDeployment.Parameters memory parameters = _KlerosParameters(owner);
        KlerosDeployment deployer = new KlerosDeployment();
        kleros = deployer.deploy(parameters);
    }

    function _deployCouncil(KlerosDeployment.Deployment memory kleros, uint256 minJurors)
        private
        returns (Council council)
    {
        CouncilDeployment deployer = new CouncilDeployment();
        council = deployer.deploy(kleros, minJurors);
    }

    function _KlerosParameters(address owner)
        private
        pure
        returns (KlerosDeployment.Parameters memory parameters)
    {
        parameters = KlerosDeployment.Parameters({
            owner: owner,
            guardian: owner,
            minStake: GENERAL_COURT_MIN_STAKE,
            alpha: ONE_BASIS_POINT,
            feeForJuror: FEE_FOR_JUROR,
            jurorsForCourtJump: JURORS_FOR_COURT_JUMP,
            timesPerPeriod: [EVIDENCE_PERIOD, COMMIT_PERIOD, VOTE_PERIOD, APPEAL_PERIOD],
            minStakingTime: MIN_STAKING_TIME,
            maxDrawingTime: MAX_DRAWING_TIME,
            rngLookahead: RNG_LOOKAHEAD,
            hiddenVotes: false
        });
    }
}
