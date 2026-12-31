// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {CouncilDeployment} from "./CouncilDeployment.sol";
import {ERC20Deployment} from "./ERC20Deployment.sol";
import {KlerosDeployment} from "./KlerosDeployment.sol";
import {DisputeTemplateRegistry} from "@kleros/arbitration/DisputeTemplateRegistry.sol";
import {IArbitratorV2} from "@kleros/arbitration/interfaces/IArbitratorV2.sol";
import {DISPUTE_KIT_CLASSIC, GENERAL_COURT} from "@kleros/libraries/Constants.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Script, console} from "forge-std/Script.sol";
import {Council} from "src/Council.sol";
import {IEvidenceModule} from "src/disputes/IEvidenceModule.sol";

/// @notice Deploys a fresh Kleros V2 stack and Council, or reuses configured Kleros addresses.
contract DeployCouncilKleros is Script {
    uint256 private constant ONE_BASIS_POINT = 10_000;
    uint256 private constant DEFAULT_MIN_STAKE = 1000 ether;
    uint256 private constant DEFAULT_FEE_FOR_JUROR = 0.03 ether;
    uint256 private constant DEFAULT_JURORS_FOR_COURT_JUMP = 3;
    uint256 private constant DEFAULT_EVIDENCE_PERIOD = 60;
    uint256 private constant DEFAULT_COMMIT_PERIOD = 120;
    uint256 private constant DEFAULT_VOTE_PERIOD = 180;
    uint256 private constant DEFAULT_APPEAL_PERIOD = 240;
    uint256 private constant DEFAULT_MIN_STAKING_TIME = 18;
    uint256 private constant DEFAULT_MAX_DRAWING_TIME = 24;
    uint256 private constant DEFAULT_RNG_LOOKAHEAD = 30;
    uint256 private constant DEFAULT_MIN_JURORS = 1;

    error IncompleteKlerosConfiguration();

    function run() external returns (Council council) {
        address owner = vm.envOr("OWNER", msg.sender);
        address guardian = vm.envOr("GUARDIAN", owner);
        uint256 minJurors = vm.envOr("KLEROS_MIN_JURORS", DEFAULT_MIN_JURORS);
        uint256 courtId = vm.envOr("KLEROS_COURT_ID", uint256(GENERAL_COURT));
        uint256 disputeKitId = vm.envOr("KLEROS_DISPUTE_KIT_ID", uint256(DISPUTE_KIT_CLASSIC));

        vm.startBroadcast();

        (
            IArbitratorV2 arbitrator,
            IEvidenceModule evidenceModule,
            DisputeTemplateRegistry templateRegistry
        ) = _resolveKleros(owner, guardian);

        CouncilDeployment.Parameters memory parameters = CouncilDeployment.Parameters({
            arbitrator: arbitrator,
            evidenceModule: evidenceModule,
            templateRegistry: templateRegistry,
            courtId: courtId,
            disputeKitId: disputeKitId,
            minJurors: minJurors
        });
        CouncilDeployment deployer = new CouncilDeployment();
        council = deployer.deploy(parameters);

        vm.stopBroadcast();

        console.log("Council:", address(council));
    }

    function _resolveKleros(address owner, address guardian)
        private
        returns (
            IArbitratorV2 arbitrator,
            IEvidenceModule evidenceModule,
            DisputeTemplateRegistry templateRegistry
        )
    {
        address configuredCore = vm.envOr("KLEROS_CORE", address(0));
        address configuredEvidenceModule = vm.envOr("KLEROS_EVIDENCE_MODULE", address(0));
        address configuredTemplateRegistry = vm.envOr("KLEROS_TEMPLATE_REGISTRY", address(0));

        bool hasCore = configuredCore != address(0);
        bool hasEvidenceModule = configuredEvidenceModule != address(0);
        bool hasTemplateRegistry = configuredTemplateRegistry != address(0);

        if (hasCore && hasEvidenceModule && hasTemplateRegistry) {
            console.log("Using existing Kleros stack");

            return (
                IArbitratorV2(configuredCore),
                IEvidenceModule(configuredEvidenceModule),
                DisputeTemplateRegistry(configuredTemplateRegistry)
            );
        }

        if (hasCore || hasEvidenceModule || hasTemplateRegistry) {
            revert IncompleteKlerosConfiguration();
        }

        (IERC20 pinakion, address wNative) = _resolveTokens(owner);
        KlerosDeployment.Deployment memory kleros =
            _deployKleros(owner, guardian, pinakion, wNative);
        _logKleros(kleros);

        return (
            IArbitratorV2(address(kleros.core)),
            IEvidenceModule(address(kleros.evidenceModule)),
            kleros.templateRegistry
        );
    }

    function _resolveTokens(address owner) private returns (IERC20 pinakion, address wNative) {
        address configuredPinakion = vm.envOr("PNK_ADDRESS", address(0));
        address configuredWeth = vm.envOr("WETH_ADDRESS", address(0));

        bool deployPinakionNeeded = configuredPinakion == address(0);
        bool deployWethNeeded = configuredWeth == address(0);

        if (deployPinakionNeeded || deployWethNeeded) {
            ERC20Deployment tokenDeployer = new ERC20Deployment();

            if (deployPinakionNeeded) {
                pinakion = tokenDeployer.deployPinakion(owner);
            }
            if (deployWethNeeded) {
                wNative = address(tokenDeployer.deployWrappedNative());
            }
        }

        if (!deployPinakionNeeded) {
            pinakion = IERC20(configuredPinakion);
        }
        if (!deployWethNeeded) {
            wNative = configuredWeth;
        }

        console.log("PNK:", address(pinakion));
        console.log("WETH:", wNative);
    }

    function _deployKleros(address owner, address guardian, IERC20 pinakion, address wNative)
        private
        returns (KlerosDeployment.Deployment memory kleros)
    {
        KlerosDeployment.Parameters memory parameters =
            _deploymentParameters(owner, guardian, pinakion, wNative);
        KlerosDeployment deployer = new KlerosDeployment();
        kleros = deployer.deploy(parameters);
    }

    function _deploymentParameters(
        address owner,
        address guardian,
        IERC20 pinakion,
        address wNative
    ) private view returns (KlerosDeployment.Parameters memory parameters) {
        parameters = KlerosDeployment.Parameters({
                owner: owner,
                guardian: guardian,
                pinakion: pinakion,
                wNative: wNative,
                minStake: vm.envOr("MIN_STAKE", DEFAULT_MIN_STAKE),
                alpha: vm.envOr("ALPHA", ONE_BASIS_POINT),
                feeForJuror: vm.envOr("FEE_FOR_JUROR", DEFAULT_FEE_FOR_JUROR),
                jurorsForCourtJump: vm.envOr(
                    "JURORS_FOR_COURT_JUMP", DEFAULT_JURORS_FOR_COURT_JUMP
                ),
                timesPerPeriod: [
                    vm.envOr("EVIDENCE_PERIOD", DEFAULT_EVIDENCE_PERIOD),
                    vm.envOr("COMMIT_PERIOD", DEFAULT_COMMIT_PERIOD),
                    vm.envOr("VOTE_PERIOD", DEFAULT_VOTE_PERIOD),
                    vm.envOr("APPEAL_PERIOD", DEFAULT_APPEAL_PERIOD)
                ],
                minStakingTime: vm.envOr("MIN_STAKING_TIME", DEFAULT_MIN_STAKING_TIME),
                maxDrawingTime: vm.envOr("MAX_DRAWING_TIME", DEFAULT_MAX_DRAWING_TIME),
                rngLookahead: vm.envOr("RNG_LOOKAHEAD", DEFAULT_RNG_LOOKAHEAD),
                hiddenVotes: vm.envOr("HIDDEN_VOTES", false)
            });
    }

    function _logKleros(KlerosDeployment.Deployment memory kleros) private pure {
        console.log("KlerosCore:", address(kleros.core));
        console.log("SortitionModule:", address(kleros.sortitionModule));
        console.log("DisputeKitClassic:", address(kleros.disputeKit));
        console.log("EvidenceModule:", address(kleros.evidenceModule));
        console.log("DisputeTemplateRegistry:", address(kleros.templateRegistry));
    }
}
