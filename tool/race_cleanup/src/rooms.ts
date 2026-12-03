import type {Database} from 'firebase-admin/database';
import {CleanupError, type Deadline} from './runtime';

// Keep one run small and predictable; a larger pool fails visibly instead of being processed in part.
export const MAX_ROOMS = 500;
export const MAX_SNAPSHOT_BYTES = 8 * 1024 * 1024;

export type Room = {hostUid?: unknown; createdAt?: unknown; players?: Record<string, unknown>; [key: string]: unknown};
export type Rooms = Record<string, Room>;

export async function readRooms(db: Database, deadline: Deadline): Promise<Rooms> {
  const snapshot = await deadline.call(() => db.ref('rooms').limitToFirst(MAX_ROOMS + 1).get(), 'rooms read');
  const rooms = (snapshot.val() ?? {}) as Rooms;
  // Checked after the read: this rejects an oversized pool, it does not cap the transfer.
  if (snapshot.numChildren() > MAX_ROOMS || Buffer.byteLength(JSON.stringify(rooms)) > MAX_SNAPSHOT_BYTES) {
    throw new CleanupError('scan-limit-exceeded', 'Race room pool exceeds the cleanup limits', false);
  }
  return rooms;
}
