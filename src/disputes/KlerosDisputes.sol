// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {IArbitrableV2} from "@kleros/arbitration/interfaces/IArbitrableV2.sol";
import {IArbitratorV2} from "@kleros/arbitration/interfaces/IArbitratorV2.sol";
import {IDisputes} from "./IDisputes.sol";
import {IEvidenceModule} from "./IEvidenceModule.sol";

/// @title KlerosDisputes
/// @notice Blacklist update requests for a set of addresses are arbitrated by a Kleros V2 court.
/// @dev `rule()` only records the outcome. The mutation itself happens in `executeRequest` in chunks
abstract contract KlerosDisputes is IDisputes, IArbitrableV2 {
    // 1 = accept the request, 2 = reject it. 0 = refused to rule
    uint256 public constant NUMBER_OF_CHOICES = 2;
    uint256 public constant RULING_ACCEPT = 1;
    uint256 public constant MAX_ADDRESSES_PER_REQUEST = 9;

    IArbitratorV2 public immutable arbitrator;
    IEvidenceModule public immutable evidenceModule;

    bytes public arbitratorExtraData; // abi.encode(courtID, minJurors, disputeKitID)
    uint256 public requestTemplateId;

    uint256 public requestCount; // ids start at 1
    uint64 public approvedCount;
    uint64 public nextToExecute = 1; // `approvalSeq` of request that must be executed next.

    mapping(uint256 => Request) public requests;
    mapping(uint256 => uint256) public disputeToRequestId;

    /// @notice Initializes KlerosDispute contract
    /// @param _arbitrator The arbitrator contract (KlerosCore) used for disputes
    /// @param _evidenceModule The evidence module contract used for disputes
    /// @param _arbitratorExtraData Extra data for the arbitrator
    /// @param _requestTemplateId The template ID used for requests (add/remove actions)
    constructor(
        IArbitratorV2 _arbitrator,
        IEvidenceModule _evidenceModule,
        bytes memory _arbitratorExtraData,
        uint256 _requestTemplateId
    ) {
        arbitrator = _arbitrator;
        evidenceModule = _evidenceModule;
        arbitratorExtraData = _arbitratorExtraData;
        requestTemplateId = _requestTemplateId;
    }

    /// @notice Arbitrator callback. Must not revert on valid rulings or it would brick `executeRuling`.
    /// @dev Only callable by arbitrator (Kleros V2)
    /// @param _disputeID The ID of the dispute being ruled on
    /// @param _ruling The ruling given by the arbitrator
    function rule(uint256 _disputeID, uint256 _ruling) external override {
        require(msg.sender == address(arbitrator), "Only arbitrator");
        require(_ruling <= NUMBER_OF_CHOICES, "Ruling out of bounds");

        Request storage request = requests[disputeToRequestId[_disputeID]];
        require(request.status == RequestStatus.Pending && request.disputeID == _disputeID, "No pending dispute");

        if (_ruling == RULING_ACCEPT) {
            request.status = RequestStatus.Approved;
            approvedCount = approvedCount + 1;
            request.approvalSeq = approvedCount;
        } else {
            request.status = RequestStatus.Rejected; // never enters the execution queue
        }

        emit Ruling(arbitrator, _disputeID, _ruling);
    }

    /// @notice Opens a new request (add/remove actions)
    /// @dev Internally each new request is linked to a dispute. IDs might not match
    /// @param actions The ordered list of actions involved in the request
    /// @param evidenceURI The URI pointing to the evidence supporting the request
    function _openRequest(Action[] calldata actions, string calldata evidenceURI) internal {
        _requireSafeURI(evidenceURI);
        uint256 numberOfActions = actions.length;
        bytes32 hashChain = _validateAndHash(actions);

        uint256 requestId = _storeRequest(numberOfActions, hashChain);
        uint256 disputeID = _createDispute(requestId);

        evidenceModule.submitEvidence(disputeID, _evidenceJson(numberOfActions, hashChain, evidenceURI));

        // forge-lint: disable-next-line(reentrancy-events)
        emit RequestCreated(requestId, disputeID, msg.sender, evidenceURI, numberOfActions, hashChain);
        _emitAddressRequestedEvent(requestId, actions);
    }

    /// @notice Store the new request data in the contract's state
    /// @dev requestCount starts at 1. Mapping prevents storage waste. 0 means non-existent
    /// @param count The number of action items involved in the request
    /// @param hashChain The hash of the action list
    /// @return requestId The ID of the stored request
    function _storeRequest(uint256 count, bytes32 hashChain) private returns (uint256 requestId) {
        requestId = ++requestCount;
        Request storage request = requests[requestId];

        request.status = RequestStatus.Pending;
        request.requester = msg.sender;
        // casting to 'uint32' is safe because the max number of actions is 9
        // forge-lint: disable-next-line(unsafe-typecast)
        request.count = uint32(count);
        request.actionsHash = hashChain;
        request.remainingHash = hashChain;
    }

    /// @notice Create a new dispute linked to a specific request
    /// Arbitrator keeps all of msg.value; surplus buys extra jurors.
    /// @dev Dispute id and request id might not match. That is why we keep both mappings.
    /// @param requestId The ID of the request for which to create a dispute
    /// @return disputeID The ID of the newly created dispute
    function _createDispute(uint256 requestId) private returns (uint256 disputeID) {
        disputeID = arbitrator.createDispute{value: msg.value}(NUMBER_OF_CHOICES, arbitratorExtraData);

        requests[requestId].disputeID = disputeID;
        disputeToRequestId[disputeID] = requestId;
    }

    /// @notice Update request data to notify a chunk of the request was processed.
    /// Marks the request as executed after the last chunk and hands the turn to the next approved.
    /// @param requestId The ID of the request to advance
    /// @param chunk The current chunk of action items being processed
    /// @param remainingHash Hash of the addresses that follow the processed chunk
    function _advanceRequest(uint256 requestId, Action[] calldata chunk, bytes32 remainingHash) internal {
        Request storage request = requests[requestId];

        require(request.status == RequestStatus.Approved, "No positive ruling");
        require(request.approvalSeq == nextToExecute, "Out of order");
        require(chunk.length > 0, "Empty chunk");
        require(chunk.length <= request.count - request.cursor, "Chunk exceeds request");
        require(_foldChunk(chunk, remainingHash) == request.remainingHash, "Chunk mismatch");

        // casting to 'uint32' is safe because the max number of actions in a chunk is 9
        // forge-lint: disable-next-line(unsafe-typecast)
        request.cursor += uint32(chunk.length);
        request.remainingHash = remainingHash;

        if (request.cursor == request.count) {
            request.status = RequestStatus.Executed;
            nextToExecute++;

            emit RequestConsumed(requestId);
        }
    }

    /// @notice Check list from last to first ensuring strict ascending order by address
    /// @param actions The list of action items to check
    /// @return The hash chain of the action items
    function _validateAndHash(Action[] calldata actions) private pure returns (bytes32) {
        uint256 numberOfActions = actions.length;
        require(numberOfActions > 0, "Empty request");
        require(numberOfActions <= MAX_ADDRESSES_PER_REQUEST, "Too many addresses");
        require(actions[0].addr != address(0), "Zero address at start of the list");

        bytes32 accumulator = bytes32(0);

        for (uint256 i = numberOfActions; i > 0; i--) {
            ActionType actionType = actions[i - 1].actionType;
            address addr = actions[i - 1].addr;

            // forge-lint: disable-next-line(require-revert-in-loop)
            require(actionType == ActionType.Add || actionType == ActionType.Remove, "Invalid action type");
            // forge-lint: disable-next-line(require-revert-in-loop)
            require(i == 1 || actions[i - 2].addr < addr, "Addresses not strictly ascending");

            accumulator = keccak256(abi.encode(addr, actionType, accumulator));
        }

        return accumulator;
    }

    /// @notice Fold a chunk of action items into a hash chain
    /// @param chunk The chunk of action items to fold into the hash chain
    /// @param accumulator The current hash chain accumulator
    /// @return The updated hash chain after folding in the chunk
    function _foldChunk(Action[] calldata chunk, bytes32 accumulator) private pure returns (bytes32) {
        for (uint256 i = chunk.length; i > 0; i--) {
            accumulator = keccak256(abi.encode(chunk[i - 1].addr, chunk[i - 1].actionType, accumulator));
        }

        return accumulator;
    }

    /// @notice Emit `AddressRequested` events for each address in the chunk
    /// @param requestId The ID of the request for which addresses are requested
    /// @param actions The list of action items being requested
    function _emitAddressRequestedEvent(uint256 requestId, Action[] calldata actions) private {
        for (uint256 i = 0; i < actions.length; i++) {
            // forge-lint: disable-next-line(reentrancy-events)
            emit AddressRequested(requestId, actions[i].addr, actions[i].actionType);
        }
    }

    /// @notice Check URI format is coherent and safe
    /// @dev The URI is embedded in a JSON string, so reject quotes, backslashes and control bytes.
    /// @param uri The URI string to validate for safety and coherence
    function _requireSafeURI(string calldata uri) private pure {
        bytes calldata b = bytes(uri);
        require(b.length > 0, "Empty evidence");

        for (uint256 i = 0; i < b.length; i++) {
            // forge-lint: disable-next-line(require-revert-in-loop)
            require(b[i] >= 0x20 && b[i] != 0x22 && b[i] != 0x5c, "Invalid evidence URI");
        }
    }

    /// @notice Construct the JSON string for Kleros evidence format
    /// @dev The addresses list lives in the IPFS file and the `AddressRequested` events.
    /// @dev JSON format: {"name", "description", "fileURI"}
    /// @param count The number of action items involved in the request
    /// @param hashChain The hash chain of the action items involved in the request
    /// @param uri The URI pointing to the IPFS file containing the evidence
    function _evidenceJson(uint256 count, bytes32 hashChain, string calldata uri) private view returns (string memory) {
        return string.concat(
            '{"name":"Request to update blacklist","description":"Created by ',
            Strings.toHexString(msg.sender),
            " to update ",
            Strings.toString(count),
            " address(es). List hash ",
            Strings.toHexString(uint256(hashChain), 32),
            '","fileURI":"',
            uri,
            '"}'
        );
    }
}
