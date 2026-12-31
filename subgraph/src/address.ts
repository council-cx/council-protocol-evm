import { BigInt, Bytes, ethereum } from "@graphprotocol/graph-ts";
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

export class AddressStatusChange {
  status: string;
  requestId: BigInt | null;

  constructor(status: string, requestId: BigInt | null) {
    this.status = status;
    this.requestId = requestId;
  }
}

export function getEventId(transactionHash: Bytes, logIndex: BigInt): string {
  return transactionHash.toHexString() + "-" + logIndex.toString();
}

export function saveAddressState(
  event: ethereum.Event,
  addressId: Bytes,
  isBlacklisted: boolean
): void {
  const addressEntityId = addressId.toHexString();
  let address = Address.load(addressEntityId);

  if (address == null) {
    address = new Address(addressEntityId);
  }

  address.isBlacklisted = isBlacklisted;
  address.updatedAt = event.block.timestamp;
  address.updatedBlock = event.block.number;
  address.updatedTransaction = event.transaction.hash;
  address.save();
}

export function saveAddressStatusChange(
  event: ethereum.Event,
  addressId: Bytes,
  statusChange: AddressStatusChange
): void {
  const eventId = getEventId(event.transaction.hash, event.logIndex);
  const statusChangeEvent = new AddressStatusChangeEvent(eventId);
  statusChangeEvent.address = addressId;
  statusChangeEvent.status = statusChange.status;
  statusChangeEvent.requestId = statusChange.requestId;
  statusChangeEvent.blockNumber = event.block.number;
  statusChangeEvent.blockTimestamp = event.block.timestamp;
  statusChangeEvent.transactionHash = event.transaction.hash;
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
  const statusChange = new AddressStatusChange(
    ADDRESS_STATUS_REQUESTED_SKIP,
    event.params.requestId
  );

  saveAddressStatusChange(event, event.params.addr, statusChange);
}
