// SPDX-License-Identifier: MIT
pragma solidity ^0.8.21;
import {Test} from "forge-std/Test.sol";
import {PoseidonT3} from "poseidon-solidity/PoseidonT3.sol";
import {PoseidonT4} from "poseidon-solidity/PoseidonT4.sol";
import {StatelessIT} from "src/StatelessIT.sol";

contract Stateless is Test {
    uint256 D;
    uint256[] zeros;
    mapping(uint256 => mapping(uint256 => uint256)) node; // level => idx => hash (sparse)
    uint256[] vals; uint256[] nexts;

    function _get(uint256 l, uint256 i) internal view returns (uint256) { uint256 v = node[l][i]; return v == 0 ? zeros[l] : v; }
    function _setLeaf(uint256 i, uint256 v, uint256 nx) internal {
        uint256 h = PoseidonT4.hash([v, nx, 1]);
        node[0][i] = h;
        for (uint256 l = 1; l <= D; l++) { i >>= 1; node[l][i] = PoseidonT3.hash([_get(l-1, 2*i), _get(l-1, 2*i+1)]); }
    }
    function _path(uint256 i) internal view returns (uint256[] memory s) {
        s = new uint256[](D);
        for (uint256 l = 0; l < D; l++) { s[l] = _get(l, (i >> l) ^ 1); }
    }

    function _run(uint256 depth, uint256 inserts) internal {
        D = depth;
        zeros.push(0);
        for (uint256 l = 1; l <= D; l++) zeros.push(PoseidonT3.hash([zeros[l-1], zeros[l-1]]));
        // sentinel {0,0} at idx0
        vals.push(0); nexts.push(0);
        _setLeaf(0, 0, 0);
        StatelessIT t = new StatelessIT(D, _get(D, 0));
        uint256 total; uint256 mx;
        for (uint256 k = 0; k < inserts; k++) {
            uint256 value = uint256(keccak256(abi.encode("v", k))) % (1 << 160) + 1;
            // find low leaf (linear scan, fine for small tests)
            uint256 lowIdx; uint256 best;
            for (uint256 j = 0; j < vals.length; j++) if (vals[j] < value && vals[j] >= best) { best = vals[j]; lowIdx = j; }
            uint256 lowNext = nexts[lowIdx];
            uint256[] memory lowSibs = _path(lowIdx);
            // update tree locally: low leaf then new leaf
            nexts[lowIdx] = value; _setLeaf(lowIdx, vals[lowIdx], value);
            uint256 n = vals.length;
            uint256[] memory newSibs = _path(n);
            vals.push(value); nexts.push(lowNext); _setLeaf(n, value, lowNext);
            uint256 g = gasleft();
            t.insert(value, lowIdx, vals[lowIdx], lowNext, lowSibs, newSibs);
            uint256 used = g - gasleft();
            total += used; if (used > mx) mx = used;
            assertEq(t.root(), _get(D, 0));
        }
        emit log_named_uint("depth", D);
        emit log_named_uint("avg gas/insert (execution only, excl 21k+calldata intrinsic)", total / inserts);
        emit log_named_uint("max", mx);
    }
    function test_d27() public { _run(27, 6); }
}
