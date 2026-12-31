// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {DisputeTemplateRegistry} from "@kleros/arbitration/DisputeTemplateRegistry.sol";
import {KlerosCore} from "@kleros/arbitration/KlerosCore.sol";
import {RatesConverter} from "@kleros/arbitration/RatesConverter.sol";
import {SortitionModule} from "@kleros/arbitration/SortitionModule.sol";
import {DisputeKitClassic} from "@kleros/arbitration/dispute-kits/DisputeKitClassic.sol";
import {EvidenceModule} from "@kleros/arbitration/evidence/EvidenceModule.sol";
import {DEFAULT_K} from "@kleros/libraries/Constants.sol";
import {UUPSProxy} from "@kleros/proxy/UUPSProxy.sol";
import {BlockHashRNG} from "@kleros/rng/BlockHashRNG.sol";
import {PNK} from "@kleros/token/PNK.sol";
import {TestERC20} from "@kleros/token/TestERC20.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";

/// @title KlerosDeployment
/// @notice Deploys a fresh Kleros V2 stack so tests and  scripts can run the pipeline
contract KlerosDeployment {
    struct Parameters {
        address owner;
        address guardian;
        uint256 minStake;
        uint256 alpha;
        uint256 feeForJuror;
        uint256 jurorsForCourtJump;
        uint256[4] timesPerPeriod;
        uint256 minStakingTime;
        uint256 maxDrawingTime;
        uint256 rngLookahead;
        bool hiddenVotes;
    }

    struct Deployment {
        PNK pinakion;
        TestERC20 wNative;
        RatesConverter ratesConverter;
        BlockHashRNG rng;
        KlerosCore core;
        SortitionModule sortitionModule;
        DisputeKitClassic disputeKit;
        EvidenceModule evidenceModule;
        DisputeTemplateRegistry templateRegistry;
    }

    error PnkTransferFailed();

    /// @notice Deploys fresh Kleros V2 proxies and implementations.
    /// @dev PNK supply is forwarded to the configured owner so jurors can stake.
    function deploy(Parameters memory parameters)
        external
        returns (Deployment memory deployment)
    {
        deployment.pinakion = new PNK();
        deployment.wNative = new TestERC20("Wrapped Ether", "WETH");
        deployment.ratesConverter = new RatesConverter();
        deployment.ratesConverter.changeOwner(parameters.owner);

        deployment.core = _deployCore();
        deployment.sortitionModule = _deploySortitionModule();
        deployment.rng = new BlockHashRNG(
            parameters.owner, address(deployment.sortitionModule), parameters.rngLookahead
        );
        deployment.sortitionModule
            .initialize(
                parameters.owner,
                deployment.core,
                parameters.minStakingTime,
                parameters.maxDrawingTime,
                deployment.rng,
                type(uint256).max,
                type(uint256).max
            );

        deployment.disputeKit =
            _deployDisputeKit(parameters.owner, deployment.core, address(deployment.wNative));
        _initializeCore(parameters, deployment);

        deployment.evidenceModule = _deployEvidenceModule(parameters.owner);
        deployment.templateRegistry = _deployTemplateRegistry(parameters.owner);

        uint256 pnkBalance = deployment.pinakion.balanceOf(address(this));
        bool transferred = deployment.pinakion.transfer(parameters.owner, pnkBalance);
        if (!transferred) {
            revert PnkTransferFailed();
        }
    }

    function _deployCore() private returns (KlerosCore core) {
        KlerosCore implementation = new KlerosCore();
        UUPSProxy proxy = new UUPSProxy(address(implementation), "");
        core = KlerosCore(address(proxy));
    }

    function _deploySortitionModule() private returns (SortitionModule sortitionModule) {
        SortitionModule implementation = new SortitionModule();
        UUPSProxy proxy = new UUPSProxy(address(implementation), "");
        sortitionModule = SortitionModule(address(proxy));
    }

    function _deployDisputeKit(address owner, KlerosCore core, address wNative)
        private
        returns (DisputeKitClassic disputeKit)
    {
        DisputeKitClassic implementation = new DisputeKitClassic();
        bytes memory initData =
            abi.encodeCall(DisputeKitClassic.initialize, (owner, core, wNative));
        UUPSProxy proxy = new UUPSProxy(address(implementation), initData);
        disputeKit = DisputeKitClassic(address(proxy));
    }

    function _initializeCore(Parameters memory parameters, Deployment memory deployment)
        private
    {
        deployment.core
            .initialize(
                payable(parameters.owner),
                parameters.guardian,
                deployment.pinakion,
                address(0),
                deployment.disputeKit,
                parameters.hiddenVotes,
                [
                    parameters.minStake,
                    parameters.alpha,
                    parameters.feeForJuror,
                    parameters.jurorsForCourtJump
                ],
                parameters.timesPerPeriod,
                abi.encode(DEFAULT_K),
                deployment.sortitionModule,
                address(deployment.wNative),
                IERC721(address(0)),
                deployment.ratesConverter
            );
    }

    function _deployEvidenceModule(address owner)
        private
        returns (EvidenceModule evidenceModule)
    {
        EvidenceModule implementation = new EvidenceModule();
        bytes memory initData = abi.encodeCall(EvidenceModule.initialize, (owner));
        UUPSProxy proxy = new UUPSProxy(address(implementation), initData);
        evidenceModule = EvidenceModule(address(proxy));
    }

    function _deployTemplateRegistry(address owner)
        private
        returns (DisputeTemplateRegistry templateRegistry)
    {
        DisputeTemplateRegistry implementation = new DisputeTemplateRegistry();
        bytes memory initData = abi.encodeCall(DisputeTemplateRegistry.initialize, (owner));
        UUPSProxy proxy = new UUPSProxy(address(implementation), initData);
        templateRegistry = DisputeTemplateRegistry(address(proxy));
    }
}
