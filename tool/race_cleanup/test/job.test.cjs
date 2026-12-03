const {test} = require('node:test');
const assert = require('node:assert/strict');
const {execFile} = require('node:child_process');
const path = require('node:path');
const {runCleanupJob, parseConfig} = require('../lib/job.js');
const {Deadline} = require('../lib/runtime.js');
const {database, room} = require('./fake_database.cjs');

const sleep = async () => {};
const fresh = (r) => ({...r, createdAt: Date.now()});
const old = (r) => ({...r, createdAt: 1, players: Object.fromEntries(Object.keys(r.players).map((uid) => [uid, {online: false}]))});
const quiet = (fn) => async () => {
  const saved = [console.info, console.warn, console.error];
  const logs = [];
  console.info = console.warn = console.error = (...args) => logs.push(args);
  try {
    await fn(logs);
  } finally {
    [console.info, console.warn, console.error] = saved;
  }
};

test('job removes inactive rooms, keeps fresh ones and reports completion', quiet(async (logs) => {
  const db = database({AAAAA: fresh(room()), CCCCC: old(room('alive', {alive: {}}))});
  await runCleanupJob(db, {dryRun: false, staleHours: 24, sleep});
  assert.deepEqual(Object.keys(db.rooms), ['AAAAA']);
  assert.ok(logs.some(([event, data]) => event === 'race_stale_scan' && data.deleted === 1));
  assert.ok(logs.some(([event, data]) => event === 'race_cleanup_job_completed' && data.dryRun === false));
}));

test('a transient RTDB failure is retried and the run completes', quiet(async () => {
  const db = database({AAAAA: fresh(room()), CCCCC: old(room())});
  let failures = 1;
  const read = db.ref;
  db.ref = (p) => {
    if (p === 'rooms' && failures-- > 0) return {limitToFirst: () => ({get: async () => {throw Error('blip');}})};
    return read(p);
  };
  await runCleanupJob(db, {dryRun: false, staleHours: 24, sleep});
  assert.deepEqual(Object.keys(db.rooms), ['AAAAA']);
}));

test('persistent RTDB failure: three attempts, then the job fails without a completion log', quiet(async (logs) => {
  const db = database({AAAAA: room()});
  db.failRead = true;
  await assert.rejects(runCleanupJob(db, {dryRun: false, staleHours: 24, sleep}), /RTDB unavailable/);
  assert.equal(db.reads, 3);
  assert.equal(logs.filter(([event]) => event === 'race_cleanup_retry').length, 2);
  assert.ok(!logs.some(([event]) => event === 'race_cleanup_job_completed'));
}));

test('dry run job performs no writes', quiet(async () => {
  const db = database({AAAAA: fresh(room()), CCCCC: old(room())});
  const before = structuredClone(db.rooms);
  await runCleanupJob(db, {dryRun: true, staleHours: 24, sleep});
  assert.deepEqual(db.rooms, before);
  assert.equal(db.transactions, 0);
}));

test('pool limit fails the job at once, without retries or writes', quiet(async () => {
  const db = database(Object.fromEntries(Array.from({length: 501}, (_, i) => [String(i), old(room())])));
  await assert.rejects(runCleanupJob(db, {dryRun: false, staleHours: 24, sleep}), (e) => e.code === 'scan-limit-exceeded');
  assert.equal(db.reads, 1);
  assert.equal(db.transactions, 0);
  assert.equal(Object.keys(db.rooms).length, 501);
}));

test('a stalled RTDB call times out, is retried and fails the job instead of hanging', quiet(async (logs) => {
  const db = database({AAAAA: old(room())});
  const read = db.ref;
  db.ref = (p) => (p === 'rooms' ? {limitToFirst: () => ({get: () => new Promise(() => {})})} : read(p));
  await assert.rejects(runCleanupJob(db, {dryRun: false, staleHours: 24, sleep, deadline: new Deadline(60_000, {callTimeoutMs: 5})}), (e) => e.code === 'timeout');
  assert.equal(logs.filter(([event, data]) => event === 'race_cleanup_retry' && data.code === 'timeout').length, 2);
  assert.ok(db.rooms.AAAAA);
}));

test('a spent run budget fails the job without retries', quiet(async (logs) => {
  const db = database({AAAAA: old(room())});
  await assert.rejects(runCleanupJob(db, {dryRun: false, staleHours: 24, sleep, deadline: new Deadline(0)}),
    (e) => e.code === 'deadline-exceeded');
  assert.equal(db.reads, 0);
  assert.ok(!logs.some(([event]) => event === 'race_cleanup_retry'));
  assert.ok(db.rooms.AAAAA);
}));

test('config: strict DRY_RUN, STALE_HOURS and required secrets; secrets never echoed', () => {
  const base = {FIREBASE_SERVICE_ACCOUNT: '{"project_id":"p"}', FIREBASE_DATABASE_URL: 'https://p.firebaseio.com'};
  assert.equal(parseConfig(base).dryRun, false);
  assert.equal(parseConfig({...base, DRY_RUN: 'true'}).dryRun, true);
  assert.equal(parseConfig({...base, DRY_RUN: 'false'}).dryRun, false);
  assert.equal(parseConfig({...base, STALE_HOURS: '48'}).staleHours, 48);
  for (const env of [{...base, DRY_RUN: 'yes'}, {...base, STALE_HOURS: '-1'}, {...base, STALE_HOURS: 'x'},
    {FIREBASE_DATABASE_URL: base.FIREBASE_DATABASE_URL}, {FIREBASE_SERVICE_ACCOUNT: base.FIREBASE_SERVICE_ACCOUNT}]) {
    assert.throws(() => parseConfig(env), (e) => e.code === 'invalid-config');
  }
  assert.throws(() => parseConfig({...base, FIREBASE_SERVICE_ACCOUNT: 'SECRET-KEY-123'}),
    (e) => e.code === 'invalid-config' && !e.message.includes('SECRET'));
});

test('CLI exits nonzero with a code-only log on bad configuration', async () => {
  const cli = path.join(__dirname, '../../cleanup_rooms.mjs');
  const result = await new Promise((resolve) => execFile(process.execPath, [cli], {
    env: {PATH: process.env.PATH, FIREBASE_SERVICE_ACCOUNT: 'SECRET-KEY-123', FIREBASE_DATABASE_URL: 'https://p.firebaseio.com'},
  }, (error, stdout, stderr) => resolve({code: error?.code ?? 0, stdout, stderr})));
  assert.equal(result.code, 1);
  assert.match(result.stderr, /race_cleanup_job_failed/);
  assert.match(result.stderr, /invalid-config/);
  assert.doesNotMatch(result.stdout + result.stderr, /SECRET/);
});
