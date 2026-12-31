// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {IBlacklist} from "./IBlacklist.sol";

/// @title PublicBlacklist
/// @notice Transparent registry: anyone can query if an address is blacklisted.
abstract contract PublicBlacklist is IBlacklist {
    mapping(address => bool) public override isBlacklisted;

    /// @notice Adds an address to the blacklist.
    /// @param addr The address to be added.
    function _add(address addr) internal {
        if (addr == address(0)) {
            // forge-lint: disable-next-line(require-revert-in-loop)
            revert ZeroBlacklistAddress();
        }

        isBlacklisted[addr] = true;

        // forge-lint: disable-next-line(reentrancy-events)
        emit AddressBlacklisted(addr);
    }

    /// @notice Removes an address from the blacklist.
    /// @param addr The address to be removed.
    function _remove(address addr) internal {
        isBlacklisted[addr] = false;

        // forge-lint: disable-next-line(reentrancy-events)
        emit AddressUnblacklisted(addr);
    }
}
