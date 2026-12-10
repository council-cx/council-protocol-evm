// SPDX-License-Identifier: MIT
pragma solidity ^0.8.21;
import {Test, Vm} from "forge-std/Test.sol";
import {TreeH} from "./Scale.t.sol";

contract Scale2 is Test {
    TreeH h;
    uint256 constant BASE = 1_000_000;
    uint256 constant STEP = 1000;
    uint256 filled;

    function _fill(uint256 n) internal {
        while (filled < n) {
            uint256 k = n - filled < 256 ? n - filled : 256;
            uint256[] memory v = new uint256[](k);
            uint256[] memory low = new uint256[](k);
            for (uint256 i = 0; i < k; i++) {
                uint256 j = filled + i;
                v[i] = BASE + (j + 1) * STEP;
                low[i] = j;
            }
            h.insertMany(v, low);
            filled += k;
        }
    }

    function test_N1k() public { _m(1000); }
    function test_N10k() public { _m(10000); }
    function test_N100k() public { _m(100000); }
    function test_N1M() public { _m(1000000); }

    function _m(uint256 n) internal {
        h = new TreeH();
        filled = 0;
        _fill(n);
        emit log_named_uint("=== N", n);
        emit log_named_uint("depth", h.depth());
        // single insert, random-ish middle low leaf: gap after leaf idx n/3 (value BASE+(n/3)*STEP)
        uint256 idx = n / 3;
        uint256 g = gasleft();
        h.insert(BASE + idx * STEP + 500, idx);
        emit log_named_uint("single insert, low leaf mid-tree", g - gasleft());
        idx = n / 5 * 4;
        g = gasleft();
        h.insert(BASE + idx * STEP + 500, idx);
        emit log_named_uint("single insert, low leaf mid-tree #2", g - gasleft());
        // batch of 256 scattered
        uint256 k = 256;
        uint256[] memory v = new uint256[](k);
        uint256[] memory low = new uint256[](k);
        for (uint256 i = 0; i < k; i++) {
            uint256 j = (i * (n - 2)) / k + 1; // leaf idx, value BASE+j*STEP
            // value in gap, offset 250 (distinct from the 500 ones above)
            v[i] = BASE + j * STEP + 250;
            low[i] = j;
        }
        g = gasleft();
        h.insertMany(v, low);
        uint256 d = g - gasleft();
        emit log_named_uint("insertMany(256 scattered) total", d);
        emit log_named_uint("  per insert", d / 256);
        // batch of 256 scattered, 32 inserts
        k = 32;
        v = new uint256[](k);
        low = new uint256[](k);
        for (uint256 i = 0; i < k; i++) {
            uint256 j = (i * (n - 2)) / k + 2;
            v[i] = BASE + j * STEP + 750;
            low[i] = j;
        }
        g = gasleft();
        h.insertMany(v, low);
        d = g - gasleft();
        emit log_named_uint("insertMany(32 scattered) total", d);
        emit log_named_uint("  per insert", d / 32);
        // batch of 256 contiguous at tail (ascending)
        k = 256;
        v = new uint256[](k);
        low = new uint256[](k);
        uint256 lc = h.leafCount();
        for (uint256 i = 0; i < k; i++) {
            v[i] = BASE + (n + 10 + i) * STEP;
            low[i] = i == 0 ? n : lc + i - 1; // after previous inserts lc leaves exist; first low = leaf with value BASE+n*STEP (idx n)
        }
        // first new value BASE+(n+10)*STEP > all; low leaf must be tail leaf = idx n (value BASE+n*STEP, next 0)
        g = gasleft();
        h.insertMany(v, low);
        d = g - gasleft();
        emit log_named_uint("insertMany(256 tail-contiguous) total", d);
        emit log_named_uint("  per insert", d / 256);
    }
}
