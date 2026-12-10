// SPDX-License-Identifier: MIT
pragma solidity ^0.8.21;
import {Test} from "forge-std/Test.sol";
import {PrivateBlacklist} from "src/blacklist/PrivateBlacklist.sol";
import {PrivateBlacklistFixed} from "src/blacklist/PrivateBlacklistFixed.sol";
import {IBlacklist} from "src/blacklist/IBlacklist.sol";
import {LeanIMTPlusProof} from "@zk-kit/lean-imt-plus/LeanIMTPlus.sol";
import {PoseidonT4} from "poseidon-solidity/PoseidonT4.sol";

contract Orig is PrivateBlacklist {
    function add(address a, uint256 low) external { _add(a, low); }
    function isBlacklisted(address) external pure returns (bool) { return false; }
}
contract Fixed is PrivateBlacklistFixed {
    function add(address a, uint256 low) external { _add(a, low); }
    function isBlacklisted(address) external pure returns (bool) { return false; }
}

interface IH is IBlacklist { function add(address a, uint256 low) external; }

abstract contract RootHistoryBase is Test {
    IH bl;
    function _deploy() internal virtual returns (IH);
    function setUp() public { bl = _deploy(); }

    // single-leaf attacker tree: sentinel {0,0}; claims ANY value is absent
    function _forged(uint256 value) internal pure returns (LeanIMTPlusProof memory p, uint256 fakeRoot) {
        fakeRoot = PoseidonT4.hash([uint256(0), uint256(0), uint256(1)]);
        p = LeanIMTPlusProof({proofType: 1, root: fakeRoot, value: value, leafValue: 0, leafNextValue: 0, leafIndex: 0, siblings: new uint256[](0)});
    }

    /// FAILS on original (bug), PASSES on patched.
    function test_historical_rejects_attacker_built_root() public {
        address victim = address(0x100);
        bl.add(victim, 0); // victim is really blacklisted
        (LeanIMTPlusProof memory p, uint256 fakeRoot) = _forged(uint256(uint160(victim)));
        assertFalse(bl.verifyProofAgainstHistoricalRoot(p, fakeRoot), "forged root accepted");
    }

    /// real proof against a real, recent root still verifies; evicted roots stop verifying
    function test_historical_accepts_real_recent_root_and_evicts_old() public {
        // Build a valid non-membership proof for value 0x50 against the root after 1st insert:
        // tree = [sentinel{0,0x100}, leaf{0x100,0}] ; proof of low leaf = sentinel (idx 0), sibling = hash(leaf1)
        bl.add(address(0x100), 0);
        uint256 r1 = bl.getRoot();
        LeanIMTPlusProof memory p;
        p.proofType = 1; p.value = 0x50; p.leafValue = 0; p.leafNextValue = 0x100; p.leafIndex = 0;
        p.siblings = new uint256[](1);
        p.siblings[0] = PoseidonT4.hash([uint256(0x100), uint256(0), uint256(1)]);
        p.root = r1;
        assertTrue(bl.verifyNonMembershipProof(p));
        assertTrue(bl.verifyProofAgainstHistoricalRoot(p, r1));
        // push 100 more roots (ascending inserts, low leaf = previous leaf idx)
        for (uint256 i = 1; i <= 100; i++) bl.add(address(uint160(0x100 + i)), i);
        assertFalse(bl.verifyProofAgainstHistoricalRoot(p, r1), "evicted root still accepted");
    }

    function test_updateRoot_gas() public {
        bl.add(address(0x100), 0);
        for (uint256 i = 1; i <= 100; i++) bl.add(address(uint160(0x100 + i)), i);
        // buffer is full now
        uint256 g = gasleft();
        bl.add(address(0x300), 101);
        emit log_named_uint("full-buffer add() total gas", g - gasleft());
    }
}
contract RootHistoryOrig is RootHistoryBase { function _deploy() internal override returns (IH) { return IH(address(new Orig())); } }
contract RootHistoryFixed is RootHistoryBase { function _deploy() internal override returns (IH) { return IH(address(new Fixed())); } }
