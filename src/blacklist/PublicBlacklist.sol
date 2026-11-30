// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {IBlacklist} from "./IBlacklist.sol";

/// @title PublicBlacklist
/// @notice Transparent registry: anyone can query if an address is blacklisted.
/// @dev Mutators are internal so they can only be reached through the access-controlled Blacklist.
abstract contract PublicBlacklist is IBlacklist {
    mapping(address => bool) public override isBlacklisted;

    function _add(address addr) internal {
        require(addr != address(0), "Cannot blacklist zero address");
        require(!isBlacklisted[addr], "Already blacklisted");
        isBlacklisted[addr] = true;
        emit AddressBlacklisted(addr);
    }

    function _remove(address addr) internal {
        require(isBlacklisted[addr], "Not blacklisted");
        isBlacklisted[addr] = false;
        emit AddressUnblacklisted(addr);
    }
}
