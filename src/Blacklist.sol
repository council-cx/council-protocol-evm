// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

contract Blacklist {
    mapping(address => bool) public isBlacklisted;

    function add(address _addr) external {
        isBlacklisted[_addr] = true;
    }

    function remove(address _addr) external {
        isBlacklisted[_addr] = false;
    }
}
