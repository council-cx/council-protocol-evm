// SPDX-License-Identifier: MIT
pragma solidity ^0.8.21;
import {Test, Vm} from "forge-std/Test.sol";
import {TreeH} from "./Scale.t.sol";
contract Slots is Test {
    function test_slots() public {
        TreeH h = new TreeH();
        uint256 n = 4096;
        uint256 fresh; uint256 writes;
        for (uint256 b = 0; b < n / 256; b++) {
            uint256[] memory v = new uint256[](256); uint256[] memory low = new uint256[](256);
            for (uint256 i = 0; i < 256; i++) { uint256 j = b * 256 + i; v[i] = j + 1; low[i] = j; }
            vm.startStateDiffRecording();
            h.insertMany(v, low);
            Vm.AccountAccess[] memory acc = vm.stopAndReturnStateDiff();
            for (uint256 a = 0; a < acc.length; a++) for (uint256 s = 0; s < acc[a].storageAccesses.length; s++) {
                Vm.StorageAccess memory x = acc[a].storageAccesses[s];
                if (x.isWrite && !x.reverted && x.previousValue != x.newValue) { writes++; if (x.previousValue == 0) fresh++; }
            }
        }
        emit log_named_uint("leaves", n);
        emit log_named_uint("distinct fresh slots (final-state, summed per batch) x1000 per leaf", fresh * 1000 / n);
        emit log_named_uint("value-changing SSTOREs x1000 per leaf", writes * 1000 / n);
    }
}
