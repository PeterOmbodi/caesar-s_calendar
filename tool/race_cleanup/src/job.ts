import {initializeApp, cert, deleteApp, type ServiceAccount} from 'firebase-admin/app';
import {getDatabase, type Database} from 'firebase-admin/database';
import {CleanupError, withRetry} from './rooms';
import {cleanupStaleRooms} from './stale_rooms';

export {errorCode} from './rooms';

export type JobConfig = {dryRun: boolean; staleHours: number};
export type JobOptions = JobConfig & {sleep?: (ms: number) => Promise<void>; timeoutMs?: number};

/** One scheduled/manual run of the inactive-room cleanup, with bounded retries. Throws when it fails. */
export async function runCleanupJob(db: Database, options: JobOptions): Promise<void> {
  const {dryRun, staleHours, sleep, timeoutMs} = options;
  await withRetry(
    () => cleanupStaleRooms(db, {dryRun, staleHours, ...(timeoutMs === undefined ? {} : {timeoutMs})}),
    sleep ? {sleep} : {},
  );
  console.info('race_cleanup_job_completed', {dryRun});
}

type Env = Record<string, string | undefined>;

export function parseConfig(env: Env): JobConfig & {serviceAccount: ServiceAccount; databaseURL: string} {
  if (!env.FIREBASE_SERVICE_ACCOUNT) throw new CleanupError('invalid-config', 'FIREBASE_SERVICE_ACCOUNT is not set');
  let serviceAccount: ServiceAccount;
  try {
    serviceAccount = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT) as ServiceAccount;
  } catch {
    // Never echo the secret or the parser's excerpt of it.
    throw new CleanupError('invalid-config', 'FIREBASE_SERVICE_ACCOUNT is not valid JSON');
  }
  if (!env.FIREBASE_DATABASE_URL) throw new CleanupError('invalid-config', 'FIREBASE_DATABASE_URL is not set');
  const dryRunValue = env.DRY_RUN ?? '';
  if (!['', 'true', 'false'].includes(dryRunValue)) throw new CleanupError('invalid-config', 'DRY_RUN must be true or false');
  const staleHours = Number(env.STALE_HOURS || 24);
  if (!Number.isFinite(staleHours) || staleHours <= 0) throw new CleanupError('invalid-config', 'Invalid STALE_HOURS');
  return {serviceAccount, databaseURL: env.FIREBASE_DATABASE_URL, dryRun: dryRunValue === 'true', staleHours};
}

export async function main(env: Env = process.env): Promise<void> {
  const config = parseConfig(env);
  const app = initializeApp({credential: cert(config.serviceAccount), databaseURL: config.databaseURL});
  try {
    await runCleanupJob(getDatabase(app), config);
  } finally {
    await deleteApp(app);
  }
}
