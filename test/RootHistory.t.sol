// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Vm} from "../lib/forge-std/src/Vm.sol";
import {CouncilFixture} from "./fixtures/CouncilFixture.sol";
import {
    LeanIMTPlus,
    LeanIMTPlusProof
} from "@zk-kit/lean-imt-plus/LeanIMTPlus.sol";
import {PoseidonT4} from "poseidon-solidity/PoseidonT4.sol";
import {IBlacklist} from "src/blacklist/IBlacklist.sol";
import {IDisputes} from "src/disputes/IDisputes.sol";

/// @title RootHistoryTest
/// @notice The ring of the last 3 recorded roots, `isKnownRoot` and the
/// historical-root proof check
contract RootHistoryTest is CouncilFixture {
    uint256 private constant T0 = 1_000_000;

    function setUp() public override {
        super.setUp();
        vm.warp(T0);
    }

    // --------------------------------------------------------------- Proofs

    /// @dev Non-membership proof of 0x50 in the tree [sentinel{0,0x100},
    /// {0x100,0}] (only addr1 listed).
    function _proofOfFifty(uint256 root)
        private
        pure
        returns (LeanIMTPlusProof memory p)
    {
        p.proofType = 1;
        p.root = root;
        p.value = 0x50;
        p.leafValue = 0;
        p.leafNextValue = 0x100;
        p.leafIndex = 0;
        p.siblings = new uint256[](1);
        p.siblings[0] =
            PoseidonT4.hash([uint256(0x100), uint256(0), uint256(1)]);
    }

    /// @dev Attacker-built one-leaf tree {sentinel} that claims any value is
    /// absent.
    function _forged(uint256 value)
        private
        pure
        returns (LeanIMTPlusProof memory p, uint256 fakeRoot)
    {
        fakeRoot = PoseidonT4.hash([uint256(0), uint256(0), uint256(1)]);
        p = LeanIMTPlusProof({
            proofType: 1,
            root: fakeRoot,
            value: value,
            leafValue: 0,
            leafNextValue: 0,
            leafIndex: 0,
            siblings: new uint256[](0)
        });
    }

    function _recordedRoots(address[] memory list)
        private
        returns (uint256 root)
    {
        _blacklistAll(list);
        return council.getRoot();
    }

    function test_ForgedOneLeafTreeRootIsRejected() public {
        _blacklist(addr1); // the victim is really listed
        (LeanIMTPlusProof memory forged, uint256 fakeRoot) =
            _forged(uint256(uint160(addr1)));

        assertTrue(
            LeanIMTPlus.verifyProof(forged),
            "the forged proof is internally consistent"
        );
        assertFalse(council.isKnownRoot(fakeRoot, type(uint256).max));
        assertFalse(
            council.verifyProofAgainstHistoricalRoot(
                forged, fakeRoot, type(uint256).max
            )
        );
        assertFalse(council.verifyNonMembershipProof(forged));
    }

    function test_RealRecentRootIsAccepted() public {
        _blacklist(addr1);
        uint256 root = council.getRoot();
        LeanIMTPlusProof memory proof = _proofOfFifty(root);

        assertTrue(council.verifyNonMembershipProof(proof));
        assertTrue(council.verifyProofAgainstHistoricalRoot(proof, root, 0));
    }

    function test_SupersededRootIsAcceptedOnlyWithinTolerance() public {
        _blacklist(addr1);
        uint256 root = council.getRoot();
        LeanIMTPlusProof memory proof = _proofOfFifty(root);
        vm.warp(T0 + 10);
        _blacklist(addr2);

        assertFalse(
            council.verifyNonMembershipProof(proof),
            "no longer the current root"
        );
        assertFalse(council.verifyProofAgainstHistoricalRoot(proof, root, 0));
        assertTrue(council.verifyProofAgainstHistoricalRoot(proof, root, 1));
    }

    function test_ValidProofAgainstWrongRootIsRejected() public {
        _blacklist(addr1);
        uint256 root = council.getRoot();
        LeanIMTPlusProof memory proof = _proofOfFifty(root);

        assertFalse(
            council.verifyProofAgainstHistoricalRoot(
                proof, root + 1, type(uint256).max
            )
        );
    }

    function test_EvictedRootIsRejectedAfterThreeMoreRecordedRoots() public {
        _blacklist(addr1);
        uint256 root = council.getRoot();
        LeanIMTPlusProof memory proof = _proofOfFifty(root);

        _blacklist(addr2);
        _blacklist(addr3);
        assertTrue(
            council.verifyProofAgainstHistoricalRoot(
                proof, root, type(uint256).max
            ),
            "still in the ring"
        );

        _blacklist(address(0x400));
        assertFalse(council.isKnownRoot(root, type(uint256).max));
        assertFalse(
            council.verifyProofAgainstHistoricalRoot(
                proof, root, type(uint256).max
            )
        );
        (uint64 appliedAt, uint64 supersededAt) = council.rootTimestamp(root);
        assertEq(appliedAt, 0);
        assertEq(supersededAt, 0);
    }

    function test_HistoricalCheckRevertsOnWrongProofType() public {
        _blacklist(addr1);
        LeanIMTPlusProof memory proof = _proofOfFifty(council.getRoot());
        proof.proofType = 0;

        vm.expectRevert(IBlacklist.InvalidProofType.selector);
        council.verifyProofAgainstHistoricalRoot(proof, proof.root, 0);
        vm.expectRevert(IBlacklist.InvalidProofType.selector);
        council.verifyNonMembershipProof(proof);
    }

    // ----------------------------------------------------------------- Ring

    function test_ZeroRootIsNeverKnown() public {
        assertFalse(council.isKnownRoot(0, type(uint256).max));
        assertEq(council.getRoot(), 0);

        _blacklist(addr1);
        assertFalse(council.isKnownRoot(0, type(uint256).max));
        (uint64 appliedAt, uint64 supersededAt) = council.rootTimestamp(0);
        assertEq(appliedAt, 0);
        assertEq(supersededAt, 0);
    }

    function test_RingKeepsTheLastThreeRootsOldestFirst() public {
        uint256[] memory roots = new uint256[](5);
        for (uint256 i = 0; i < 5; i++) {
            roots[i] =
                _recordedRoots(_createList(address(uint160(0x100 * (i + 1)))));
            uint256 expectedLength = i + 1 < 3 ? i + 1 : 3;
            assertEq(council.getRootHistory().length, expectedLength);
        }

        uint256[] memory history = council.getRootHistory();
        assertEq(history[0], roots[2]);
        assertEq(history[1], roots[3]);
        assertEq(history[2], roots[4]);
        assertEq(council.getRoot(), roots[4]);
    }

    function test_RootTimestampsTrackApplicationAndSupersession() public {
        _blacklist(addr1);
        uint256 first = council.getRoot();
        vm.warp(T0 + 100);
        _blacklist(addr2);
        uint256 second = council.getRoot();

        (uint64 appliedAt, uint64 supersededAt) = council.rootTimestamp(first);
        assertEq(appliedAt, T0);
        assertEq(supersededAt, T0 + 100);
        (appliedAt, supersededAt) = council.rootTimestamp(second);
        assertEq(appliedAt, T0 + 100);
        assertEq(supersededAt, 0, "the current root is not superseded");
        (appliedAt, supersededAt) = council.rootTimestamp(123);
        assertEq(appliedAt, 0);
        assertEq(supersededAt, 0);
    }

    function test_MaxStalenessZeroAcceptsCurrentRootOnly() public {
        _blacklist(addr1);
        uint256 first = council.getRoot();
        _blacklist(addr2); // same block: the first root was superseded just now
        uint256 second = council.getRoot();

        assertTrue(council.isKnownRoot(second, 0));
        assertFalse(council.isKnownRoot(first, 0));
        assertTrue(council.isKnownRoot(first, 1));
    }

    function test_StalenessBoundaryIsInclusive() public {
        _blacklist(addr1);
        uint256 first = council.getRoot();
        vm.warp(T0 + 50);
        _blacklist(addr2); // first superseded at T0 + 50
        uint256 staleness = 30;

        vm.warp(T0 + 50 + staleness);
        assertTrue(
            council.isKnownRoot(first, staleness),
            "exactly at supersededAt + maxStaleness"
        );
        vm.warp(T0 + 50 + staleness + 1);
        assertFalse(council.isKnownRoot(first, staleness), "one second later");
    }

    function testFuzz_StalenessWindow(
        uint256 staleness,
        uint256 elapsed,
        uint64 supersededAt
    ) public {
        staleness = bound(staleness, 0, type(uint64).max);
        supersededAt = uint64(bound(supersededAt, T0, type(uint64).max / 2));
        elapsed = bound(elapsed, 0, type(uint64).max);

        _blacklist(addr1);
        uint256 first = council.getRoot();
        vm.warp(supersededAt);
        _blacklist(addr2);
        vm.warp(uint256(supersededAt) + elapsed);

        bool expected = staleness != 0 && elapsed <= staleness;
        assertEq(council.isKnownRoot(first, staleness), expected);
        assertTrue(
            council.isKnownRoot(council.getRoot(), staleness),
            "current root is always known"
        );
    }

    function testFuzz_CurrentRootNeverExpires(uint256 later, uint256 staleness)
        public
    {
        _blacklist(addr1);
        vm.warp(T0 + bound(later, 0, type(uint64).max));

        assertTrue(council.isKnownRoot(council.getRoot(), staleness));
    }

    function testFuzz_UnknownRootIsNeverAccepted(
        uint256 root,
        uint256 staleness
    ) public {
        _blacklistAll(_range(0x100, 0x100, 3));
        vm.assume(root != council.getRoot());

        assertFalse(council.isKnownRoot(root, staleness));
    }

    // --------------------------------------------------------- Per transaction

    function test_RootIsRecordedOncePerChunkForManyAddresses() public {
        address[] memory list = _range(0x100, 0x100, 5);
        uint256 requestId = _approveAdd(list);

        vm.recordLogs();
        _executeAdd(requestId, list);
        Vm.Log[] memory logs = vm.getRecordedLogs();

        assertEq(
            _count(logs, IBlacklist.RootUpdated.selector), 1, "one RootUpdated"
        );
        assertEq(
            _count(logs, IBlacklist.LeafInserted.selector),
            5,
            "one LeafInserted per address"
        );
        assertEq(council.getRootHistory().length, 1);
    }

    function test_RootUpdatedCarriesNewAndOldRoot() public {
        _blacklist(addr1);
        uint256 oldRoot = council.getRoot();
        address[] memory list = _createList(addr2);
        uint256 requestId = _approveAdd(list);

        vm.recordLogs();
        _executeAdd(requestId, list);
        Vm.Log[] memory logs = vm.getRecordedLogs();

        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].topics[0] != IBlacklist.RootUpdated.selector) {
                continue;
            }
            assertEq(uint256(logs[i].topics[1]), council.getRoot());
            assertEq(uint256(logs[i].topics[2]), oldRoot);
        }
    }

    function test_ChunksOfOneRequestRecordOneRootEach() public {
        address[] memory list = _range(0x100, 0x100, 4);
        uint256 requestId = _approveAdd(list);

        _executeAddChunk(requestId, list, 0, 3);
        assertEq(council.getRootHistory().length, 1);
        _executeAddChunk(requestId, list, 3, 4);
        assertEq(council.getRootHistory().length, 2);
    }

    function test_UnchangedRootIsNotRecordedAgain() public {
        address[] memory list = _createList(addr1, addr2);
        uint256 firstId = _approveAdd(list);
        uint256 secondId = _approveAdd(list);
        _executeAdd(firstId, list);
        uint256 root = council.getRoot();
        (uint64 appliedAt,) = council.rootTimestamp(root);

        vm.warp(T0 + 500);
        vm.recordLogs();
        _executeAdd(secondId, list); // every address is skipped
        Vm.Log[] memory logs = vm.getRecordedLogs();

        assertEq(_count(logs, IBlacklist.RootUpdated.selector), 0);
        assertEq(council.getRootHistory().length, 1);
        (uint64 appliedAfter, uint64 supersededAfter) =
            council.rootTimestamp(root);
        assertEq(appliedAfter, appliedAt);
        assertEq(supersededAfter, 0, "still the current root");
    }

    function test_RemovalRecordsANewRoot() public {
        _blacklistAll(_createList(addr1, addr2));
        uint256 beforeRemoval = council.getRoot();
        _unblacklist(addr2);

        assertNotEq(council.getRoot(), beforeRemoval);
        assertEq(council.getRootHistory().length, 2);
        assertTrue(council.isKnownRoot(beforeRemoval, 1));
    }

    // ------------------------------------------------------------------ Gas

    function test_GasOfAddDoesNotGrowWithRootHistory() public {
        for (uint256 i = 1; i <= 6; i++) {
            _blacklist(address(uint160(0x100 * i)));
        }
        uint256 gasWithFullRing = _gasOfAdd(address(0x700));
        assertLt(gasWithFullRing, 800_000, "no 100-slot shift anymore");
    }

    function _gasOfAdd(address addr) private returns (uint256 used) {
        address[] memory list = _createList(addr);
        uint256 requestId = _approveAdd(list);
        uint256[] memory hints = new uint256[](1);
        hints[0] = council.getBlacklistSize(); // previous leaf, appended in
        // ascending order
        uint256 before = gasleft();
        council.executeRequest(
            requestId, _items(list, hints, IDisputes.ActionType.Add), bytes32(0)
        );
        used = before - gasleft();
        emit log_named_uint(
            "gas of a 1-address add with a full root ring", used
        );
    }

    function _count(Vm.Log[] memory logs, bytes32 topic0)
        private
        pure
        returns (uint256 n)
    {
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].topics[0] == topic0) {
                n++;
            }
        }
    }
}
