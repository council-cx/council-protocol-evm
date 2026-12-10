// SPDX-License-Identifier: MIT
pragma solidity ^0.8.21;
import {Test} from "forge-std/Test.sol";
contract Groth is Test {
    function test_precompiles() public {
        bytes memory pairing = new bytes(192 * 4); // 4 pairs of infinity points: valid input, returns 1
        uint256 g = gasleft();
        (bool ok, bytes memory out) = address(8).staticcall(pairing);
        emit log_named_uint("ecPairing 4 pairs gas", g - gasleft());
        assertTrue(ok); assertEq(abi.decode(out, (uint256)), 1);
        bytes memory mul = abi.encode(uint256(1), uint256(2), uint256(12345));
        g = gasleft(); (ok, ) = address(7).staticcall(mul); emit log_named_uint("ecMul gas", g - gasleft()); assertTrue(ok);
        bytes memory add = abi.encode(uint256(1), uint256(2), uint256(1), uint256(2));
        g = gasleft(); (ok, ) = address(6).staticcall(add); emit log_named_uint("ecAdd gas", g - gasleft()); assertTrue(ok);
        bytes memory data = new bytes(20 * 1000);
        for (uint256 i; i < data.length; i++) data[i] = 0xAB;
        g = gasleft(); emit LogData(data); uint256 d = g - gasleft();
        emit log_named_uint("LOG0 with 20000B data (1000 addrs) gas", d);
    }
    event LogData(bytes d);
}
