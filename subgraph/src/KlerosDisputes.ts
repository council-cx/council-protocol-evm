import { BigInt, Bytes } from "@graphprotocol/graph-ts";
import {
  DisputeRequest as DisputeRequestContractEvent,
  RequestConsumed as RequestConsumedContractEvent,
  RequestCreated as RequestCreatedContractEvent,
  Ruling as RulingContractEvent,
} from "../generated/Council/Council";
import {
  DisputeRequestEvent,
  Request,
  RequestConsumedEvent,
  RequestCreatedEvent,
  RulingEvent,
} from "../generated/schema";
import { getEventId } from "./address";

const RULING_REFUSE = BigInt.fromI32(0);
const RULING_ACCEPT = BigInt.fromI32(1);
// eslint-disable-next-line @typescript-eslint/no-magic-numbers -- Kleros ruling code 2 means reject.
const RULING_REJECT = BigInt.fromI32(2);

const REQUEST_PENDING = "PENDING";
const REQUEST_EXECUTED = "EXECUTED";
const RULING_TYPE_REFUSE = "REFUSE_TO_ARBITRATE";
const RULING_TYPE_ACCEPT = "ACCEPT";
const RULING_TYPE_REJECT = "REJECT";
const RULING_TYPE_UNKNOWN = "UNKNOWN";

const ZERO_ADDRESS_BYTES = Bytes.fromHexString(
  "0x0000000000000000000000000000000000000000"
) as Bytes;
const ZERO_BYTES32 = Bytes.fromHexString(
  "0x0000000000000000000000000000000000000000000000000000000000000000"
) as Bytes;

function loadOrCreateRequest(requestId: BigInt): Request {
  const entityId = requestId.toString();
  let request = Request.load(entityId);

  if (request == null) {
    request = new Request(entityId);
    request.requestId = requestId;
    request.disputeId = BigInt.zero();
    request.requester = ZERO_ADDRESS_BYTES;
    request.evidenceURI = "";
    request.count = BigInt.zero();
    request.actionsHash = ZERO_BYTES32;
    request.status = REQUEST_PENDING;
    request.createdAt = BigInt.zero();
    request.createdBlock = BigInt.zero();
    request.createdTransaction = ZERO_BYTES32;
  }

  return request;
}

function toRulingType(ruling: BigInt): string {
  if (ruling.equals(RULING_REFUSE)) {
    return RULING_TYPE_REFUSE;
  }

  if (ruling.equals(RULING_ACCEPT)) {
    return RULING_TYPE_ACCEPT;
  }

  if (ruling.equals(RULING_REJECT)) {
    return RULING_TYPE_REJECT;
  }

  return RULING_TYPE_UNKNOWN;
}

function saveRequestCreatedEvent(
  event: RequestCreatedContractEvent,
  eventId: string
): void {
  const requestCreatedEvent = new RequestCreatedEvent(eventId);

  requestCreatedEvent.requestId = event.params.requestId;
  requestCreatedEvent.disputeId = event.params.disputeID;
  requestCreatedEvent.requester = event.params.requester;
  requestCreatedEvent.evidenceURI = event.params.evidenceURI;
  requestCreatedEvent.count = event.params.count;
  requestCreatedEvent.actionsHash = event.params.actionsHash;
  requestCreatedEvent.blockNumber = event.block.number;
  requestCreatedEvent.blockTimestamp = event.block.timestamp;
  requestCreatedEvent.transactionHash = event.transaction.hash;
  requestCreatedEvent.save();
}

function saveRequestFromCreatedEvent(
  event: RequestCreatedContractEvent
): void {
  const request = loadOrCreateRequest(event.params.requestId);

  request.disputeId = event.params.disputeID;
  request.requester = event.params.requester;
  request.evidenceURI = event.params.evidenceURI;
  request.count = event.params.count;
  request.actionsHash = event.params.actionsHash;
  request.status = REQUEST_PENDING;
  request.createdAt = event.block.timestamp;
  request.createdBlock = event.block.number;
  request.createdTransaction = event.transaction.hash;
  request.save();
}

export function handleRequestCreated(event: RequestCreatedContractEvent): void {
  const eventId = getEventId(event.transaction.hash, event.logIndex);

  saveRequestCreatedEvent(event, eventId);
  saveRequestFromCreatedEvent(event);
}

export function handleRequestConsumed(event: RequestConsumedContractEvent): void {
  const eventId = getEventId(event.transaction.hash, event.logIndex);
  const requestConsumedEvent = new RequestConsumedEvent(eventId);

  requestConsumedEvent.requestId = event.params.requestId;
  requestConsumedEvent.blockNumber = event.block.number;
  requestConsumedEvent.blockTimestamp = event.block.timestamp;
  requestConsumedEvent.transactionHash = event.transaction.hash;
  requestConsumedEvent.save();

  const request = loadOrCreateRequest(event.params.requestId);
  request.status = REQUEST_EXECUTED;
  request.consumedAt = event.block.timestamp;
  request.consumedBlock = event.block.number;
  request.consumedTransaction = event.transaction.hash;
  request.save();
}

export function handleRuling(event: RulingContractEvent): void {
  const eventId = getEventId(event.transaction.hash, event.logIndex);
  const rulingEvent = new RulingEvent(eventId);

  rulingEvent.arbitrator = event.params._arbitrator;
  rulingEvent.disputeId = event.params._disputeID;
  rulingEvent.ruling = toRulingType(event.params._ruling);
  rulingEvent.blockNumber = event.block.number;
  rulingEvent.blockTimestamp = event.block.timestamp;
  rulingEvent.transactionHash = event.transaction.hash;
  rulingEvent.save();
}

export function handleDisputeRequest(event: DisputeRequestContractEvent): void {
  const eventId = getEventId(event.transaction.hash, event.logIndex);
  const disputeRequestEvent = new DisputeRequestEvent(eventId);

  disputeRequestEvent.arbitrator = event.params._arbitrator;
  disputeRequestEvent.arbitratorDisputeId = event.params._arbitratorDisputeID;
  disputeRequestEvent.templateId = event.params._templateId;
  disputeRequestEvent.blockNumber = event.block.number;
  disputeRequestEvent.blockTimestamp = event.block.timestamp;
  disputeRequestEvent.transactionHash = event.transaction.hash;
  disputeRequestEvent.save();
}
