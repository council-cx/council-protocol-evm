// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {IDisputes} from "./IDisputes.sol";
import {IEvidenceModule} from "./IEvidenceModule.sol";
import {IArbitrableV2} from "@kleros/arbitration/interfaces/IArbitrableV2.sol";
import {IArbitratorV2} from "@kleros/arbitration/interfaces/IArbitratorV2.sol";
import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";

/// @title KlerosDisputes
/// @notice Blacklist update requests for a set of addresses are arbitrated by a
/// Kleros V2 court.
/// @dev `rule()` only records the outcome. The mutation itself happens in
/// `executeRequest` in chunks
abstract contract KlerosDisputes is IDisputes, IArbitrableV2 {
    struct DisputeConfig {
        IArbitratorV2 arbitrator;
        IEvidenceModule evidenceModule;
        bytes arbitratorExtraData;
        uint256 requestTemplateId;
    }

    // 1 = accept the request, 2 = reject it. 0 = refused to rule
    uint256 public constant NUMBER_OF_CHOICES = 2;
    uint256 public constant MAX_ADDRESSES_PER_REQUEST = 9;

    uint8 private constant MIN_PRINTABLE_ASCII = 0x20;
    uint8 private constant DOUBLE_QUOTE = 0x22;
    uint8 private constant BACKSLASH = 0x5c;
    uint256 private constant BYTES32_HEX_LENGTH = 32;

    IArbitratorV2 public immutable ARBITRATOR;
    IEvidenceModule public immutable EVIDENCE_MODULE;

    bytes public arbitratorExtraData; // abi.encode(courtID, minJurors,disputeKitID)
    uint256 public immutable REQUEST_TEMPLATE_ID;

    uint256 public requestCount; // ids start at 1
    uint64 public approvedCount;
    uint64 public nextToExecute = 1; // `approvalSeq` of request that must be executed next.

    mapping(uint256 => Request) public requests;
    mapping(uint256 => uint256) public disputeToRequestId;

    /// @notice Initializes KlerosDispute contract
    /// @param config The dispute configuration (arbitrator, evidence,extra data,template)
    constructor(DisputeConfig memory config) {
        ARBITRATOR = config.arbitrator;
        EVIDENCE_MODULE = config.evidenceModule;
        arbitratorExtraData = config.arbitratorExtraData;
        REQUEST_TEMPLATE_ID = config.requestTemplateId;
    }

    /// @notice Arbitrator callback. Must not revert on valid rulings or it
    /// would brick `executeRuling`.
    /// @dev Only callable by arbitrator (Kleros V2)
    /// @param _disputeID The ID of the dispute being ruled on
    /// @param _ruling The ruling given by the arbitrator
    function rule(uint256 _disputeID, uint256 _ruling) external override {
        if (msg.sender != address(ARBITRATOR)) {
            revert OnlyArbitrator();
        }
        if (_ruling > NUMBER_OF_CHOICES) {
            revert RulingOutOfBounds();
        }

        Request storage request = requests[disputeToRequestId[_disputeID]];
        if (request.status != RequestStatus.Pending || request.disputeID != _disputeID) {
            revert NoPendingDispute();
        }

        if (_ruling == uint256(IDisputes.DisputeRuling.Accept)) {
            request.status = RequestStatus.Approved;

            approvedCount = approvedCount + 1;
            request.approvalSeq = approvedCount;
        } else {
            request.status = RequestStatus.Rejected; // never enters the
            // execution queue
        }

        emit Ruling(ARBITRATOR, _disputeID, _ruling);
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

        // forge-lint: disable-next-item(reentrancy-events)
        emit RequestCreated(
            requestId, disputeID, msg.sender, evidenceURI, numberOfActions, hashChain
        );
        _emitAddressRequestedEvent(requestId, actions);

        EVIDENCE_MODULE.submitEvidence(
            disputeID, _evidenceJson(numberOfActions, hashChain, evidenceURI)
        );
    }

    /// @notice Store the new request data in the contract's state
    /// @dev requestCount starts at 1. Mapping prevents storage waste. 0 means non-existent
    /// @param actionCount The number of action items involved in the request
    /// @param hashChain The hash of the action list
    /// @return requestId The ID of the stored request
    function _storeRequest(uint256 actionCount, bytes32 hashChain)
        private
        returns (uint256 requestId)
    {
        requestId = ++requestCount;
        Request storage request = requests[requestId];

        request.status = RequestStatus.Pending;
        request.requester = msg.sender;
        // casting to 'uint32' is safe because the max number of actions is 9
        // forge-lint: disable-next-line(unsafe-typecast)
        request.count = uint32(actionCount);
        request.actionsHash = hashChain;
        request.remainingHash = hashChain;
    }

    /// @notice Create a new dispute linked to a specific request
    /// Arbitrator keeps all of msg.value; surplus buys extra jurors.
    /// @dev Dispute id and request id might not match. That is why we keep both mappings.
    /// @param requestId The ID of the request for which to create a dispute
    /// @return disputeID The ID of the newly created dispute
    function _createDispute(uint256 requestId) private returns (uint256 disputeID) {
        disputeID =
            ARBITRATOR.createDispute{value: msg.value}(NUMBER_OF_CHOICES, arbitratorExtraData);

        requests[requestId].disputeID = disputeID;
        disputeToRequestId[disputeID] = requestId;
    }

    /// @notice Update request data to notify a chunk of the request was processed.
    /// Marks request as executed after the chunk and hands the turn to the next approved.
    /// @param requestId The ID of the request to advance
    /// @param chunk The current chunk of action items being processed
    /// @param remainingHash Hash of the addresses that follow the processed chunk
    function _advanceRequest(uint256 requestId, Action[] calldata chunk, bytes32 remainingHash)
        internal
    {
        Request storage request = requests[requestId];

        if (request.status != RequestStatus.Approved) {
            revert NoPositiveRuling();
        }
        if (request.approvalSeq != nextToExecute) {
            revert OutOfOrder();
        }
        if (chunk.length == 0) {
            revert EmptyChunk();
        }
        if (chunk.length > request.count - request.cursor) {
            revert ChunkExceedsRequest();
        }
        if (_foldChunk(chunk, remainingHash) != request.remainingHash) {
            revert ChunkMismatch();
        }

        // casting to 'uint32' is safe because the max number of actions in a chunk is 9.
        // forge-lint: disable-next-line(unsafe-typecast)
        request.cursor += uint32(chunk.length);
        request.remainingHash = remainingHash;

        if (request.cursor == request.count) {
            request.status = RequestStatus.Executed;
            nextToExecute++;

            emit RequestConsumed(requestId);
        }
    }

    /// @notice Check list from last to first ensuring strict ascending order
    /// @param actions The list of action items to check
    /// @return The hash chain of the action items
    function _validateAndHash(Action[] calldata actions) private pure returns (bytes32) {
        uint256 numberOfActions = actions.length;
        if (numberOfActions == 0) {
            revert EmptyRequest();
        }
        if (numberOfActions > MAX_ADDRESSES_PER_REQUEST) {
            revert TooManyAddresses();
        }
        if (actions[0].addr == address(0)) {
            revert ZeroAddress();
        }

        bytes32 accumulator = bytes32(0);

        for (uint256 position = numberOfActions; position > 0; position--) {
            Action calldata action = actions[position - 1];

            if (action.actionType != ActionType.Add && action.actionType != ActionType.Remove)
            {
                // forge-lint: disable-next-line(require-revert-in-loop)
                revert InvalidActionType();
            }
            if (position != 1 && actions[position - 2].addr >= action.addr) {
                // forge-lint: disable-next-line(require-revert-in-loop)
                revert AddressesNotStrictlyAscending();
            }

            accumulator = keccak256(abi.encode(action.addr, action.actionType, accumulator));
        }

        return accumulator;
    }

    /// @notice Fold a chunk of action items into a hash chain
    /// @param chunk The chunk of action items to fold into the hash chain
    /// @param accumulator The current hash chain accumulator
    /// @return The updated hash chain after folding in the chunk
    function _foldChunk(Action[] calldata chunk, bytes32 accumulator)
        private
        pure
        returns (bytes32)
    {
        for (uint256 position = chunk.length; position > 0; position--) {
            Action calldata action = chunk[position - 1];
            accumulator = keccak256(abi.encode(action.addr, action.actionType, accumulator));
        }

        return accumulator;
    }

    /// @notice Emit `AddressRequested` events for each address in the chunk
    /// @param requestId The ID of the request for which addresses are requested
    /// @param actions The list of action items being requested
    function _emitAddressRequestedEvent(uint256 requestId, Action[] calldata actions) private {
        for (uint256 index = 0; index < actions.length; index++) {
            Action calldata action = actions[index];

            // forge-lint: disable-next-line(reentrancy-events)
            emit AddressRequested(requestId, action.addr, action.actionType);
        }
    }

    /// @notice Check URI format is coherent and safe
    /// @dev URI is embedded in a JSON string, so reject quotes, backslashes and control bytes.
    /// @param evidenceURI The URI string to validate for safety and coherence
    function _requireSafeURI(string calldata evidenceURI) private pure {
        bytes calldata uriBytes = bytes(evidenceURI);
        if (uriBytes.length == 0) {
            revert EmptyEvidence();
        }

        for (uint256 index = 0; index < uriBytes.length; index++) {
            uint8 character = uint8(uriBytes[index]);
            bool isUnsafe = character < MIN_PRINTABLE_ASCII || character == DOUBLE_QUOTE
                || character == BACKSLASH;

            if (isUnsafe) {
                // forge-lint: disable-next-line(require-revert-in-loop)
                revert InvalidEvidenceURI();
            }
        }
    }

    /// @notice Construct the JSON string for Kleros evidence format
    /// @dev The addresses list lives in the IPFS file and the
    /// `AddressRequested` events.
    /// @dev JSON format: {"name", "description", "fileURI"}
    /// @param actionCount The number of action items involved in the request
    /// @param hashChain The hash chain of the action items involved in the request
    /// @param evidenceURI The URI pointing to the IPFS file containing the evidence
    function _evidenceJson(uint256 actionCount, bytes32 hashChain, string calldata evidenceURI)
        private
        view
        returns (string memory)
    {
        return string.concat(
            '{"name":"Request to update blacklist","description":"Created by ',
            Strings.toHexString(msg.sender),
            " to update ",
            Strings.toString(actionCount),
            " address(es). List hash ",
            Strings.toHexString(uint256(hashChain), BYTES32_HEX_LENGTH),
            '","fileURI":"',
            evidenceURI,
            '"}'
        );
    }
}
