// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IArbitratorV2} from "@kleros/arbitration/interfaces/IArbitratorV2.sol";
import {PublicBlacklist} from "./blacklist/PublicBlacklist.sol";
import {PrivateBlacklist} from "./blacklist/PrivateBlacklist.sol";
import {KlerosDisputes} from "./disputes/KlerosDisputes.sol";
import {IEvidenceModule} from "./disputes/IEvidenceModule.sol";

/// @title Council
/// @notice A blacklist that allows users to add or remove addresses.
/// @dev The addition and removal requests need to be approved through a Kleros dispute.
contract Council is Ownable, PublicBlacklist, PrivateBlacklist, KlerosDisputes {
    /// @notice Initializes the Council contract
    /// @param initialOwner Can setup the courtID, minJurors, disputeKitID and templates id
    /// @param arbitrator_ The arbitrator contract (KlerosCore) used for disputes
    /// @param evidenceModule_ The evidence module contract used for disputes
    /// @param extraData Extra data for the arbitrator, encoded as `abi.encode(courtID, minJurors, disputeKitID)`
    /// @param addTemplateId_ The template ID used for add requests
    /// @param removeTemplateId_ The template ID used for remove requests
    constructor(
        address initialOwner,
        IArbitratorV2 arbitrator_,
        IEvidenceModule evidenceModule_,
        bytes memory extraData,
        uint256 addTemplateId_,
        uint256 removeTemplateId_
    )
        Ownable(initialOwner)
        KlerosDisputes(arbitrator_, evidenceModule_, extraData, addTemplateId_, removeTemplateId_)
    {}

    /// @notice Execute the next chunk of an approved add request. Permissionless: a request can be executed over
    /// several transactions by different callers. Addresses blacklisted meanwhile by another request are skipped.
    /// Approved requests run strictly in the order of their rulings: the request must be `nextToExecute`.
    /// @param requestId The approved request
    /// @param chunk The next addresses of the request's list, in order, starting at the request's cursor
    /// @param lowLeavesIndexes PRIVATE: per address, physical index of the predecessor leaf in the LeanIMT+ sorted list
    /// (ignored for skipped addresses)
    /// @param remainingHash Hash of the addresses that follow `chunk` (bytes32(0) for the last chunk)
    function add(
        uint256 requestId,
        address[] calldata chunk,
        uint256[] calldata lowLeavesIndexes,
        bytes32 remainingHash
    ) external {
        require(chunk.length == lowLeavesIndexes.length, "Length mismatch");
        KlerosDisputes._advanceRequest(requestId, RequestType.Add, chunk, remainingHash);

        for (uint256 i = 0; i < chunk.length; i++) {
            _addOne(requestId, chunk[i], lowLeavesIndexes[i]);
        }

        PrivateBlacklist._recordRoot();
    }

    /// @notice Execute the next chunk of an approved remove request. Same rules as `add`; addresses already
    /// removed by another request are skipped.
    /// @param predecessorIndexes PRIVATE: per address, physical index of the leaf whose nextValue is that address
    function remove(
        uint256 requestId,
        address[] calldata chunk,
        uint256[] calldata predecessorIndexes,
        bytes32 remainingHash
    ) external {
        require(chunk.length == predecessorIndexes.length, "Length mismatch");
        KlerosDisputes._advanceRequest(requestId, RequestType.Remove, chunk, remainingHash);

        for (uint256 i = 0; i < chunk.length; i++) {
            _removeOne(requestId, chunk[i], predecessorIndexes[i]);
        }

        PrivateBlacklist._recordRoot();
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

    /// @notice Open ONE dispute asking to blacklist every address of `addrs`. Jurors rule on the whole set:
    /// one wrong address means the whole request must be rejected. msg.value pays the arbitration fee.
    /// @param addrs Non-empty, at most MAX_ADDRESSES_PER_REQUEST, strictly ascending, none blacklisted yet
    /// @param evidenceURI IPFS path to the evidence, e.g. "/ipfs/Qm..."
    function addRequest(address[] calldata addrs, string calldata evidenceURI) external payable {
        KlerosDisputes._openRequest(addrs, RequestType.Add, evidenceURI);
    }

    /// @notice Open ONE dispute asking to remove every address of `addrs` from the blacklist. Same rules as
    /// `addRequest`, except every address must currently be blacklisted.
    function removeRequest(address[] calldata addrs, string calldata evidenceURI) external payable {
        KlerosDisputes._openRequest(addrs, RequestType.Remove, evidenceURI);
    }

    function _isListed(address addr) internal view override returns (bool) {
        return isBlacklisted[addr];
    }

    function _addOne(uint256 requestId, address addr, uint256 lowLeafIndex) private {
        if (isBlacklisted[addr]) {
            emit AddressSkipped(requestId, addr);
            return;
        }
        PublicBlacklist._add(addr);
        PrivateBlacklist._add(addr, lowLeafIndex); // lowLeafIndex is private-tree only
    }

    function _removeOne(uint256 requestId, address addr, uint256 predecessorIndex) private {
        if (!isBlacklisted[addr]) {
            emit AddressSkipped(requestId, addr);
            return;
        }
        PublicBlacklist._remove(addr);
        PrivateBlacklist._remove(addr, predecessorIndex); // predecessorIndex is private-tree only
    }
}
