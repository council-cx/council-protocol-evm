import {
  AddressBlacklisted as AddressBlacklistedEvent,
  AddressUnblacklisted as AddressUnblacklistedEvent,
  LeafInserted as LeafInsertedEvent,
  LeafRemoved as LeafRemovedEvent,
  RootUpdated as RootUpdatedContractEvent,
} from "../generated/Council/Council";
import {
  LeafUpdatedEvent,
  RootUpdatedEvent,
} from "../generated/schema";
import {
  AddressStatusChange,
  getEventId,
  saveAddressState,
  saveAddressStatusChange,
} from "./address";

const ADDRESS_STATUS_BLACKLISTED = "BLACKLISTED";
const ADDRESS_STATUS_UNBLACKLISTED = "UNBLACKLISTED";
const LEAF_UPDATE_INSERTED = "INSERTED";
const LEAF_UPDATE_REMOVED = "REMOVED";

export function handleAddressBlacklisted(event: AddressBlacklistedEvent): void {
  const statusChange = new AddressStatusChange(
    ADDRESS_STATUS_BLACKLISTED,
    null
  );

  saveAddressState(event, event.params.addr, true);
  saveAddressStatusChange(event, event.params.addr, statusChange);
}

export function handleAddressUnblacklisted(event: AddressUnblacklistedEvent): void {
  const statusChange = new AddressStatusChange(
    ADDRESS_STATUS_UNBLACKLISTED,
    null
  );

  saveAddressState(event, event.params.addr, false);
  saveAddressStatusChange(event, event.params.addr, statusChange);
}

export function handleRootUpdated(event: RootUpdatedContractEvent): void {
  const eventId = getEventId(event.transaction.hash, event.logIndex);
  const rootUpdatedEvent = new RootUpdatedEvent(eventId);

  rootUpdatedEvent.newRoot = event.params.newRoot;
  rootUpdatedEvent.oldRoot = event.params.oldRoot;
  rootUpdatedEvent.blockNumber = event.block.number;
  rootUpdatedEvent.blockTimestamp = event.block.timestamp;
  rootUpdatedEvent.transactionHash = event.transaction.hash;
  rootUpdatedEvent.save();
}

export function handleLeafInserted(event: LeafInsertedEvent): void {
  const eventId = getEventId(event.transaction.hash, event.logIndex);
  const leafUpdatedEvent = new LeafUpdatedEvent(eventId);

  leafUpdatedEvent.leafIndex = event.params.leafIndex;
  leafUpdatedEvent.newRoot = event.params.newRoot;
  leafUpdatedEvent.updateType = LEAF_UPDATE_INSERTED;
  leafUpdatedEvent.blockNumber = event.block.number;
  leafUpdatedEvent.blockTimestamp = event.block.timestamp;
  leafUpdatedEvent.transactionHash = event.transaction.hash;
  leafUpdatedEvent.save();
}

export function handleLeafRemoved(event: LeafRemovedEvent): void {
  const eventId = getEventId(event.transaction.hash, event.logIndex);
  const leafUpdatedEvent = new LeafUpdatedEvent(eventId);

  leafUpdatedEvent.leafIndex = event.params.leafIndex;
  leafUpdatedEvent.newRoot = event.params.newRoot;
  leafUpdatedEvent.updateType = LEAF_UPDATE_REMOVED;
  leafUpdatedEvent.blockNumber = event.block.number;
  leafUpdatedEvent.blockTimestamp = event.block.timestamp;
  leafUpdatedEvent.transactionHash = event.transaction.hash;
  leafUpdatedEvent.save();
}
