import {initializeApp, cert, deleteApp, type ServiceAccount} from 'firebase-admin/app';
import {getDatabase, type Database} from 'firebase-admin/database';
import {CleanupError, Deadline, withRetry} from './runtime';
import {cleanupStaleRooms} from './stale_rooms';

export type JobConfig = {dryRun: boolean; staleHours: number};
export type JobOptions = JobConfig & {sleep?: (ms: number) => Promise<void>; deadline?: Deadline};

/** One run of the inactive-room cleanup. Throws when it fails, so the CLI exits nonzero. */
export async function runCleanupJob(db: Database, options: JobOptions): Promise<void> {
  const {dryRun, staleHours, sleep, deadline = new Deadline()} = options;
  await withRetry(() => cleanupStaleRooms(db, {dryRun, staleHours, deadline}), sleep ? {sleep} : {});
  console.info('race_cleanup_job_completed', {dryRun});
}

type Env = Record<string, string | undefined>;

export function parseConfig(env: Env): JobConfig & {serviceAccount: ServiceAccount; databaseURL: string} {
  if (!env.FIREBASE_SERVICE_ACCOUNT) throw new CleanupError('invalid-config', 'FIREBASE_SERVICE_ACCOUNT is not set', false);
  let serviceAccount: ServiceAccount;
  try {
    serviceAccount = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT) as ServiceAccount;
  } catch {
    // Never echo the secret or the parser's excerpt of it.
    throw new CleanupError('invalid-config', 'FIREBASE_SERVICE_ACCOUNT is not valid JSON', false);
  }
  if (!env.FIREBASE_DATABASE_URL) throw new CleanupError('invalid-config', 'FIREBASE_DATABASE_URL is not set', false);
  const dryRunValue = env.DRY_RUN ?? '';
  if (!['', 'true', 'false'].includes(dryRunValue)) throw new CleanupError('invalid-config', 'DRY_RUN must be true or false', false);
  const staleHours = Number(env.STALE_HOURS || 24);
  if (!Number.isFinite(staleHours) || staleHours <= 0) throw new CleanupError('invalid-config', 'Invalid STALE_HOURS', false);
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
