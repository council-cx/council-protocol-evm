// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {IArbitrableV2} from "@kleros/arbitration/interfaces/IArbitrableV2.sol";
import {IArbitratorV2} from "@kleros/arbitration/interfaces/IArbitratorV2.sol";
import {IDisputes} from "./IDisputes.sol";
import {IEvidenceModule} from "./IEvidenceModule.sol";

/// @title KlerosDisputes
/// @notice add and remove requests functions for a set of addresses are arbitrated by a Kleros V2 court.
/// @dev `rule()` only records the outcome. The mutation itself happens in `add`/`remove` in chunks
abstract contract KlerosDisputes is IDisputes, IArbitrableV2 {
    // 1 = accept the request, 2 = reject it. 0 = refused to rule
    uint256 public constant NUMBER_OF_CHOICES = 2;
    uint256 public constant RULING_ACCEPT = 1;
    uint256 public constant MAX_ADDRESSES_PER_REQUEST = 9;

    IArbitratorV2 public immutable arbitrator;
    IEvidenceModule public immutable evidenceModule;

    bytes public arbitratorExtraData; // abi.encode(courtID, minJurors, disputeKitID)
    uint256 public addTemplateId;
    uint256 public removeTemplateId;

    uint256 public requestCount; // ids start at 1
    uint64 public approvedCount;
    uint64 public nextToExecute = 1; // `approvalSeq` of request that must be executed next.

    mapping(uint256 => Request) public requests;
    mapping(uint256 => uint256) public disputeToRequestId;

    /// @notice Initializes KlerosDispute contract
    /// @param _arbitrator The arbitrator contract (KlerosCore) used for disputes
    /// @param _evidenceModule The evidence module contract used for disputes
    /// @param _arbitratorExtraData Extra data for the arbitrator
    /// @param _addTemplateId The template ID used for add requests
    /// @param _removeTemplateId The template ID used for remove requests
    constructor(
        IArbitratorV2 _arbitrator,
        IEvidenceModule _evidenceModule,
        bytes memory _arbitratorExtraData,
        uint256 _addTemplateId,
        uint256 _removeTemplateId
    ) {
        arbitrator = _arbitrator;
        evidenceModule = _evidenceModule;
        arbitratorExtraData = _arbitratorExtraData;
        addTemplateId = _addTemplateId;
        removeTemplateId = _removeTemplateId;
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

    /// @notice Opens a new add or removal request
    /// @dev Internally each new request is linked to a dispute. IDs might not match
    /// @param addresses The list of addresses involved in the request
    /// @param requestType The type of request (Add or Remove)
    /// @param evidenceURI The URI pointing to the evidence supporting the request
    function _openRequest(address[] calldata addresses, RequestType requestType, string calldata evidenceURI) internal {
        _requireSafeURI(evidenceURI);
        uint256 numberOfAddresses = addresses.length;
        bytes32 hashChain = _validateAndHash(addresses);

        uint256 requestId = _storeRequest(requestType, numberOfAddresses, hashChain);
        uint256 disputeID = _createDispute(requestId);

        evidenceModule.submitEvidence(disputeID, _evidenceJson(numberOfAddresses, hashChain, requestType, evidenceURI));

        emit RequestCreated(requestId, requestType, disputeID, msg.sender, evidenceURI, numberOfAddresses, hashChain);
        _emitAddressRequestedEvent(requestId, addresses, requestType);
    }

    /// @notice Store the new request data in the contract's state
    /// @dev requestCount starts at 1. Mapping prevents storage waste. 0 means non-existent
    /// @param requestType The type of request (Add or Remove)
    /// @param count The number of addresses involved in the request
    /// @param hashChain The hash of the addresses list
    /// @return requestId The ID of the stored request
    function _storeRequest(RequestType requestType, uint256 count, bytes32 hashChain)
        private
        returns (uint256 requestId)
    {
        requestId = ++requestCount;
        Request storage request = requests[requestId];

        request.requestType = requestType;
        request.status = RequestStatus.Pending;
        request.requester = msg.sender;
        request.count = uint32(count);
        request.addressesHash = hashChain;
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
    /// @param requestType The type of the request being advanced
    /// @param chunk The current chunk of addresses being processed
    /// @param remainingHash Hash of the addresses that follow the processed chunk
    function _advanceRequest(
        uint256 requestId,
        RequestType requestType,
        address[] calldata chunk,
        bytes32 remainingHash
    ) internal {
        Request storage request = requests[requestId];

        require(request.status == RequestStatus.Approved, "No positive ruling");
        require(request.requestType == requestType, "Incorrect request type");
        require(request.approvalSeq == nextToExecute, "Out of order");
        require(chunk.length > 0, "Empty chunk");
        require(chunk.length <= request.count - request.cursor, "Chunk exceeds request");
        require(_foldChunk(chunk, remainingHash) == request.remainingHash, "Chunk mismatch");

        request.cursor += uint32(chunk.length);
        request.remainingHash = remainingHash;

        if (request.cursor == request.count) {
            request.status = RequestStatus.Executed;
            nextToExecute++;

            emit RequestConsumed(requestId, requestType);
        }
    }

    /// @notice Check list from last to first ensuring strict ascending order
    /// The check includes unique items and non-zero address at 0 index that covers all others.
    /// @param addresses The list of addresses to check
    /// @return The hash chain of the addresses
    function _validateAndHash(address[] calldata addresses) private pure returns (bytes32) {
        uint256 numberOfAddresses = addresses.length;
        require(numberOfAddresses > 0, "Empty request");
        require(numberOfAddresses <= MAX_ADDRESSES_PER_REQUEST, "Too many addresses");
        require(addresses[0] != address(0), "Zero address at start of the list");

        bytes32 accumulator;

        for (uint256 i = numberOfAddresses; i > 0; i--) {
            address addr = addresses[i - 1];
            require(i == 1 || addresses[i - 2] < addr, "Addresses not strictly ascending");

            accumulator = keccak256(abi.encode(addr, accumulator));
        }

        return accumulator;
    }

    /// @notice Fold a chunk of addresses into a hash chain
    /// @param chunk The chunk of addresses to fold into the hash chain
    /// @param accumulator The current hash chain accumulator
    /// @return The updated hash chain after folding in the chunk
    function _foldChunk(address[] calldata chunk, bytes32 accumulator) private pure returns (bytes32) {
        for (uint256 i = chunk.length; i > 0; i--) {
            accumulator = keccak256(abi.encode(chunk[i - 1], accumulator));
        }

        return accumulator;
    }

    /// @notice Emit `AddressRequested` events for each address in the chunk
    /// @param requestId The ID of the request for which addresses are requested
    /// @param addresses The list of addresses being requested
    /// @param requestType The type of the request being processed
    function _emitAddressRequestedEvent(uint256 requestId, address[] calldata addresses, RequestType requestType)
        private
    {
        for (uint256 i = 0; i < addresses.length; i++) {
            emit AddressRequested(requestId, addresses[i], requestType);
        }
    }

    /// @notice Check URI format is coherent and safe
    /// @dev The URI is embedded in a JSON string, so reject quotes, backslashes and control bytes.
    /// @param uri The URI string to validate for safety and coherence
    function _requireSafeURI(string calldata uri) private pure {
        bytes calldata b = bytes(uri);
        require(b.length > 0, "Empty evidence");

        for (uint256 i = 0; i < b.length; i++) {
            require(b[i] >= 0x20 && b[i] != 0x22 && b[i] != 0x5c, "Invalid evidence URI");
        }
    }

    /// @notice Construct the JSON string for Kleros evidence format
    /// @dev The addresses list lives in the IPFS file and the `AddressRequested` events.
    /// @dev JSON format: {"name", "description", "fileURI"}
    /// @param count The number of addresses involved in the request
    /// @param hashChain The hash chain of the addresses involved in the request
    /// @param requestType The type of the request being processed
    /// @param uri The URI pointing to the IPFS file containing the evidence
    function _evidenceJson(uint256 count, bytes32 hashChain, RequestType requestType, string calldata uri)
        private
        view
        returns (string memory)
    {
        string memory action = requestType == RequestType.Add ? "add" : "remove";

        return string.concat(
            '{"name":"Request to ',
            action,
            '","description":"Submitted by ',
            Strings.toHexString(msg.sender),
            " to ",
            action,
            " ",
            Strings.toString(count),
            " address(es). List hash ",
            Strings.toHexString(uint256(hashChain), 32),
            '","fileURI":"',
            uri,
            '"}'
        );
    }
}
