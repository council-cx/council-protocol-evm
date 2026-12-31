// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {FilledTreeFixture} from "../fixtures/FilledTreeFixture.sol";

/// @title GasBenchTest
/// @notice Reproduces the measurements behind `MAX_ADDRESSES_PER_REQUEST`. Does
/// nothing unless BENCH_MAX is set: BENCH_MAX=100000 forge test
/// --match-contract GasBenchTest -vv --gas-limit 9000000000000 --memory-limit
/// 4294967296
/// Prints rows "leaves,depth,addresses,scattered A,scattered B,contiguous" (gas
/// of one full `add` transaction). Chunks are bounded by
/// MAX_ADDRESSES_PER_REQUEST (the first derivation also used chunks up to 20,
/// with the cap raised
/// temporarily). Filling 100k leaves takes ~15 minutes and several GB of
/// memory.
contract GasBenchTest is FilledTreeFixture {
    function test_BenchAddGasBySizeAndDepth() public {
        uint256 maxFill = vm.envOr("BENCH_MAX", uint256(0));
        uint256[8] memory sizes =
            [uint256(1000), 2000, 4000, 8000, 16_000, 32_000, 64_000, 100_000];
        uint256[6] memory chunkSizes =
            [uint256(1), 2, 3, 5, 8, council.MAX_ADDRESSES_PER_REQUEST()];

        for (uint256 s = 0; s < sizes.length && sizes[s] <= maxFill; s++) {
            _fillTree(sizes[s]);
            uint256 depth;
            while ((1 << depth) < filled + 1) {
                depth++;
            }
            for (uint256 i = 0; i < chunkSizes.length; i++) {
                uint256 n = chunkSizes[i];
                emit log_named_string("row", _row(depth, n));
            }
        }
    }

    function _row(uint256 depth, uint256 n) private returns (string memory) {
        (address[] memory a, uint256[] memory ha) = _newAddresses(n, true, 11);
        (address[] memory b, uint256[] memory hb) = _newAddresses(n, true, 12);
        (address[] memory c, uint256[] memory hc) = _newAddresses(n, false, 13);
        return string.concat(
            vm.toString(filled),
            ",",
            vm.toString(depth),
            ",",
            vm.toString(n),
            ",",
            vm.toString(_gasOfAdd(a, ha)),
            ",",
            vm.toString(_gasOfAdd(b, hb)),
            ",",
            vm.toString(_gasOfAdd(c, hc))
        );
    }
}
