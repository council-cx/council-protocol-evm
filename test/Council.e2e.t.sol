// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {IDisputes} from "src/disputes/IDisputes.sol";
import {CouncilFixture} from "./CouncilFixture.sol";

/// @title CouncilE2ETest
/// @notice End-to-end flows through request, Kleros ruling and blacklist execution
contract CouncilE2ETest is CouncilFixture {
    function test_E2E_AddThenRemoveLifecycle() public {
        uint256 addDispute = _requestAdd(addr1);
        assertFalse(council.isBlacklisted(addr1));

        arbitrator.giveRuling(addDispute, ACCEPT);
        assertFalse(council.isBlacklisted(addr1)); // ruling alone does not mutate the list

        vm.prank(stranger);
        council.add(addr1, SENTINEL_INDEX);
        assertTrue(council.isBlacklisted(addr1));
        assertEq(council.getBlacklistSize(), 1);
        assertEq(uint256(_requestStatus(addr1)), uint256(IDisputes.RequestStatus.None));

        uint256 removeDispute = _requestRemove(addr1);
        arbitrator.giveRuling(removeDispute, ACCEPT);

        vm.prank(stranger);
        council.remove(addr1, SENTINEL_INDEX);
        assertFalse(council.isBlacklisted(addr1));
        assertEq(uint256(_requestStatus(addr1)), uint256(IDisputes.RequestStatus.None));
    }

    function test_E2E_RejectedRequestCanBeRetriedAndAccepted() public {
        uint256 first = _requestAdd(addr1);
        arbitrator.giveRuling(first, REJECT);

        vm.expectRevert("No positive ruling");
        council.add(addr1, SENTINEL_INDEX);
        assertFalse(council.isBlacklisted(addr1));

        _blacklist(addr1);
        assertTrue(council.isBlacklisted(addr1));
    }

    function test_E2E_RejectedRemoveKeepsAddressListed() public {
        _blacklist(addr1);

        uint256 disputeID = _requestRemove(addr1);
        arbitrator.giveRuling(disputeID, REJECT);

        assertTrue(council.isBlacklisted(addr1));
        vm.expectRevert("No positive ruling");
        council.remove(addr1, SENTINEL_INDEX);
    }

    function test_E2E_ConcurrentDisputesResolveIndependently() public {
        uint256 d1 = _requestAdd(addr1);
        uint256 d2 = _requestAdd(addr2);
        uint256 d3 = _requestAdd(addr3);

        arbitrator.giveRuling(d2, ACCEPT);
        arbitrator.giveRuling(d1, REJECT);
        arbitrator.giveRuling(d3, ACCEPT);

        council.add(addr2, SENTINEL_INDEX);
        council.add(addr3, FIRST_LEAF_INDEX);

        assertFalse(council.isBlacklisted(addr1));
        assertTrue(council.isBlacklisted(addr2));
        assertTrue(council.isBlacklisted(addr3));
        assertEq(council.getBlacklistSize(), 2);
    }

    function test_E2E_RootHistoryGrowsWithEachAdd() public {
        _blacklist(addr1);
        uint256 rootAfterFirst = council.getRoot();

        _approveAdd(addr2);
        council.add(addr2, FIRST_LEAF_INDEX); // predecessor is addr1, stored after the zero sentinel leaf

        assertNotEq(council.getRoot(), rootAfterFirst);
        assertEq(council.getRootHistory().length, 2);
        assertEq(council.getBlacklistSize(), 2);
    }

    function test_E2E_FeesAccumulateInArbitrator() public {
        _blacklist(addr1);
        _approveRemove(addr1);

        assertEq(address(arbitrator).balance, cost * 2);
        assertEq(address(council).balance, 0);
    }

    function test_E2E_GovernanceChangeAppliesToNextRequest() public {
        vm.prank(owner);
        council.setArbitratorExtraData(hex"abcd");

        _requestAdd(addr1);

        assertEq(arbitrator.lastExtraData(), hex"abcd");
    }
}
