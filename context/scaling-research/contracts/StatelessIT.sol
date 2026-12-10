// SPDX-License-Identifier: MIT
pragma solidity ^0.8.21;
import {PoseidonT3} from "poseidon-solidity/PoseidonT3.sol";
import {PoseidonT4} from "poseidon-solidity/PoseidonT4.sol";

/// Scratch prototype: stores ONLY root + leaf count. Fixed depth, empty leaf = 0.
contract StatelessIT {
    uint256 public root;
    uint256 public count;
    uint256 public immutable DEPTH;
    uint256 constant TAG = 1;
    event LeafInserted(uint256 indexed idx, uint256 value, uint256 nextValue, uint256 lowIdx, uint256 newRoot);

    constructor(uint256 depth_, uint256 initRoot) { DEPTH = depth_; root = initRoot; count = 1; }

    function _fold(uint256 node, uint256 idx, uint256[] calldata sibs) internal view returns (uint256) {
        uint256 d = DEPTH;
        for (uint256 i = 0; i < d; i++) {
            uint256 s = sibs[i];
            node = ((idx >> i) & 1 == 1) ? PoseidonT3.hash([s, node]) : PoseidonT3.hash([node, s]);
        }
        return node;
    }

    function _updateLow(uint256 value, uint256 lowIdx, uint256 lowVal, uint256 lowNext, uint256[] calldata lowSibs)
        internal view returns (uint256 r1)
    {
        require(lowVal < value && (lowNext == 0 || value < lowNext), "bad low");
        require(_fold(PoseidonT4.hash([lowVal, lowNext, TAG]), lowIdx, lowSibs) == root, "old low");
        r1 = _fold(PoseidonT4.hash([lowVal, value, TAG]), lowIdx, lowSibs);
    }

    function _append(uint256 r1, uint256 value, uint256 lowNext, uint256[] calldata newSibs) internal view returns (uint256) {
        uint256 n = count;
        require(_fold(0, n, newSibs) == r1, "slot not empty");
        return _fold(PoseidonT4.hash([value, lowNext, TAG]), n, newSibs);
    }

    function insert(
        uint256 value, uint256 lowIdx, uint256 lowVal, uint256 lowNext,
        uint256[] calldata lowSibs, uint256[] calldata newSibs
    ) external {
        uint256 r1 = _updateLow(value, lowIdx, lowVal, lowNext, lowSibs);
        uint256 r2 = _append(r1, value, lowNext, newSibs);
        uint256 n = count;
        root = r2;
        count = n + 1;
        emit LeafInserted(n, value, lowNext, lowIdx, r2);
    }
}
