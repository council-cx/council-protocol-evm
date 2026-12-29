// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {IArbitratorV2} from "@kleros/arbitration/interfaces/IArbitratorV2.sol";
import {PublicBlacklist} from "./blacklist/PublicBlacklist.sol";
import {PrivateBlacklist} from "./blacklist/PrivateBlacklist.sol";
import {KlerosDisputes} from "./disputes/KlerosDisputes.sol";
import {IEvidenceModule} from "./disputes/IEvidenceModule.sol";

/// @title Council
/// @notice A blacklist that allows users to add or remove addresses.
/// @dev Requests can mix add/remove actions and need to be approved through a Kleros dispute.
contract Council is PublicBlacklist, PrivateBlacklist, KlerosDisputes {
    /// @notice Initializes the Council contract
    /// @param _arbitrator The arbitrator contract (KlerosCore) used for disputes
    /// @param _evidenceModule The evidence module contract used for disputes
    /// @param extraData Extra data for the arbitrator, encoded as `abi.encode(courtID, minJurors, disputeKitID)`
    /// @param _requestTemplateId The template ID used for mixed add/remove requests
    constructor(
        IArbitratorV2 _arbitrator,
        IEvidenceModule _evidenceModule,
        bytes memory extraData,
        uint256 _requestTemplateId
    ) KlerosDisputes(_arbitrator, _evidenceModule, extraData, _requestTemplateId) {}

    /// @notice Execute the next chunk of actions after the request has been approved.
    /// Anyone can call this function, the request has to be approved and be the next one to execute.
    /// @dev we use a hash chain to ensure the integrity of the request list without storing it on-chain.
    /// @param requestId The approved request
    /// @param chunk The next action items of the request list, starting at the request cursor
    /// @param remainingHash Hash of the action items that follow `chunk` (bytes32(0) for the last chunk)
    function executeRequest(uint256 requestId, Action[] calldata chunk, bytes32 remainingHash) external {
        KlerosDisputes._advanceRequest(requestId, chunk, remainingHash);

        for (uint256 i = 0; i < chunk.length; i++) {
            if (chunk[i].actionType == ActionType.Add) {
                _addOne(requestId, chunk[i].addr, chunk[i].requiredIndex);
            } else if (chunk[i].actionType == ActionType.Remove) {
                _removeOne(requestId, chunk[i].addr, chunk[i].requiredIndex);
            } else {
                // forge-lint: disable-next-line(require-revert-in-loop)
                revert("Invalid action type");
            }
        }

        PrivateBlacklist._recordRoot();
    }

    /// @notice Open ONE dispute asking to execute all actions in the list.
    /// Jurors rule on the whole set: one wrong action means the whole request must be rejected.
    /// msg.value pays the arbitration fee.
    /// @param actions Non-empty, at most MAX_ADDRESSES_PER_REQUEST, strictly ascending by address
    /// @param evidenceURI IPFS path to the evidence, e.g. "/ipfs/Qm..."
    function createRequest(Action[] calldata actions, string calldata evidenceURI) external payable {
        KlerosDisputes._openRequest(actions, evidenceURI);
    }

    /// @notice Checks if an address is currently blacklisted
    /// @param addr The address to check
    /// @return True if the address is blacklisted, false otherwise
    function _isListed(address addr) internal view returns (bool) {
        return isBlacklisted[addr];
    }

    /// @notice Adds a single address to the blacklist
    /// @dev Updates both the public and private blacklists
    /// @param requestId The ID of the request triggering this addition
    /// @param addr The address to add to the blacklist
    /// @param lowLeafIndex The index of the leaf in the private Merkle tree
    function _addOne(uint256 requestId, address addr, uint256 lowLeafIndex) private {
        if (isBlacklisted[addr]) {
            // forge-lint: disable-next-line(reentrancy-events)
            emit AddressSkipped(requestId, addr);
            return;
        }

        PublicBlacklist._add(addr);
        PrivateBlacklist._add(addr, lowLeafIndex);
    }

    /// @notice Removes a single address from the blacklist
    /// @dev Updates both the public and private blacklists
    /// @param requestId The ID of the request triggering this removal
    /// @param addr The address to remove from the blacklist
    /// @param predecessorIndex The index of the predecessor in the private Merkle tree
    function _removeOne(uint256 requestId, address addr, uint256 predecessorIndex) private {
        if (!isBlacklisted[addr]) {
            // forge-lint: disable-next-line(reentrancy-events)
            emit AddressSkipped(requestId, addr);
            return;
        }

        PublicBlacklist._remove(addr);
        PrivateBlacklist._remove(addr, predecessorIndex);
    }
}
