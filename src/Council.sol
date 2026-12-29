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
contract Council is PublicBlacklist, PrivateBlacklist, KlerosDisputes {
    /// @notice Initializes the Council contract
    /// @param arbitrator_ The arbitrator contract (KlerosCore) used for disputes
    /// @param evidenceModule_ The evidence module contract used for disputes
    /// @param extraData Extra data for the arbitrator, encoded as `abi.encode(courtID, minJurors, disputeKitID)`
    /// @param addTemplateId_ The template ID used for add requests
    /// @param removeTemplateId_ The template ID used for remove requests
    constructor(
        IArbitratorV2 arbitrator_,
        IEvidenceModule evidenceModule_,
        bytes memory extraData,
        uint256 addTemplateId_,
        uint256 removeTemplateId_
    ) KlerosDisputes(arbitrator_, evidenceModule_, extraData, addTemplateId_, removeTemplateId_) {}

    /// @notice Add the next chunk of addresses to the blacklist after the addition request has been approved.
    /// Anyone can call this function, the request has to be approved and be the next one to execute.
    /// @dev we use a hash chain to ensure the integrity of the request's list without storing the list on-chain.
    /// @param requestId The approved addition request
    /// @param chunk The next addresses of the request's list, in order, starting at the request's current cursor
    /// @param lowLeavesIndexes physical index of the predecessor leaf in the LeanIMT+ sorted list per address.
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

    /// @notice Remove the next chunk of addresses from the blacklist after the removal request has been approved.
    /// Anyone can call this function, the request has to be approved and be the next one to execute.
    /// @dev we use a hash chain to ensure the integrity of the request's list without storing the list on-chain.
    /// @param requestId The approved removal request
    /// @param chunk The next addresses of the request's list, in order, starting at the request's current cursor
    /// @param predecessorIndexes physical index of the leaf whose nextValue is that address
    /// @param remainingHash Hash of the addresses that follow `chunk` (bytes32(0) for the last chunk)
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
