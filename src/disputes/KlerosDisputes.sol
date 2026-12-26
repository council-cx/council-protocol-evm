// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {IArbitrableV2} from "@kleros/arbitration/interfaces/IArbitrableV2.sol";
import {IArbitratorV2} from "@kleros/arbitration/interfaces/IArbitratorV2.sol";
import {IDisputes} from "./IDisputes.sol";
import {IEvidenceModule} from "./IEvidenceModule.sol";

/// @title KlerosDisputes
/// @notice Adaptor to Kleros V2: add/remove requests for a set of addresses are arbitrated by a Kleros court.
/// @dev `rule()` only records the outcome. The mutation itself happens in `add`/`remove`, in chunks, because
/// the private tree needs index hints and each insert is expensive.
///
/// Set commitment: addresses are sorted ascending and unique. The hash chain is built from the END of the list:
///   h(n) = 0,  h(i) = keccak256(abi.encode(addr[i], h(i + 1))),  addressesHash = h(0).
/// Executing a chunk starting at `cursor` needs the hash of the list after the chunk. Folding the chunk over that
/// hash must reproduce the stored `remainingHash`, so EVERY chunk is verified before it is applied (a forward
/// chain could only be checked at the very end, after wrong addresses were already blacklisted).
///
/// Execution order: approved requests are executed one at a time, in the order of their FINAL RULINGS (not of their
/// creation). Otherwise an old approval could be applied after a newer, contradicting decision and undo it.
/// Pending and rejected requests never take part in the queue.
abstract contract KlerosDisputes is IDisputes, IArbitrableV2 {
    uint256 public constant NUMBER_OF_CHOICES = 2; // 1 = accept the request, 2 = reject it. 0 = refused to rule
    uint256 public constant RULING_ACCEPT = 1;
    /// @notice Largest request that ONE `add` transaction can execute in full, on a tree of any realistic size.
    /// @dev Derived from the single-transaction gas cap, not chosen by hand.
    ///
    /// Cap: since the Fusaka upgrade (3 Dec 2025) EIP-7825 limits every Ethereum mainnet transaction to
    /// 2^24 = 16,777,216 gas, which is stricter than the block gas limit: https://eips.ethereum.org/EIPS/eip-7825
    /// Budget: 16,777,216 * 90 / 100 = 15,099,494 gas (10 percent safety margin).
    ///
    /// Measured on 2026-12-10 with `Council.add` (tree insert, public mapping write, events, calldata, hash-chain
    /// fold, root record, 21,000 intrinsic gas), cold storage, SCATTERED low-leaf indexes, the repo's foundry.toml
    /// (optimizer runs 200), on trees of 1k..100k leaves (depth 10..17), chunks of 1..9 addresses (test/GasBench.t.sol).
    /// Per depth d, perAddress(d) is the slope of gas over the chunk size and fixed(d) is the gas of a 1-address call
    /// (the fixed overhead; it includes one address, which makes the result conservative). Fit over depths 10..17:
    ///   perAddress(d) = 284,338 + 38,243 * d     fixed(d) = 261,823 + 57,840 * d
    /// ESTIMATE, extrapolated to depth 30 (about 1B leaves, the project's largest sizing target):
    ///   perAddress(30) = 1,431,628 gas, fixed(30) = 1,997,023 gas
    /// MAX_ADDRESSES_PER_REQUEST = floor((15,099,494 - 1,997,023) / 1,431,628) = floor(9.15) = 9
    ///
    /// WARNING: recompute this if the tree implementation, the hash function or the work done per address in
    /// `add` changes. A SNARK-batched design (one proof for many inserts) would raise it by a large factor.
    /// Creating a request costs calldata and logs (about 5k gas per address), far below this bound.
    uint256 public constant MAX_ADDRESSES_PER_REQUEST = 9;

    IArbitratorV2 public immutable arbitrator;
    IEvidenceModule public immutable evidenceModule;

    bytes public arbitratorExtraData; // abi.encode(courtID, minJurors, disputeKitID)
    uint256 public addTemplateId; // Kleros dispute template shown to jurors for add requests
    uint256 public removeTemplateId; // ... and for remove requests

    uint256 public requestCount; // last issued request id; ids start at 1
    mapping(uint256 => Request) public requests;
    mapping(uint256 => uint256) public disputeToRequestId;

    /// @notice Number of requests that received an accepting ruling. The k-th one gets `approvalSeq` k.
    uint64 public approvedCount;
    /// @notice `approvalSeq` of the request that must be executed next. A request can only be executed when its
    /// sequence number equals this one, and it advances when that request completes. Starts at 1.
    uint64 public nextToExecute = 1;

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

    /// @dev Whether `addr` is currently blacklisted. Implemented by the blacklist side of Council.
    function _isListed(address addr) internal view virtual returns (bool);

    // ---------------------------------------------------------------- Views

    /// @notice Arbitrator callback. Must not revert on valid rulings or it would brick `executeRuling`.
    function rule(uint256 _disputeID, uint256 _ruling) external override {
        require(msg.sender == address(arbitrator), "Only arbitrator");
        require(_ruling <= NUMBER_OF_CHOICES, "Ruling out of bounds");

        Request storage request = requests[disputeToRequestId[_disputeID]];
        require(request.status == RequestStatus.Pending && request.disputeID == _disputeID, "No pending dispute");

        if (_ruling == RULING_ACCEPT) {
            request.status = RequestStatus.Approved;
            request.approvalSeq = ++approvedCount;
        } else {
            request.status = RequestStatus.Rejected; // never enters the execution queue
        }
        emit Ruling(arbitrator, _disputeID, _ruling);
    }

    // ------------------------------------------------------------- Internal

    function _openRequest(address[] calldata addrs, RequestType requestType, string calldata evidenceURI) internal {
        _requireSafeURI(evidenceURI);
        bytes32 addressesHash = _validateAndHash(addrs, requestType);

        uint256 requestId = _storeRequest(requestType, addrs.length, addressesHash);
        uint256 disputeID = _createDispute(requestId);

        evidenceModule.submitEvidence(disputeID, _evidenceJson(addrs.length, addressesHash, requestType, evidenceURI));

        uint256 templateId = requestType == RequestType.Add ? addTemplateId : removeTemplateId;
        emit DisputeRequest(arbitrator, disputeID, templateId);
        emit RequestCreated(requestId, requestType, disputeID, msg.sender, evidenceURI, addrs.length, addressesHash);
        _emitAddressRequested(requestId, addrs, requestType);
    }

    function _storeRequest(RequestType requestType, uint256 count, bytes32 addressesHash)
        private
        returns (uint256 requestId)
    {
        requestId = ++requestCount;
        Request storage request = requests[requestId];
        request.requestType = requestType;
        request.status = RequestStatus.Pending;
        request.requester = msg.sender;
        request.count = uint32(count);
        request.addressesHash = addressesHash;
        request.remainingHash = addressesHash;
    }

    function _createDispute(uint256 requestId) private returns (uint256 disputeID) {
        // The arbitrator keeps all of msg.value; anything above the cost buys extra jurors.
        disputeID = arbitrator.createDispute{value: msg.value}(NUMBER_OF_CHOICES, arbitratorExtraData);
        requests[requestId].disputeID = disputeID;
        disputeToRequestId[disputeID] = requestId;
    }

    /// @dev Checks the next chunk against the stored commitment and advances the cursor. Marks the request
    /// Executed after the last chunk and hands the turn to the next approved request. Reverts unless the request
    /// is Approved, of type `requestType` and first in the execution queue.
    /// @param remainingHash Hash of the addresses that follow `chunk` in the original list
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

    /// @dev One pass, from the last address to the first: strict ascending order (which also means unique), non-zero,
    /// state compatible with the request type, and the hash chain.
    function _validateAndHash(address[] calldata addrs, RequestType requestType) private view returns (bytes32 acc) {
        uint256 n = addrs.length;
        require(n > 0, "Empty request");
        require(n <= MAX_ADDRESSES_PER_REQUEST, "Too many addresses");
        require(addrs[0] != address(0), "Zero address");

        bool wantListed = requestType == RequestType.Remove;
        for (uint256 i = n; i > 0; i--) {
            address addr = addrs[i - 1];
            require(i == 1 || addrs[i - 2] < addr, "Addresses not strictly ascending");
            require(_isListed(addr) == wantListed, wantListed ? "Not blacklisted" : "Already blacklisted");
            acc = keccak256(abi.encode(addr, acc));
        }
    }

    function _foldChunk(address[] calldata chunk, bytes32 acc) private pure returns (bytes32) {
        for (uint256 i = chunk.length; i > 0; i--) {
            acc = keccak256(abi.encode(chunk[i - 1], acc));
        }
        return acc;
    }

    function _emitAddressRequested(uint256 requestId, address[] calldata addrs, RequestType requestType) private {
        for (uint256 i = 0; i < addrs.length; i++) {
            emit AddressRequested(requestId, addrs[i], requestType);
        }
    }

    /// @dev The URI is embedded in a JSON string, so reject quotes, backslashes and control bytes.
    function _requireSafeURI(string calldata uri) private pure {
        bytes calldata b = bytes(uri);
        require(b.length > 0, "Empty evidence");
        for (uint256 i = 0; i < b.length; i++) {
            require(b[i] >= 0x20 && b[i] != 0x22 && b[i] != 0x5c, "Invalid evidence URI");
        }
    }

    /// @dev Kleros evidence format: {name, description, fileURI}. The address list itself lives in the IPFS file
    /// and in the `AddressRequested` events; the description only carries its count and hash.
    function _evidenceJson(uint256 count, bytes32 addressesHash, RequestType requestType, string calldata uri)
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
            Strings.toHexString(uint256(addressesHash), 32),
            '","fileURI":"',
            uri,
            '"}'
        );
    }
}
