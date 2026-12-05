// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Test} from "forge-std/Test.sol";
import {Council} from "src/Council.sol";
import {IDisputes} from "src/disputes/IDisputes.sol";
import {MockArbitrator, MockEvidenceModule} from "./mocks/MockKleros.sol";

/// @notice Shared deployment and helpers for the Council test suites.
abstract contract CouncilFixture is Test {
    uint256 internal constant REFUSE = 0;
    uint256 internal constant ACCEPT = 1;
    uint256 internal constant REJECT = 2;
    uint256 internal constant ADD_TEMPLATE = 7;
    uint256 internal constant REMOVE_TEMPLATE = 8;
    // Private tree leaf indices: leaf 0 is the zero sentinel, the first blacklisted address sits at leaf 1
    uint256 internal constant SENTINEL_INDEX = 0;
    uint256 internal constant FIRST_LEAF_INDEX = 1;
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

    function _requestAdd(address addr) internal returns (uint256 disputeID) {
        disputeID = arbitrator.nextDisputeID();
        vm.prank(requester);
        council.addRequest{value: cost}(addr, EVIDENCE);
    }

    function _requestRemove(address addr) internal returns (uint256 disputeID) {
        disputeID = arbitrator.nextDisputeID();
        vm.prank(requester);
        council.removeRequest{value: cost}(addr, EVIDENCE);
    }

    function _approveAdd(address addr) internal {
        arbitrator.giveRuling(_requestAdd(addr), ACCEPT);
    }

    function _approveRemove(address addr) internal {
        arbitrator.giveRuling(_requestRemove(addr), ACCEPT);
    }

    function _requestStatus(address addr) internal view returns (IDisputes.RequestStatus status) {
        (, status,) = council.requests(addr);
    }

    /// @dev Only valid while `addr` is the first listed address (predecessor is the sentinel).
    function _blacklist(address addr) internal {
        _approveAdd(addr);
        council.add(addr, SENTINEL_INDEX);
    }

    /// @dev Only valid while `addr` directly follows the sentinel leaf.
    function _unblacklist(address addr) internal {
        _approveRemove(addr);
        council.remove(addr, SENTINEL_INDEX);
    }
}
