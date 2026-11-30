// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {PublicBlacklist} from "./blacklist/PublicBlacklist.sol";
import {PrivateBlacklist} from "./blacklist/PrivateBlacklist.sol";

/// @title Blacklist
/// @notice Every change updates the public mapping and the private tree.
contract Blacklist is Ownable, PublicBlacklist, PrivateBlacklist {
    constructor(address initialOwner) Ownable(initialOwner) {}

    function add(address addr, uint256 lowLeafIndex) external override onlyOwner {
        PublicBlacklist._add(addr);
        PrivateBlacklist._add(addr, lowLeafIndex); // lowLeafIndex is private-tree only
    }

    function remove(address addr, uint256 predecessorIndex) external override onlyOwner {
        PublicBlacklist._remove(addr);
        PrivateBlacklist._remove(addr, predecessorIndex); // predecessorIndex is private-tree only
    }
}
