// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

/// @title IDisputes
/// @notice Requests to add or remove a set of addresses. One dispute, one ruling for the whole set.
/// Closed requests (Rejected, Executed) are permanent records and can never be reopened or modified.
/// Approved requests are executed strictly one after another, in the order of their final rulings.
interface IDisputes {
    enum ActionType {
        None,
        Add,
        Remove
    }

    enum RequestStatus {
        None,
        Pending, // dispute open, no final ruling yet
        Approved, // jurors ruled in favour; waiting for its turn of execution
        Rejected, // jurors rejected or refused to rule. Final
        Executed // every address of the set has been processed. Final
    }

    struct Action {
        address addr;
        uint256 requiredIndex;
        ActionType actionType;
    }

    struct Request {
        RequestStatus status;
        address requester;
        uint64 approvalSeq; // position in the execution queue: set by an accepting ruling, 0 if never approved
        uint32 count; // number of action items in the request
        uint32 cursor; // number of action items already executed
        uint256 disputeID; // arbitrator-side dispute ID (0 is a valid ID, so check `status` for existence)
        bytes32 actionsHash; // commitment to the full ordered action list
        bytes32 remainingHash; // commitment to list[cursor:]; bytes32(0) once everything is executed
    }

    event RequestCreated(
        uint256 indexed requestId,
        uint256 indexed disputeID,
        address requester,
        string evidenceURI,
        uint256 count,
        bytes32 actionsHash
    );

    /// @dev One per address, so an indexer can list every request that ever touched an address.
    event AddressRequested(uint256 indexed requestId, address indexed addr, ActionType actionType);

    /// @dev The address was already in the target state when its chunk was executed, so it was left untouched.
    event AddressSkipped(uint256 indexed requestId, address indexed addr);

    /// @dev Emitted once, when the last chunk of an approved request is executed.
    event RequestConsumed(uint256 indexed requestId);
}
