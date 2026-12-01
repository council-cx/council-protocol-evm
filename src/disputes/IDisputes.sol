// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

/// @title IDisputes
/// @notice Requests to add or remove an address, each settled by a dispute before it can be executed.
interface IDisputes {
    enum RequestType {
        None,
        Add,
        Remove
    }

    enum RequestStatus {
        None,
        Pending, // dispute open, no final ruling yet
        Approved // jurors ruled in favour; waiting to be consumed. Other rulings clear the request
    }

    struct Request {
        RequestType requestType;
        RequestStatus status;
        uint256 disputeID; // arbitrator-side dispute ID (0 is a valid ID, so check `status` for existence)
    }

    event RequestCreated(
        address indexed addr,
        RequestType indexed requestType,
        uint256 indexed disputeID,
        address requester,
        string evidenceURI
    );
    event RequestConsumed(address indexed addr, RequestType indexed requestType);
}
