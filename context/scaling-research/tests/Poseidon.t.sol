// SPDX-License-Identifier: MIT
pragma solidity ^0.8.21;
import {Test} from "forge-std/Test.sol";
import {PoseidonT3} from "poseidon-solidity/PoseidonT3.sol";
import {PoseidonT4} from "poseidon-solidity/PoseidonT4.sol";
contract PoseidonGas is Test {
    function test_poseidon_gas() public {
        uint256 x = 1; 
        PoseidonT3.hash([x, uint256(2)]); // warm lib
        uint256 g = gasleft();
        for (uint256 i = 0; i < 100; i++) x = PoseidonT3.hash([x, i]);
        uint256 d = g - gasleft();
        emit log_named_uint("T3 gas/hash (warm, incl loop+delegatecall)", d / 100);
        g = gasleft();
        for (uint256 i = 0; i < 100; i++) x = PoseidonT4.hash([x, i, 1]);
        d = g - gasleft();
        emit log_named_uint("T4 gas/hash (warm)", d / 100);
    }
}
