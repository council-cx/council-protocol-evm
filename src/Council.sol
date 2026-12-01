// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IArbitratorV2} from "@kleros/arbitration/interfaces/IArbitratorV2.sol";
import {PublicBlacklist} from "./blacklist/PublicBlacklist.sol";
import {PrivateBlacklist} from "./blacklist/PrivateBlacklist.sol";
import {KlerosDisputes} from "./disputes/KlerosDisputes.sol";
import {IEvidenceModule} from "./disputes/IEvidenceModule.sol";

/// @title Council
/// @notice A blacklist (public mapping + private tree) and a dispute engine adaptor to Kleros.
/// Every blacklist change needs a positive Kleros ruling on a prior request.
contract Council is Ownable, PublicBlacklist, PrivateBlacklist, KlerosDisputes {
    constructor(
        address initialOwner,
        IArbitratorV2 arbitrator_,
        IEvidenceModule evidenceModule_,
        bytes memory arbitratorExtraData_,
        uint256 addTemplateId_,
        uint256 removeTemplateId_
    )
        Ownable(initialOwner)
        KlerosDisputes(arbitrator_, evidenceModule_, arbitratorExtraData_, addTemplateId_, removeTemplateId_)
    {}

    /// @notice Blacklist an address in the public mapping and the private tree
    /// @param addr The address to blacklist
    /// @param lowLeafIndex PRIVATE: physical index of the predecessor leaf in the LeanIMT+ sorted list
    function add(address addr, uint256 lowLeafIndex) external {
        _consumeApproved(addr, RequestType.Add);
        PublicBlacklist._add(addr);
        PrivateBlacklist._add(addr, lowLeafIndex); // lowLeafIndex is private-tree only
    }

    /// @notice Remove an address from the public mapping and the private tree
    /// @param addr The address to remove
    /// @param predecessorIndex PRIVATE: physical index of the leaf whose nextValue is `addr`
    function remove(address addr, uint256 predecessorIndex) external {
        _consumeApproved(addr, RequestType.Remove);
        PublicBlacklist._remove(addr);
        PrivateBlacklist._remove(addr, predecessorIndex); // predecessorIndex is private-tree only
    }

    /// @notice Only affects disputes created after the change.
    /// @param extraData The new arbitrator extra data, encoded as `abi.encode(courtID, minJurors, disputeKitID)`
    function setArbitratorExtraData(bytes calldata extraData) external onlyOwner {
        arbitratorExtraData = extraData;
    }

    function setTemplateIds(uint256 newAddTemplateId, uint256 newRemoveTemplateId) external onlyOwner {
        addTemplateId = newAddTemplateId;
        removeTemplateId = newRemoveTemplateId;
    }

    /// @notice Open a dispute asking to blacklist `addr`. msg.value pays the arbitration fee.
    /// @param evidenceURI IPFS path to the evidence, e.g. "/ipfs/Qm..."
    function addRequest(address addr, string calldata evidenceURI) external payable {
        require(!isBlacklisted[addr], "Already blacklisted");
        _openRequest(addr, RequestType.Add, evidenceURI);
    }

    /// @notice Open a dispute asking to remove `addr` from the blacklist. msg.value pays the arbitration fee.
    /// @param evidenceURI IPFS path to the evidence, e.g. "/ipfs/Qm..."
    function removeRequest(address addr, string calldata evidenceURI) external payable {
        require(isBlacklisted[addr], "Not blacklisted");
        _openRequest(addr, RequestType.Remove, evidenceURI);
    }
}
