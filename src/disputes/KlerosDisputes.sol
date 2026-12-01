// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {IArbitrableV2} from "@kleros/arbitration/interfaces/IArbitrableV2.sol";
import {IArbitratorV2} from "@kleros/arbitration/interfaces/IArbitratorV2.sol";
import {IDisputes} from "./IDisputes.sol";
import {IEvidenceModule} from "./IEvidenceModule.sol";

/// @title KlerosDisputes
/// @notice Adaptor to Kleros V2: add/remove requests are arbitrated by a Kleros court.
/// @dev `rule()` only records the outcome. The mutation itself happens in `add`/`remove`, which call
/// `_consumeApproved`, because the private tree needs an index hint that is only known at execution time.
abstract contract KlerosDisputes is IDisputes, IArbitrableV2 {
    uint256 public constant NUMBER_OF_CHOICES = 2; // 1 = accept the request, 2 = reject it. 0 = refused to rule
    uint256 public constant RULING_ACCEPT = 1;

    IArbitratorV2 public immutable arbitrator;
    IEvidenceModule public immutable evidenceModule;

    bytes public arbitratorExtraData; // abi.encode(courtID, minJurors, disputeKitID)
    uint256 public addTemplateId; // Kleros dispute template shown to jurors for add requests
    uint256 public removeTemplateId; // ... and for remove requests

    mapping(address => Request) public requests;
    mapping(uint256 => address) public disputeToAddress;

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

    // ---------------------------------------------------------------- Views

    /// @notice Arbitrator callback. Must not revert on valid rulings or it would brick `executeRuling`.
    function rule(uint256 _disputeID, uint256 _ruling) external override {
        require(msg.sender == address(arbitrator), "Only arbitrator");
        require(_ruling <= NUMBER_OF_CHOICES, "Ruling out of bounds");

        address addr = disputeToAddress[_disputeID];
        Request storage request = requests[addr];
        require(request.status == RequestStatus.Pending && request.disputeID == _disputeID, "No pending dispute");

        if (_ruling == RULING_ACCEPT) {
            request.status = RequestStatus.Approved;
        } else {
            delete disputeToAddress[_disputeID];
            delete requests[addr];
        }
        emit Ruling(arbitrator, _disputeID, _ruling);
    }

    // ------------------------------------------------------------- Internal

    function _openRequest(address addr, RequestType requestType, string calldata evidenceURI) internal {
        require(addr != address(0), "Zero address");
        require(requests[addr].status == RequestStatus.None, "Request already open");
        _requireSafeURI(evidenceURI);

        requests[addr].requestType = requestType;
        requests[addr].status = RequestStatus.Pending;

        // The arbitrator keeps all of msg.value; anything above the cost buys extra jurors.
        uint256 disputeID = arbitrator.createDispute{value: msg.value}(NUMBER_OF_CHOICES, arbitratorExtraData);
        requests[addr].disputeID = disputeID;
        disputeToAddress[disputeID] = addr;

        evidenceModule.submitEvidence(disputeID, _evidenceJson(addr, requestType, evidenceURI));

        uint256 templateId = requestType == RequestType.Add ? addTemplateId : removeTemplateId;
        emit DisputeRequest(arbitrator, disputeID, templateId);
        emit RequestCreated(addr, requestType, disputeID, msg.sender, evidenceURI);
    }

    /// @dev Reverts unless jurors approved a request of this type. Deleting the request stops an old approval
    /// from being replayed after a later change.
    function _consumeApproved(address addr, RequestType requestType) internal {
        Request storage request = requests[addr];
        require(request.status == RequestStatus.Approved && request.requestType == requestType, "No positive ruling");

        delete disputeToAddress[request.disputeID];
        delete requests[addr];
        emit RequestConsumed(addr, requestType);
    }

    /// @dev The URI is embedded in a JSON string, so reject quotes, backslashes and control bytes.
    function _requireSafeURI(string calldata uri) private pure {
        bytes calldata b = bytes(uri);
        require(b.length > 0, "Empty evidence");
        for (uint256 i = 0; i < b.length; i++) {
            require(b[i] >= 0x20 && b[i] != 0x22 && b[i] != 0x5c, "Invalid evidence URI");
        }
    }

    /// @dev Kleros evidence format: {name, description, fileURI}.
    function _evidenceJson(address addr, RequestType requestType, string calldata uri)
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
            Strings.toHexString(addr),
            '","fileURI":"',
            uri,
            '"}'
        );
    }
}
