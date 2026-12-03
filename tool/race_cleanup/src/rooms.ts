import type {Database} from 'firebase-admin/database';

// Deliberately bounded full scan for today's small, short-lived pool.
// A participation index must replace this before raising these limits.
export const MAX_ROOMS = 500;
export const MAX_SNAPSHOT_BYTES = 8 * 1024 * 1024;
// The Admin RTDB client waits forever for a connection; every remote call is bounded so that a
// stalled run fails, is retried and leaves a log line well inside the 5-minute workflow timeout.
// Worst case: 3 attempts x 30 s + 1 s + 2 s backoff.
export const OPERATION_TIMEOUT_MS = 30_000;

export type Room = {hostUid?: unknown; createdAt?: unknown; players?: Record<string, unknown>; [key: string]: unknown};
export type Rooms = Record<string, Room>;

/** Errors raised by the job itself carry a stable code for logs; messages never contain UIDs or secrets. */
export class CleanupError extends Error {
  constructor(readonly code: string, message: string) {
    super(message);
    this.name = 'CleanupError';
  }
}

/**
 * Rejects when [promise] takes longer than [ms]. The underlying call is not cancelled: a late RTDB
 * transaction still re-validates current data, so it can only finish the same cleanup.
 */
export function withTimeout<T>(promise: Promise<T>, what: string, ms: number = OPERATION_TIMEOUT_MS): Promise<T> {
  let timer: NodeJS.Timeout | undefined;
  const timeout = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new CleanupError('timeout', `${what} timed out`)), ms);
  });
  return Promise.race([promise, timeout]).finally(() => clearTimeout(timer));
}

export async function readRooms(db: Database, timeoutMs: number = OPERATION_TIMEOUT_MS): Promise<Rooms> {
  const snapshot = await withTimeout(db.ref('rooms').limitToFirst(MAX_ROOMS + 1).get(), 'rooms read', timeoutMs);
  const rooms = (snapshot.val() ?? {}) as Rooms;
  // The byte check runs after the read: it rejects an oversized pool, it does not cap the transfer.
  if (snapshot.numChildren() > MAX_ROOMS || Buffer.byteLength(JSON.stringify(rooms)) > MAX_SNAPSHOT_BYTES) {
    throw new CleanupError('scan-limit-exceeded',
      'Race cleanup scan limit exceeded; install a participation index before raising limits');
  }
  return rooms;
}

export async function withRetry<T>(
  operation: () => Promise<T>,
  {sleep = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms))}:
    {sleep?: (ms: number) => Promise<void>} = {},
): Promise<T> {
  for (let attempt = 1; ; attempt++) {
    try {
      return await operation();
    } catch (error) {
      if (attempt >= 3) throw error;
      console.warn('race_cleanup_retry', {attempt, code: errorCode(error)});
      await sleep(1000 * 2 ** (attempt - 1));
    }
  }
}

/** A loggable code: never the message, which may echo request data. */
export function errorCode(error: unknown): string {
  const code = (error as {code?: unknown})?.code;
  if (typeof code === 'string' && /^[\w./-]{1,64}$/.test(code)) return code;
  return error instanceof Error ? error.name : 'unknown';
}
