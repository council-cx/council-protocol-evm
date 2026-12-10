// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Test} from "forge-std/Test.sol";
import {Council} from "src/Council.sol";
import {IDisputes} from "src/disputes/IDisputes.sol";
import {MockArbitrator, MockEvidenceModule} from "./mocks/MockKleros.sol";

/// @notice Shared deployment and helpers for the Council test suites.
/// @dev The private tree is not readable, so the fixture mirrors its physical leaf layout (sentinel at 0, one slot
/// per insert, tombstones on removal) to compute the index hints `add` / `remove` need.
abstract contract CouncilFixture is Test {
    uint256 internal constant REFUSE = 0;
    uint256 internal constant ACCEPT = 1;
    uint256 internal constant REJECT = 2;
    uint256 internal constant ADD_TEMPLATE = 7;
    uint256 internal constant REMOVE_TEMPLATE = 8;
    string internal constant EVIDENCE = "/ipfs/QmWQV5ZFFhEJiW8Lm7ay2zLxC2XS4wx1b2W7FfdrLMyQQc";

    uint256 internal cost;
    Council public council;
    MockArbitrator public arbitrator;
    MockEvidenceModule public evidenceModule;
    address public owner = address(0x1);
    address public requester = address(0x2);
    address public stranger = address(0x999);
    // Use addresses with predictable uint160 values for testing
    address public addr1 = address(0x0000000000000000000000000000000000000100);
    address public addr2 = address(0x0000000000000000000000000000000000000200);
    address public addr3 = address(0x0000000000000000000000000000000000000300);

    uint256[] private leafValues; // mirror of the tree's physical leaves; 0 = sentinel or tombstone
    address internal executor; // caller used by the execution helpers; address(0) means this test contract

    function setUp() public virtual {
        arbitrator = new MockArbitrator();
        evidenceModule = new MockEvidenceModule();
        council = new Council(
            owner,
            arbitrator,
            evidenceModule,
            abi.encode(uint256(1), uint256(3), uint256(1)),
            ADD_TEMPLATE,
            REMOVE_TEMPLATE
        );
        cost = arbitrator.COST();
        vm.deal(requester, 10 ether);
    }

    // ------------------------------------------------------------- Lists

    function _one(address addr) internal pure returns (address[] memory list) {
        list = new address[](1);
        list[0] = addr;
    }

    function _two(address a, address b) internal pure returns (address[] memory list) {
        list = new address[](2);
        list[0] = a;
        list[1] = b;
    }

    /// @dev `n` strictly ascending addresses: start, start + step, ...
    function _range(uint160 start, uint160 step, uint256 n) internal pure returns (address[] memory list) {
        list = new address[](n);
        for (uint256 i = 0; i < n; i++) {
            list[i] = address(start + uint160(i) * step);
        }
    }

    /// @dev Pseudo-random strictly ascending list of 1..9 non-zero addresses derived from `seed`.
    function _sortedList(uint256 seed, uint256 n) internal pure returns (address[] memory list) {
        list = new address[](bound(n, 1, 9));
        uint160 current = uint160(bound(seed, 1, 1e12));
        for (uint256 i = 0; i < list.length; i++) {
            current += uint160(1 + (uint256(keccak256(abi.encode(seed, i))) % 1000));
            list[i] = address(current);
        }
    }

    function _slice(address[] memory list, uint256 from, uint256 to) internal pure returns (address[] memory part) {
        part = new address[](to - from);
        for (uint256 i = from; i < to; i++) {
            part[i - from] = list[i];
        }
    }

    /// @dev Commitment to `list[from:]`, same construction as the contract (bytes32(0) when `from == list.length`).
    function _hashFrom(address[] memory list, uint256 from) internal pure returns (bytes32 acc) {
        for (uint256 i = list.length; i > from; i--) {
            acc = keccak256(abi.encode(list[i - 1], acc));
        }
    }

    // ---------------------------------------------------------- Requests

    function _requestAdd(address[] memory list) internal returns (uint256 requestId) {
        vm.prank(requester);
        council.addRequest{value: cost}(list, EVIDENCE);
        return council.requestCount();
    }

    function _requestRemove(address[] memory list) internal returns (uint256 requestId) {
        vm.prank(requester);
        council.removeRequest{value: cost}(list, EVIDENCE);
        return council.requestCount();
    }

    function _approve(uint256 requestId) internal {
        (,,,,,, uint256 disputeID,,) = council.requests(requestId);
        arbitrator.giveRuling(disputeID, ACCEPT);
    }

    function _rule(uint256 requestId, uint256 ruling) internal {
        (,,,,,, uint256 disputeID,,) = council.requests(requestId);
        arbitrator.giveRuling(disputeID, ruling);
    }

    function _approveAdd(address[] memory list) internal returns (uint256 requestId) {
        requestId = _requestAdd(list);
        _approve(requestId);
    }

    function _approveRemove(address[] memory list) internal returns (uint256 requestId) {
        requestId = _requestRemove(list);
        _approve(requestId);
    }

    function _status(uint256 requestId) internal view returns (IDisputes.RequestStatus status) {
        (, status,,,,,,,) = council.requests(requestId);
    }

    function _cursor(uint256 requestId) internal view returns (uint256 cursor) {
        (,,,,, uint32 c,,,) = council.requests(requestId);
        return c;
    }

    // --------------------------------------------------------- Execution

    function _executeAdd(uint256 requestId, address[] memory list) internal {
        _executeAddChunk(requestId, list, 0, list.length);
    }

    function _executeRemove(uint256 requestId, address[] memory list) internal {
        _executeRemoveChunk(requestId, list, 0, list.length);
    }

    /// @dev Executes `list[from:to]` as one chunk, mirroring the skip rule to keep the leaf mirror exact.
    function _executeAddChunk(uint256 requestId, address[] memory list, uint256 from, uint256 to) internal {
        address[] memory chunk = _slice(list, from, to);
        uint256[] memory hints = new uint256[](chunk.length);
        for (uint256 i = 0; i < chunk.length; i++) {
            if (council.isBlacklisted(chunk[i])) continue;
            hints[i] = _mirrorInsert(chunk[i]);
        }
        _asExecutor();
        council.add(requestId, chunk, hints, _hashFrom(list, to));
    }

    function _executeRemoveChunk(uint256 requestId, address[] memory list, uint256 from, uint256 to) internal {
        address[] memory chunk = _slice(list, from, to);
        uint256[] memory hints = new uint256[](chunk.length);
        for (uint256 i = 0; i < chunk.length; i++) {
            if (!council.isBlacklisted(chunk[i])) continue;
            hints[i] = _mirrorRemove(chunk[i]);
        }
        _asExecutor();
        council.remove(requestId, chunk, hints, _hashFrom(list, to));
    }

    function _asExecutor() private {
        if (executor != address(0)) vm.prank(executor);
    }

    /// @dev Full add flow for a list of addresses that are not listed yet.
    function _blacklistAll(address[] memory list) internal returns (uint256 requestId) {
        requestId = _approveAdd(list);
        _executeAdd(requestId, list);
    }

    function _blacklist(address addr) internal returns (uint256) {
        return _blacklistAll(_one(addr));
    }

    function _unblacklist(address addr) internal returns (uint256 requestId) {
        requestId = _approveRemove(_one(addr));
        _executeRemove(requestId, _one(addr));
    }

    // ------------------------------------------------------- Tree mirror

    /// @dev Predecessor (low leaf) of `value`: the active slot with the greatest value below it, else the sentinel.
    function _predecessorIndex(uint256 value) private view returns (uint256 index) {
        uint256 best;
        for (uint256 i = 1; i < leafValues.length; i++) {
            uint256 v = leafValues[i];
            if (v != 0 && v < value && v > best) {
                best = v;
                index = i;
            }
        }
    }

    function _mirrorInsert(address addr) private returns (uint256 hint) {
        if (leafValues.length == 0) {
            leafValues.push(0); // sentinel
        } else {
            hint = _predecessorIndex(uint160(addr));
        }
        leafValues.push(uint160(addr));
    }

    function _mirrorRemove(address addr) private returns (uint256 hint) {
        hint = _predecessorIndex(uint160(addr));
        for (uint256 i = 1; i < leafValues.length; i++) {
            if (leafValues[i] == uint160(addr)) leafValues[i] = 0;
        }
    }
}
