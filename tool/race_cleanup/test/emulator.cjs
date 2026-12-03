// Inactive-room cleanup against a disposable RTDB emulator only (no Auth/Functions emulator).
// Run only through:
//   firebase emulators:exec --project demo-race-cleanup --only database 'npm run test:emulator --prefix tool/race_cleanup'
const {test, before, after, beforeEach} = require('node:test');
const assert = require('node:assert/strict');
const {execFile} = require('node:child_process');
const {generateKeyPairSync} = require('node:crypto');
const path = require('node:path');
const {initializeApp, deleteApp} = require('firebase-admin/app');
const {getDatabase} = require('firebase-admin/database');

const projectId = 'demo-race-cleanup';
if (!process.env.FIREBASE_DATABASE_EMULATOR_HOST) {
  throw Error(`Run only through firebase emulators:exec with the ${projectId} project`);
}
const databaseURL = `https://${projectId}.firebaseio.com`;
const cli = path.join(__dirname, '../../cleanup_rooms.mjs');
// Throwaway key in the real secret's format; the emulator never verifies it. Never use production credentials.
const {privateKey} = generateKeyPairSync('rsa', {modulusLength: 2048,
  privateKeyEncoding: {type: 'pkcs8', format: 'pem'}, publicKeyEncoding: {type: 'spki', format: 'pem'}});
const serviceAccount = JSON.stringify({type: 'service_account', project_id: projectId,
  client_email: `race-cleanup@${projectId}.iam.gserviceaccount.com`, private_key: privateKey});

/** The workflow's command in a fresh process, hence with a cold RTDB cache. */
const runCli = (env = {}) => new Promise((resolve) => execFile(process.execPath, [cli], {timeout: 60000, env: {
  PATH: process.env.PATH,
  FIREBASE_DATABASE_EMULATOR_HOST: process.env.FIREBASE_DATABASE_EMULATOR_HOST,
  FIREBASE_SERVICE_ACCOUNT: serviceAccount,
  FIREBASE_DATABASE_URL: databaseURL,
  ...env,
}}, (error, stdout, stderr) => resolve({code: error ? error.code : 0, stdout, stderr})));

const app = initializeApp({projectId, databaseURL,
  credential: {getAccessToken: async () => ({access_token: 'owner', expires_in: 3600})}}, 'test-setup');
const db = getDatabase(app);
before(() => db.ref('rooms').remove());
after(() => deleteApp(app));
beforeEach(() => db.ref('rooms').remove());

const HOUR = 3600000;
const idle = (hours, online = false) => {
  const at = Date.now() - hours * HOUR;
  return {hostUid: 'host', createdAt: at, status: 'playing', maxPlayers: 2, settings: {graceSec: 15, hints: 0}, round: 1,
    players: {host: {nickname: 'Host', colorIndex: 0, joinedAt: at, online, device: 'd1'},
      guest: {nickname: 'Guest', colorIndex: 1, joinedAt: at, online, device: 'd2'}}};
};
const rooms = async () => (await db.ref('rooms').get()).val() ?? {};

test('dry run writes nothing; a run removes only inactive rooms; a repeat is harmless', async () => {
  const kept = {FRESH: idle(1), ONLIN: idle(30, true), RECNT: {...idle(30 * 24), firstFinishAt: Date.now() - HOUR}};
  await db.ref('rooms').set({...kept, OFFLN: idle(25), STUCK: idle(8 * 24, true)});
  const before = await rooms();

  const dry = await runCli({DRY_RUN: 'true'});
  assert.equal(dry.code, 0, dry.stderr);
  assert.match(dry.stdout, /race_stale_scan[\s\S]*stale: 2[\s\S]*deleted: 0[\s\S]*dryRun: true/);
  assert.deepEqual(await rooms(), before);

  const real = await runCli({DRY_RUN: 'false'});
  assert.equal(real.code, 0, real.stderr);
  assert.match(real.stdout, /deleted: 2/);
  assert.match(real.stdout, /race_cleanup_job_completed \{ dryRun: false \}/);
  assert.deepEqual(Object.keys(await rooms()).sort(), Object.keys(kept).sort());
  assert.deepEqual(await rooms(), Object.fromEntries(Object.keys(kept).map((k) => [k, before[k]])));

  const repeat = await runCli();
  assert.equal(repeat.code, 0, repeat.stderr);
  assert.match(repeat.stdout, /stale: 0/);
});

test('pool limit: 501 rooms fail the run visibly and nothing is deleted', async () => {
  const pool = {};
  for (let i = 0; i < 501; i++) pool[`R${String(i).padStart(4, '0')}`] = idle(25);
  await db.ref('rooms').set(pool);
  const result = await runCli();
  assert.equal(result.code, 1);
  assert.match(result.stderr, /scan-limit-exceeded/);
  assert.equal(Object.keys(await rooms()).length, 501);
});
