// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {VmSafe} from "../../lib/forge-std/src/Vm.sol";
import {CouncilFixture} from "./CouncilFixture.sol";
import {IDisputes} from "src/disputes/IDisputes.sol";

/// @notice Fills the private tree with a known layout so that low-leaf
/// (predecessor) hints are computable without a mirror: fill leaf k holds the
/// value (k + 1) * 1000 and sits at physical index k + 1 (sentinel at 0).
/// A new value `fillValue(k) + 1` therefore has fill leaf k as its predecessor,
/// whose index is k + 1.
abstract contract FilledTreeFixture is CouncilFixture {
    uint256 internal constant TX_GAS_CAP = 16_777_216; // EIP-7825, mainnet
    // since the Fusaka upgrade

    uint256 internal filled; // number of fill leaves in the tree

    function _fillValue(uint256 k) internal pure returns (address) {
        return address(uint160((k + 1) * 1000));
    }

    /// @dev Grows the tree to `target` fill leaves through approved requests of
    /// the maximum size, executed in order. Gas metering is paused: filling a
    /// big tree is far above the test gas limit.
    function _fillTree(uint256 target) internal {
        vm.deal(requester, type(uint128).max);
        vm.pauseGasMetering();
        uint256 cap = council.MAX_ADDRESSES_PER_REQUEST();
        while (filled < target) {
            uint256 n = target - filled;
            if (n > cap) {
                n = cap;
            }
            address[] memory list = new address[](n);
            uint256[] memory hints = new uint256[](n);
            for (uint256 j = 0; j < n; j++) {
                list[j] = _fillValue(filled + j);
                hints[j] = filled + j; // physical index of the previous leaf (0
                // = sentinel)
            }
            council.executeRequest(
                _approveAdd(list),
                _items(list, hints, IDisputes.ActionType.Add),
                bytes32(0)
            );
            filled += n;
        }
        vm.resumeGasMetering();
    }

    /// @dev `n` new addresses, one per stratum of the fill leaves, each with a
    /// random fill leaf as predecessor (scattered low leaves) or, if
    /// `!scattered`, with `n` consecutive fill leaves (contiguous, for
    /// reference).
    function _newAddresses(uint256 n, bool scattered, uint256 seed)
        internal
        view
        returns (address[] memory list, uint256[] memory hints)
    {
        list = new address[](n);
        hints = new uint256[](n);
        uint256 stratum = filled / n;
        uint256 start = bound(seed, 0, filled - n);
        for (uint256 j = 0; j < n; j++) {
            uint256 k = scattered
                ? j * stratum
                    + (uint256(keccak256(abi.encode(seed, j))) % stratum)
                : start + j;
            list[j] = address(uint160(_fillValue(k)) + 1);
            hints[j] = k + 1;
        }
    }

    /// @dev Gas of the transaction `council.executeRequest(...)`: execution
    /// measured with cold storage, plus the intrinsic gas (21,000 and calldata
    /// bytes). The state is restored afterwards, so measurements do not
    /// accumulate.
    function _gasOfAdd(address[] memory list, uint256[] memory hints)
        internal
        returns (uint256 total)
    {
        uint256 snapshot = vm.snapshotState();
        uint256 requestId = _approveAdd(list);
        bytes memory data = abi.encodeCall(
            council.executeRequest,
            (
                requestId,
                _items(list, hints, IDisputes.ActionType.Add),
                bytes32(0)
            )
        );
        address treeLibrary = _findTreeLibrary(data);
        vm.cool(address(council));
        vm.cool(treeLibrary);
        uint256 before = gasleft();
        (bool ok,) = address(council).call(data);
        uint256 used = before - gasleft();
        require(ok, "executeRequest reverted");
        total = used + _intrinsicGas(data);
        vm.revertToState(snapshot);
    }

    /// @dev Runs `data` once, only to learn which account the council
    /// delegatecalls (then reverts the state).
    function _findTreeLibrary(bytes memory data)
        private
        returns (address found)
    {
        uint256 snapshot = vm.snapshotState();
        vm.startStateDiffRecording();
        (bool ok,) = address(council).call(data);
        require(ok, "executeRequest reverted");
        VmSafe.AccountAccess[] memory accesses = vm.stopAndReturnStateDiff();
        for (uint256 i = 0; i < accesses.length; i++) {
            if (accesses[i].kind == VmSafe.AccountAccessKind.DelegateCall) {
                found = accesses[i].account;
            }
        }
        vm.revertToState(snapshot);
    }

    function _intrinsicGas(bytes memory data)
        internal
        pure
        returns (uint256 gas)
    {
        gas = 21_000;
        for (uint256 i = 0; i < data.length; i++) {
            gas += data[i] == 0 ? 4 : 16;
        }
    }
}
