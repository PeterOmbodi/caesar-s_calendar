// Ends a run before the workflow's 5-minute `timeout-minutes`, so a slow run fails with its own log line.
export const RUN_BUDGET_MS = 4 * 60_000;
// The Admin RTDB client otherwise waits forever when the database is unreachable.
export const CALL_TIMEOUT_MS = 30_000;

/** Errors raised by the job itself carry a stable code for logs; messages never contain UIDs or secrets. */
export class CleanupError extends Error {
  constructor(readonly code: string, message: string, readonly retryable = true) {
    super(message);
    this.name = 'CleanupError';
  }
}

/** One time budget for a whole run, shared by its retries. */
export class Deadline {
  private readonly at: number;
  private readonly callTimeoutMs: number;
  private readonly now: () => number;

  constructor(budgetMs: number = RUN_BUDGET_MS,
    {callTimeoutMs = CALL_TIMEOUT_MS, now = Date.now}: {callTimeoutMs?: number; now?: () => number} = {}) {
    this.now = now;
    this.at = now() + budgetMs;
    this.callTimeoutMs = callTimeoutMs;
  }

  /** Bounds one remote call by the call timeout and by the time left in the run. */
  call<T>(promise: () => Promise<T>, what: string): Promise<T> {
    const left = this.at - this.now();
    if (left <= 0) throw new CleanupError('deadline-exceeded', `Run time budget exhausted before ${what}`, false);
    return withTimeout(promise(), what, Math.min(left, this.callTimeoutMs));
  }
}

/** Does not cancel the call: a late RTDB transaction still re-validates current data. */
export function withTimeout<T>(promise: Promise<T>, what: string, ms: number): Promise<T> {
  let timer: NodeJS.Timeout | undefined;
  const timeout = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new CleanupError('timeout', `${what} timed out`)), ms);
  });
  return Promise.race([promise, timeout]).finally(() => clearTimeout(timer));
}

/** Three attempts for transient failures; errors marked not retryable fail at once. */
export async function withRetry<T>(
  operation: () => Promise<T>,
  {sleep = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms))}:
    {sleep?: (ms: number) => Promise<void>} = {},
): Promise<T> {
  for (let attempt = 1; ; attempt++) {
    try {
      return await operation();
    } catch (error) {
      if (attempt >= 3 || (error instanceof CleanupError && !error.retryable)) throw error;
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
