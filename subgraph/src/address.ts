import { BigInt, Bytes } from "@graphprotocol/graph-ts";
import {
  AddressRequested as AddressRequestedEvent,
  AddressSkipped as AddressSkippedEvent,
} from "../generated/Council/Council";
import {
  Address,
  AddressStatusChangeEvent,
  RequestActionEvent,
} from "../generated/schema";

const ACTION_NONE = 0;
const ACTION_ADD = 1;
const ACTION_REMOVE = 2;

const ACTION_TYPE_NONE = "NONE";
const ACTION_TYPE_ADD = "ADD";
const ACTION_TYPE_REMOVE = "REMOVE";
const ADDRESS_STATUS_REQUESTED_SKIP = "SKIPPED";

export function getEventId(transactionHash: Bytes, logIndex: BigInt): string {
  return transactionHash.toHexString() + "-" + logIndex.toString();
}

export function saveAddressState(
  addressId: Bytes,
  isBlacklisted: boolean,
  blockTimestamp: BigInt,
  blockNumber: BigInt,
  transactionHash: Bytes
): void {
  const addressEntityId = addressId.toHexString();
  let address = Address.load(addressEntityId);

  if (address == null) {
    address = new Address(addressEntityId);
  }

  address.isBlacklisted = isBlacklisted;
  address.updatedAt = blockTimestamp;
  address.updatedBlock = blockNumber;
  address.updatedTransaction = transactionHash;
  address.save();
}

export function saveAddressStatusChange(
  eventId: string,
  addressId: Bytes,
  status: string,
  requestId: BigInt | null,
  blockNumber: BigInt,
  blockTimestamp: BigInt,
  transactionHash: Bytes
): void {
  const statusChangeEvent = new AddressStatusChangeEvent(eventId);
  statusChangeEvent.address = addressId;
  statusChangeEvent.status = status;
  statusChangeEvent.requestId = requestId;
  statusChangeEvent.blockNumber = blockNumber;
  statusChangeEvent.blockTimestamp = blockTimestamp;
  statusChangeEvent.transactionHash = transactionHash;
  statusChangeEvent.save();
}

function toActionType(actionType: number): string {
  if (actionType == ACTION_NONE) {
    return ACTION_TYPE_NONE;
  }

  if (actionType == ACTION_ADD) {
    return ACTION_TYPE_ADD;
  }

  if (actionType == ACTION_REMOVE) {
    return ACTION_TYPE_REMOVE;
  }

  return ACTION_TYPE_NONE;
}

export function handleAddressRequested(event: AddressRequestedEvent): void {
  const eventId = getEventId(event.transaction.hash, event.logIndex);
  const requestActionEvent = new RequestActionEvent(eventId);

  requestActionEvent.requestId = event.params.requestId;
  requestActionEvent.address = event.params.addr;
  requestActionEvent.actionType = toActionType(event.params.actionType);
  requestActionEvent.blockNumber = event.block.number;
  requestActionEvent.blockTimestamp = event.block.timestamp;
  requestActionEvent.transactionHash = event.transaction.hash;
  requestActionEvent.save();
}

export function handleAddressSkipped(event: AddressSkippedEvent): void {
  const eventId = getEventId(event.transaction.hash, event.logIndex);

  saveAddressStatusChange(
    eventId,
    event.params.addr,
    ADDRESS_STATUS_REQUESTED_SKIP,
    event.params.requestId,
    event.block.number,
    event.block.timestamp,
    event.transaction.hash
  );
}
