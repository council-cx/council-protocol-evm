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
  getEventId,
  saveAddressState,
  saveAddressStatusChange,
} from "./address";

const ADDRESS_STATUS_BLACKLISTED = "BLACKLISTED";
const ADDRESS_STATUS_UNBLACKLISTED = "UNBLACKLISTED";
const LEAF_UPDATE_INSERTED = "INSERTED";
const LEAF_UPDATE_REMOVED = "REMOVED";

export function handleAddressBlacklisted(event: AddressBlacklistedEvent): void {
  const eventId = getEventId(event.transaction.hash, event.logIndex);

  saveAddressState(
    event.params.addr,
    true,
    event.block.timestamp,
    event.block.number,
    event.transaction.hash
  );

  saveAddressStatusChange(
    eventId,
    event.params.addr,
    ADDRESS_STATUS_BLACKLISTED,
    null,
    event.block.number,
    event.block.timestamp,
    event.transaction.hash
  );
}

export function handleAddressUnblacklisted(event: AddressUnblacklistedEvent): void {
  const eventId = getEventId(event.transaction.hash, event.logIndex);

  saveAddressState(
    event.params.addr,
    false,
    event.block.timestamp,
    event.block.number,
    event.transaction.hash
  );

  saveAddressStatusChange(
    eventId,
    event.params.addr,
    ADDRESS_STATUS_UNBLACKLISTED,
    null,
    event.block.number,
    event.block.timestamp,
    event.transaction.hash
  );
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
