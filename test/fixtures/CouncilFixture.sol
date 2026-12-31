// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Test} from "../../lib/forge-std/src/Test.sol";
import {MockArbitrator} from "../mocks/MockArbitrator.sol";
import {MockEvidenceModule} from "../mocks/MockEvidenceModule.sol";
import {Council} from "src/Council.sol";
import {IDisputes} from "src/disputes/IDisputes.sol";
import {KlerosDisputes} from "src/disputes/KlerosDisputes.sol";

/// @notice Shared deployment and helpers for the Council test suites.
abstract contract CouncilFixture is Test {
    uint256 internal constant REQUEST_TEMPLATE_ID = 7;
    string internal constant EVIDENCE = "/ipfs/QmWQV5ZFFhEJiW8Lm7ay2zLxC2XS4wx1b2W7FfdrLMyQQc";

    uint256 internal cost;
    Council public council;
    MockArbitrator public arbitrator;
    MockEvidenceModule public evidenceModule;

    address public requester = address(0x2);
    address public stranger = address(0x999);
    address public addr1 = address(0x0000000000000000000000000000000000000100);
    address public addr2 = address(0x0000000000000000000000000000000000000200);
    address public addr3 = address(0x0000000000000000000000000000000000000300);

    uint256[] private leafValues; // mirror of the tree's physical leaves; 0 =
    // sentinel or tombstone
    address internal executor; // caller used by the execution helpers;
    // address(0) means this test contract

    function setUp() public virtual {
        arbitrator = new MockArbitrator();
        evidenceModule = new MockEvidenceModule();
        cost = arbitrator.COST();

        bytes memory extraData = abi.encode(uint256(1), uint256(3), uint256(1));
        KlerosDisputes.DisputeConfig memory config = KlerosDisputes.DisputeConfig({
            arbitrator: arbitrator,
            evidenceModule: evidenceModule,
            arbitratorExtraData: extraData,
            requestTemplateId: REQUEST_TEMPLATE_ID
        });
        council = new Council(config);

        vm.deal(requester, 10 ether);
    }

    // ------------------------------------------------------------- Lists

    function _createList(address addr) internal pure returns (address[] memory list) {
        list = new address[](1);
        list[0] = addr;
    }

    function _createList(address a, address b) internal pure returns (address[] memory list) {
        list = new address[](2);
        list[0] = a;
        list[1] = b;
    }

    /// @dev `n` strictly ascending addresses: start, start + step, ...
    function _range(uint160 start, uint160 step, uint256 n)
        internal
        pure
        returns (address[] memory list)
    {
        list = new address[](n);

        for (uint256 i = 0; i < n; i++) {
            list[i] = address(start + uint160(i) * step);
        }
    }

    /// @dev Pseudo-random strictly ascending list of 1..9 non-zero addresses
    /// derived from `seed`.
    function _sortedList(uint256 seed, uint256 n)
        internal
        pure
        returns (address[] memory list)
    {
        list = new address[](bound(n, 1, 9));
        uint160 current = uint160(bound(seed, 1, 1e12));

        for (uint256 i = 0; i < list.length; i++) {
            bytes32 hash = keccak256(abi.encode(seed, i));
            current += uint160(1 + (uint256(hash) % 1000));

            list[i] = address(current);
        }
    }

    function _slice(address[] memory list, uint256 from, uint256 to)
        internal
        pure
        returns (address[] memory part)
    {
        part = new address[](to - from);

        for (uint256 i = from; i < to; i++) {
            part[i - from] = list[i];
        }
    }

    function _items(
        address[] memory list,
        uint256[] memory indexes,
        IDisputes.ActionType actionType
    ) internal pure returns (IDisputes.Action[] memory items) {
        require(list.length == indexes.length, "Length mismatch");
        items = new IDisputes.Action[](list.length);

        for (uint256 i = 0; i < list.length; i++) {
            items[i] = IDisputes.Action({
                addr: list[i], requiredIndex: indexes[i], actionType: actionType
            });
        }
    }

    /// @dev Commitment to `actions[from:]`, same construction as the contract
    /// (bytes32(0) when `from == actions.length`).
    function _hashFrom(IDisputes.Action[] memory actions, uint256 from)
        internal
        pure
        returns (bytes32 acc)
    {
        for (uint256 i = actions.length; i > from; i--) {
            acc = keccak256(abi.encode(actions[i - 1].addr, actions[i - 1].actionType, acc));
        }
    }

    function _hashFromAdd(address[] memory list, uint256 from)
        internal
        pure
        returns (bytes32)
    {
        return _hashFrom(_addActions(list), from);
    }

    function _hashFromRemove(address[] memory list, uint256 from)
        internal
        pure
        returns (bytes32)
    {
        return _hashFrom(_removeActions(list), from);
    }

    // ---------------------------------------------------------- Requests

    function _addActions(address[] memory list)
        internal
        pure
        returns (IDisputes.Action[] memory actions)
    {
        return _actions(list, IDisputes.ActionType.Add);
    }

    function _removeActions(address[] memory list)
        internal
        pure
        returns (IDisputes.Action[] memory actions)
    {
        return _actions(list, IDisputes.ActionType.Remove);
    }

    function _actions(address[] memory list, IDisputes.ActionType actionType)
        private
        pure
        returns (IDisputes.Action[] memory actions)
    {
        actions = new IDisputes.Action[](list.length);
        for (uint256 i = 0; i < list.length; i++) {
            actions[i] =
                IDisputes.Action({addr: list[i], requiredIndex: 0, actionType: actionType});
        }
    }

    function _request(IDisputes.Action[] memory actions) internal returns (uint256 requestId) {
        vm.prank(requester);
        council.createRequest{value: cost}(actions, EVIDENCE);
        return council.requestCount();
    }

    function _requestAdd(address[] memory list) internal returns (uint256 requestId) {
        return _request(_addActions(list));
    }

    function _requestRemove(address[] memory list) internal returns (uint256 requestId) {
        return _request(_removeActions(list));
    }

    function _approve(uint256 requestId) internal {
        (,,,,, uint256 disputeID,,) = council.requests(requestId);
        arbitrator.giveRuling(disputeID, uint256(IDisputes.DisputeRuling.Accept));
    }

    function _rule(uint256 requestId, IDisputes.DisputeRuling ruling) internal {
        (,,,,, uint256 disputeID,,) = council.requests(requestId);
        arbitrator.giveRuling(disputeID, uint256(ruling));
    }

    function _approveAdd(address[] memory list) internal returns (uint256 requestId) {
        requestId = _requestAdd(list);
        _approve(requestId);
    }

    function _approveRemove(address[] memory list) internal returns (uint256 requestId) {
        requestId = _requestRemove(list);
        _approve(requestId);
    }

    // --------------------------------------------------------- Execution

    function _executeAdd(uint256 requestId, address[] memory list) internal {
        _executeAddChunk(requestId, list, 0, list.length);
    }

    function _executeRemove(uint256 requestId, address[] memory list) internal {
        _executeRemoveChunk(requestId, list, 0, list.length);
    }

    /// @dev Executes `list[from:to]` as one chunk, mirroring the skip rule to
    /// keep the leaf mirror exact.
    function _executeAddChunk(
        uint256 requestId,
        address[] memory list,
        uint256 from,
        uint256 to
    ) internal {
        _executeChunk(requestId, list, from, to, IDisputes.ActionType.Add);
    }

    function _executeRemoveChunk(
        uint256 requestId,
        address[] memory list,
        uint256 from,
        uint256 to
    ) internal {
        _executeChunk(requestId, list, from, to, IDisputes.ActionType.Remove);
    }

    function _executeChunk(
        uint256 requestId,
        address[] memory list,
        uint256 from,
        uint256 to,
        IDisputes.ActionType actionType
    ) private {
        address[] memory chunk = _slice(list, from, to);
        IDisputes.Action[] memory items = new IDisputes.Action[](chunk.length);
        for (uint256 i = 0; i < chunk.length; i++) {
            bool listed = council.isBlacklisted(chunk[i]);
            if (actionType == IDisputes.ActionType.Add) {
                if (listed) {
                    continue;
                }
                items[i] = IDisputes.Action({
                    addr: chunk[i],
                    requiredIndex: _mirrorInsert(chunk[i]),
                    actionType: IDisputes.ActionType.Add
                });
            } else {
                if (!listed) {
                    continue;
                }
                items[i] = IDisputes.Action({
                    addr: chunk[i],
                    requiredIndex: _mirrorRemove(chunk[i]),
                    actionType: IDisputes.ActionType.Remove
                });
            }
        }
        for (uint256 i = 0; i < chunk.length; i++) {
            if (items[i].addr == address(0)) {
                items[i] = IDisputes.Action({
                    addr: chunk[i], requiredIndex: 0, actionType: actionType
                });
            }
        }
        _asExecutor();
        council.executeRequest(requestId, items, _hashFrom(_actions(list, actionType), to));
    }

    function _asExecutor() private {
        if (executor != address(0)) {
            vm.prank(executor);
        }
    }

    /// @dev Full add flow for a list of addresses that are not listed yet.
    function _blacklistAll(address[] memory list) internal returns (uint256 requestId) {
        requestId = _approveAdd(list);
        _executeAdd(requestId, list);
    }

    function _blacklist(address addr) internal returns (uint256) {
        return _blacklistAll(_createList(addr));
    }

    function _unblacklist(address addr) internal returns (uint256 requestId) {
        requestId = _approveRemove(_createList(addr));
        _executeRemove(requestId, _createList(addr));
    }

    // ------------------------------------------------------- Tree mirror

    /// @dev Predecessor (low leaf) of `value`: the active slot with the
    /// greatest value below it, else the sentinel.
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
            if (leafValues[i] == uint160(addr)) {
                leafValues[i] = 0;
            }
        }
    }
}
