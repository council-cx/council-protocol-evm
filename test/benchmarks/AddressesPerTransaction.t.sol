// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {FilledTreeFixture} from "../fixtures/FilledTreeFixture.sol";
import {IDisputes} from "src/disputes/IDisputes.sol";

/// @title AddressesPerTransactionTest
/// @notice `MAX_ADDRESSES_PER_REQUEST` is derived from the EIP-7825
/// single-transaction gas cap (see the NatSpec of the constant). These tests
/// check that a full request fits in one `executeRequest` call and
/// document the derivation. Measurements behind the fit: GasBench.t.sol.
contract AddressesPerTransactionTest is FilledTreeFixture {
    uint256 private constant MARGIN_PERCENT = 90; // keep 10 percent of the cap
    // free

    // Least squares fits of the measured gas of `executeRequest` on trees of
    // depth 10..17 (see GasBench.t.sol): perAddress(d): slope over the chunk
    // size. fixed(d): gas of a 1-address call (includes one address:
    // conservative).
    uint256 private constant PER_ADDRESS_BASE = 284_338;
    uint256 private constant PER_ADDRESS_PER_DEPTH = 38_243;
    uint256 private constant FIXED_BASE = 261_823;
    uint256 private constant FIXED_PER_DEPTH = 57_840;

    function _perAddress(uint256 depth) private pure returns (uint256) {
        return PER_ADDRESS_BASE + PER_ADDRESS_PER_DEPTH * depth;
    }

    function _fixed(uint256 depth) private pure returns (uint256) {
        return FIXED_BASE + FIXED_PER_DEPTH * depth;
    }

    function _budget() private pure returns (uint256) {
        return TX_GAS_CAP * MARGIN_PERCENT / 100;
    }

    /// @dev Addresses that fit in one transaction at `depth`, within the
    /// margin.
    function _maxAtDepth(uint256 depth) private pure returns (uint256) {
        return (_budget() - _fixed(depth)) / _perAddress(depth);
    }

    // ------------------------------------------------------------ Derivation

    function test_MaxAddressesFollowsFromTheTransactionGasCap() public view {
        assertEq(TX_GAS_CAP, 2 ** 24);
        assertEq(_budget(), 15_099_494);
        assertEq(_perAddress(30), 1_431_628);
        assertEq(_fixed(30), 1_997_023);
        assertEq(_maxAtDepth(30), council.MAX_ADDRESSES_PER_REQUEST());
    }

    function test_OneMoreAddressWouldExceedTheBudgetAtDepthThirty()
        public
        pure
    {
        uint256 max = _maxAtDepth(30);
        assertLe(_fixed(30) + max * _perAddress(30), _budget());
        assertGt(_fixed(30) + (max + 1) * _perAddress(30), _budget());
    }

    function test_AddressesPerTransactionByTreeDepth() public pure {
        assertEq(_maxAtDepth(10), 21); // ~1k leaves
        assertEq(_maxAtDepth(14), 17); // ~16k leaves
        assertEq(_maxAtDepth(17), 14); // ~131k leaves
        assertEq(_maxAtDepth(27), 10); // estimate
        assertEq(_maxAtDepth(30), 9); // estimate, ~1B leaves
    }

    function testFuzz_DeeperTreesNeverFitMoreAddresses(uint256 depth)
        public
        pure
    {
        depth = bound(depth, 10, 59);
        assertGe(_maxAtDepth(depth), _maxAtDepth(depth + 1));
    }

    // ---------------------------------------------------------- Measured gas

    function test_FullSizeRequestExecutesInASingleAddCall() public {
        _fillTree(1000); // depth 10
        uint256 max = council.MAX_ADDRESSES_PER_REQUEST();
        (address[] memory list, uint256[] memory hints) =
            _newAddresses(max, true, 7);

        uint256 gasUsed = _gasOfAdd(list, hints);

        emit log_named_uint("tx gas of a full-size add on 1000 leaves", gasUsed);
        emit log_named_uint(
            "margin below the EIP-7825 cap", TX_GAS_CAP - gasUsed
        );
        assertLt(gasUsed, TX_GAS_CAP);

        uint256 requestId = _approveAdd(list);
        council.executeRequest(
            requestId, _items(list, hints, IDisputes.ActionType.Add), bytes32(0)
        );

        (IDisputes.RequestStatus status,,,,,,,) = council.requests(requestId);
        assertEq(uint256(status), uint256(IDisputes.RequestStatus.Executed));

        for (uint256 i = 0; i < list.length; i++) {
            assertTrue(council.isBlacklisted(list[i]));
        }
    }

    function test_ContiguousLowLeavesAreNotMoreExpensiveThanScattered() public {
        _fillTree(1000);
        uint256 max = council.MAX_ADDRESSES_PER_REQUEST();
        (address[] memory scattered, uint256[] memory scatteredHints) =
            _newAddresses(max, true, 7);
        (address[] memory contiguous, uint256[] memory contiguousHints) =
            _newAddresses(max, false, 7);

        assertLe(
            _gasOfAdd(contiguous, contiguousHints),
            _gasOfAdd(scattered, scatteredHints)
        );
    }

    function test_FullSizeRequestOnTheFitStaysUnderTheBudgetAtDepthTen()
        public
    {
        _fillTree(1000);
        uint256 max = council.MAX_ADDRESSES_PER_REQUEST();
        (address[] memory list, uint256[] memory hints) =
            _newAddresses(max, true, 21);

        // the fit predicts the measurement within 10 percent at depth 10 (the
        // first address is part of fixed)
        uint256 predicted = _fixed(10) + (max - 1) * _perAddress(10);
        uint256 measured = _gasOfAdd(list, hints);
        assertApproxEqRel(measured, predicted, 0.1e18);
    }
}
