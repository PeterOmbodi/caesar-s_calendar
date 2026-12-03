const {test} = require('node:test');
const assert = require('node:assert/strict');
const {readRooms, MAX_ROOMS} = require('../lib/rooms.js');
const {withRetry, Deadline, CleanupError} = require('../lib/runtime.js');
const {cleanupStaleRooms, isStale, lastActivity} = require('../lib/stale_rooms.js');
const {database, room} = require('./fake_database.cjs');

const HOUR = 3600000;
const NOW = 1_000_000_000_000;
const now = () => NOW;
// A room whose only activity is `idleHours` ago; `online` sets every player's flag.
const idle = (idleHours, {online = false, host = 'host', guests = ['guest']} = {}) => {
  const at = NOW - idleHours * HOUR;
  return {hostUid: host, createdAt: at, status: 'playing', round: 1,
    players: Object.fromEntries([host, ...guests].map((uid) => [uid, {nickname: uid, joinedAt: at, online}]))};
};
const run = (db, options = {}) => cleanupStaleRooms(db, {now, ...options});

test('active and fresh rooms survive', async () => {
  const db = database({FRESH: idle(0), ONLIN: idle(2, {online: true}), YOUNG: idle(23)});
  await run(db);
  assert.deepEqual(Object.keys(db.rooms).sort(), ['FRESH', 'ONLIN', 'YOUNG']);
});

test('a room with nobody online is removed after more than 24 hours without activity', async () => {
  const db = database({OLDER: idle(25), YOUNG: idle(23)});
  await run(db);
  assert.deepEqual(Object.keys(db.rooms), ['YOUNG']);
});

test('an online flag defers removal, but a stuck online room goes after more than 7 days', async () => {
  const db = database({SIXDY: idle(6 * 24, {online: true}), EIGHT: idle(8 * 24, {online: true})});
  await run(db);
  assert.deepEqual(Object.keys(db.rooms), ['SIXDY']);
});

test("another player's activity postpones removal: thresholds measure inactivity, not room age", async () => {
  const old = idle(30 * 24);
  old.players.guest.lastSeen = NOW - 2 * HOUR; // the room is a month old, the guest was here 2 hours ago
  const db = database({AAAAA: old});
  await run(db);
  assert.ok(db.rooms.AAAAA);
});

test('every timestamp the clients write counts as activity', () => {
  for (const field of ['joinedAt', 'lastSeen', 'finishedAt', 'gaveUpAt', 'outAt']) {
    const r = idle(48);
    r.players.guest[field] = NOW - HOUR;
    assert.equal(lastActivity(r), NOW - HOUR, field);
    assert.equal(isStale(r, NOW, 24 * HOUR), false, field);
  }
  const board = idle(48);
  board.players.guest.board = {at: NOW - HOUR};
  assert.equal(isStale(board, NOW, 24 * HOUR), false);
  for (const field of ['startAt', 'firstFinishAt']) {
    assert.equal(isStale({...idle(48), [field]: NOW - HOUR}, NOW, 24 * HOUR), false, field);
  }
});

test('the whole room goes, including UIDs, nicknames, device IDs, boards and results', async () => {
  const r = idle(25);
  Object.assign(r.players.guest, {device: 'abc', board: {at: NOW - 25 * HOUR, pieces: {}}, durationMs: 1});
  const db = database({AAAAA: r});
  await run(db);
  assert.deepEqual(db.rooms, {});
});

test('stale cleanup preserves a concurrently reused code even when replacement is old', async () => {
  const db = database({AAAAA: room()});
  const replacement = {...room('newHost'), createdAt: 456};
  db.beforeTransaction = (db, code) => {db.rooms[code] = structuredClone(replacement);};
  await cleanupStaleRooms(db, {now: () => 1000000000});
  assert.deepEqual(db.rooms.AAAAA, replacement);
});

test('stale cleanup rechecks recent activity and deletes only expired rooms', async () => {
  const db = database({AAAAA: room(), BBBBB: room()});
  db.beforeTransaction = (db, code) => {
    if (code === 'AAAAA') db.rooms[code].players.host.lastSeen = 1000000000;
  };
  await cleanupStaleRooms(db, {now: () => 1000000000});
  assert.ok(db.rooms.AAAAA);
  assert.equal(db.rooms.BBBBB, undefined);
});

test('a room that comes back online between scan and transaction survives', async () => {
  const db = database({AAAAA: idle(25)});
  db.beforeTransaction = (db, code) => {db.rooms[code].players.guest.online = true;};
  await run(db);
  assert.ok(db.rooms.AAAAA);
});

test('a concurrently deleted room is not recreated', async () => {
  const db = database({AAAAA: idle(25)});
  db.beforeTransaction = (db, code) => {delete db.rooms[code];};
  await run(db);
  assert.deepEqual(db.rooms, {});
});

test('dry run writes nothing; online and fresh rooms are kept', async () => {
  const db = database({AAAAA: idle(25), BBBBB: idle(30, {online: true}), CCCCC: idle(0)});
  const before = structuredClone(db.rooms);
  await run(db, {dryRun: true});
  assert.equal(db.transactions, 0);
  assert.deepEqual(db.rooms, before);
  await run(db);
  assert.deepEqual(Object.keys(db.rooms).sort(), ['BBBBB', 'CCCCC']);
});

test('a failed write is visible and a repeat finishes safely without touching live rooms', async () => {
  const db = database({AAAAA: idle(25), BBBBB: idle(25), LIVE1: idle(1)});
  db.beforeTransaction = (db, code) => {db.failWrite = code === 'BBBBB';};
  await assert.rejects(run(db), /RTDB unavailable/);
  assert.deepEqual(Object.keys(db.rooms).sort(), ['BBBBB', 'LIVE1']);
  db.failWrite = false;
  db.beforeTransaction = null;
  await run(db);
  await run(db);
  assert.deepEqual(Object.keys(db.rooms), ['LIVE1']);
});

test('pool limits: exactly MAX_ROOMS passes; one more or too many bytes fails visibly before deleting', async () => {
  const many = (n) => Object.fromEntries(Array.from({length: n}, (_, i) => [String(i).padStart(5, 'A'), idle(25)]));
  const ok = database(many(MAX_ROOMS));
  await run(ok);
  assert.equal(Object.keys(ok.rooms).length, 0);

  const over = database(many(MAX_ROOMS + 1));
  await assert.rejects(run(over), (e) => e.code === 'scan-limit-exceeded');
  await assert.rejects(readRooms(over, new Deadline()), /limits/i);
  assert.equal(Object.keys(over.rooms).length, MAX_ROOMS + 1);
  assert.equal(over.transactions, 0);

  const big = database({AAAAA: {...idle(25), blob: 'x'.repeat(8 * 1024 * 1024)}});
  await assert.rejects(run(big), /limits/i);
  assert.equal(big.transactions, 0);
});

test('invalid STALE_HOURS is rejected before reading', async () => {
  const db = database({AAAAA: idle(25)});
  for (const staleHours of [0, -1, NaN]) await assert.rejects(run(db, {staleHours}), /STALE_HOURS/);
  assert.equal(db.reads, 0);
});

test('bounded retries recover transient failure and reject persistent failure', async () => {
  let attempts = 0;
  const delays = [];
  const sleep = async (ms) => {delays.push(ms);};
  assert.equal(await withRetry(async () => {if (++attempts < 3) throw Error('temporary'); return 'done';}, {sleep}), 'done');
  assert.equal(attempts, 3);
  assert.deepEqual(delays, [1000, 2000]);
  attempts = 0;
  await assert.rejects(withRetry(async () => {attempts++; throw Error('persistent');}, {sleep}), /persistent/);
  assert.equal(attempts, 3);
});

test('errors marked not retryable fail at once', async () => {
  let attempts = 0;
  await assert.rejects(withRetry(async () => {attempts++; throw new CleanupError('scan-limit-exceeded', 'x', false);},
    {sleep: async () => {}}), (e) => e.code === 'scan-limit-exceeded');
  assert.equal(attempts, 1);
});

test('the run budget stops further transactions once it is spent', async () => {
  let clock = 0;
  const deadline = new Deadline(100, {now: () => clock});
  const db = database({AAAAA: idle(25), BBBBB: idle(25), CCCCC: idle(25)});
  db.beforeTransaction = () => {clock += 60;};
  await assert.rejects(run(db, {deadline}), (e) => e.code === 'deadline-exceeded' && e.retryable === false);
  assert.deepEqual(Object.keys(db.rooms), ['CCCCC']);
});
