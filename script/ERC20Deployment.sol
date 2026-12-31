// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {WETH} from "../lib/kleros-v2/contracts/lib/solmate/src/tokens/WETH.sol";
import {PinakionV2} from "@kleros/token/PinakionV2.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @title ERC20Deployment
/// @notice Deploys the ERC20 tokens required by a fresh Kleros V2 stack.
contract ERC20Deployment {
    struct Deployment {
        IERC20 pinakion;
        WETH wNative;
    }

    error PnkTransferFailed();

    /// @notice Deploys PNK and wrapped native tokens.
    /// @param owner Receives the PNK supply and ownership.
    function deploy(address owner) external returns (Deployment memory deployment) {
        deployment.pinakion = deployPinakion(owner);
        deployment.wNative = deployWrappedNative();
    }

    /// @notice Deploys a PinakionV2 token and forwards its supply and ownership.
    /// @param owner Receives the PNK supply and ownership.
    function deployPinakion(address owner) public returns (IERC20 pinakion) {
        PinakionV2 token = new PinakionV2();
        uint256 supply = token.balanceOf(address(this));

        bool transferred = token.transfer(owner, supply);
        if (!transferred) {
            revert PnkTransferFailed();
        }
        token.transferOwnership(owner);

        pinakion = IERC20(address(token));
    }

    /// @notice Deploys a wrapped native token backed by the chain's native currency.
    function deployWrappedNative() public returns (WETH wNative) {
        wNative = new WETH();
    }
}
