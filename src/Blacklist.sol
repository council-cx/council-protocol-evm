// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

/// @title Blacklist
/// @notice Public registry of blacklisted addresses. Anyone can query if an address is blacklisted.
contract Blacklist {
    mapping(address => bool) public isBlacklisted;

    address public admin;

    event AddressBlacklisted(address indexed addr);
    event AddressUnblacklisted(address indexed addr);

    modifier onlyAdmin() {
        require(msg.sender == admin, "Only admin");
        _;
    }

    constructor(address _admin) {
        admin = _admin;
    }

    /// @notice Add an address to the public blacklist
    /// @param _addr The address to blacklist
    function add(address _addr) external onlyAdmin {
        require(_addr != address(0), "Cannot blacklist zero address");
        require(!isBlacklisted[_addr], "Already blacklisted");
        isBlacklisted[_addr] = true;
        emit AddressBlacklisted(_addr);
    }

    /// @notice Remove an address from the public blacklist
    /// @param _addr The address to remove
    function remove(address _addr) external onlyAdmin {
        require(isBlacklisted[_addr], "Not blacklisted");
        isBlacklisted[_addr] = false;
        emit AddressUnblacklisted(_addr);
    }
}
