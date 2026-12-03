// Entry point of the scheduled GitHub Actions job `Clean up race rooms`: deletes inactive race rooms
// (Firebase Spark, RTDB only; no Cloud Functions, no Auth lookups).
// Build first: npm ci --prefix tool/race_cleanup && npm run build --prefix tool/race_cleanup
// Env: FIREBASE_SERVICE_ACCOUNT (secret JSON), FIREBASE_DATABASE_URL, DRY_RUN=true|false, STALE_HOURS (default 24).
import {createRequire} from 'node:module';

const require = createRequire(import.meta.url);
const {main, errorCode} = require('./race_cleanup/lib/job.js');

try {
  await main();
} catch (error) {
  console.error('race_cleanup_job_failed', {code: errorCode(error)});
  process.exitCode = 1;
}
