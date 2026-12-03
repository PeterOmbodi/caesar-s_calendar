// CLI of the "Clean up race rooms" workflow. Build first: npm ci --prefix tool/race_cleanup && npm run build --prefix tool/race_cleanup
// Env: FIREBASE_SERVICE_ACCOUNT (secret JSON), FIREBASE_DATABASE_URL, DRY_RUN=true|false, STALE_HOURS (default 24).
import {createRequire} from 'node:module';

const require = createRequire(import.meta.url);
const {main} = require('./race_cleanup/lib/job.js');
const {errorCode} = require('./race_cleanup/lib/runtime.js');

try {
  await main();
} catch (error) {
  console.error('race_cleanup_job_failed', {code: errorCode(error)});
  process.exitCode = 1;
}
