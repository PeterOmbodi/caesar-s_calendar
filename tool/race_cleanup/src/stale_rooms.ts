import type {Database} from 'firebase-admin/database';
import {OPERATION_TIMEOUT_MS, readRooms, withTimeout, type Room} from './rooms';

const HOUR = 60 * 60 * 1000;
// A player can stay `online` if the server never fired onDisconnect, so very old rooms go regardless.
export const MAX_IDLE_MS = 7 * 24 * HOUR;

type Player = {online?: unknown; joinedAt?: unknown; lastSeen?: unknown; finishedAt?: unknown;
  gaveUpAt?: unknown; outAt?: unknown; board?: {at?: unknown}};

const players = (room: Room): Player[] => Object.values(room.players ?? {}) as Player[];

export function lastActivity(room: Room): number {
  const times: unknown[] = [room.createdAt, room.startAt, room.firstFinishAt];
  for (const p of players(room)) {
    times.push(p.joinedAt, p.lastSeen, p.finishedAt, p.gaveUpAt, p.outAt, p.board?.at);
  }
  return Math.max(0, ...times.filter((t): t is number => typeof t === 'number' && Number.isFinite(t)));
}

export function isStale(room: Room, now: number, staleMs: number): boolean {
  const idle = now - lastActivity(room);
  const anyOnline = players(room).some((p) => p.online === true);
  return idle > MAX_IDLE_MS || (!anyOnline && idle > staleMs);
}

/**
 * Deletes rooms that are inactive under the rules of [isStale]. Each deletion is a transaction that
 * rechecks the current room's identity (hostUid, createdAt) and inactivity, so a room that became active
 * or was replaced since the scan survives.
 */
export async function cleanupStaleRooms(
  db: Database,
  {dryRun = false, staleHours = 24, now = Date.now, timeoutMs = OPERATION_TIMEOUT_MS}:
    {dryRun?: boolean; staleHours?: number; now?: () => number; timeoutMs?: number} = {},
): Promise<void> {
  if (!Number.isFinite(staleHours) || staleHours <= 0) throw new Error('Invalid STALE_HOURS');
  const staleMs = staleHours * HOUR;
  const rooms = await readRooms(db, timeoutMs);
  let stale = 0;
  let deleted = 0;
  for (const [code, observed] of Object.entries(rooms)) {
    if (!isStale(observed, now(), staleMs)) continue;
    stale++;
    if (dryRun) continue;
    // Re-checked inside the transaction: the code may have been taken by a new room since the read.
    const result = await withTimeout(db.ref(`rooms/${code}`).transaction((room: Room | null) => {
      if (room === null) return null;
      if (room.hostUid !== observed.hostUid || room.createdAt !== observed.createdAt) return undefined;
      return isStale(room, now(), staleMs) ? null : undefined;
    }, undefined, false), 'room transaction', timeoutMs);
    if (result.committed && !result.snapshot.exists()) deleted++;
  }
  console.info('race_stale_scan', {rooms: Object.keys(rooms).length, stale, deleted, dryRun});
}
