// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

/// @title IDisputes
/// @notice Requests to add or remove a set of addresses. One dispute, one
/// ruling for the whole set. Closed requests (Rejected, Executed) are permanent
/// records and can never be reopened or modified.
/// Approved requests are executed strictly one after another, in the order of
/// their final rulings.
interface IDisputes {
    error AddressesNotStrictlyAscending();
    error ChunkExceedsRequest();
    error ChunkMismatch();
    error EmptyChunk();
    error EmptyEvidence();
    error EmptyRequest();
    error InvalidActionType();
    error InvalidEvidenceURI();
    error NoPendingDispute();
    error NoPositiveRuling();
    error OnlyArbitrator();
    error OutOfOrder();
    error RulingOutOfBounds();
    error TooManyAddresses();
    error ZeroAddress();

    enum DisputeRuling {
        RefuseToArbitrate,
        Accept,
        Reject
    }

    enum ActionType {
        None,
        Add,
        Remove
    }

    enum RequestStatus {
        /// @param None default value, no request exists
        None,
        /// @param Pending dispute open, no final ruling yet
        Pending,
        /// @param Approved jurors ruled in favour; waiting for its turn of
        /// execution
        Approved,
        /// @param Rejected jurors rejected or refused to rule. Final
        Rejected,
        /// @param Executed every address of the set has been processed. Final
        Executed
    }

    struct Action {
        address addr;
        uint256 requiredIndex;
        ActionType actionType;
    }

    struct Request {
        RequestStatus status;
        /// @param requester The address that initiated the request
        address requester;
        /// @param approvalSeq The position in the execution queue; set by an
        /// accepting ruling, 0 if never approved
        uint64 approvalSeq;
        /// @param count The total number of action items in the request
        uint32 count;
        /// @param cursor The number of action items already executed
        uint32 cursor;
        /// @param disputeID arbitrator-side dispute ID (0 is a valid ID, so
        /// check `status` for existence)
        uint256 disputeID;
        /// @param actionsHash Commitment to the full ordered action list
        bytes32 actionsHash;
        /// @param remainingHash commitment to list[cursor:]; bytes32(0) once
        /// everything is executed
        bytes32 remainingHash;
    }

    event RequestCreated(
        uint256 indexed requestId,
        uint256 indexed disputeID,
        address requester,
        string evidenceURI,
        uint256 count,
        bytes32 actionsHash
    );

    /// @dev One per address, so an indexer can list it
    event AddressRequested(
        uint256 indexed requestId, address indexed addr, ActionType actionType
    );

    /// @dev The address was already in the target state when its chunk was
    /// executed, so it was left untouched.
    event AddressSkipped(uint256 indexed requestId, address indexed addr);

    /// @dev Emitted once, when the last chunk is executed
    event RequestConsumed(uint256 indexed requestId);
}
