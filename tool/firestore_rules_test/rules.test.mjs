// Firestore security rules against the local emulator, with two clients of one UID.
// Run from the repository root:
//   npx firebase-tools emulators:exec --only firestore --project demo-caesar "node --test tool/firestore_rules_test/rules.test.mjs"
// Uses only Node built-ins: the emulator REST API and unsigned ID tokens, which the emulator accepts.
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { before, beforeEach, describe, test } from 'node:test';

const host = process.env.FIRESTORE_EMULATOR_HOST ?? '127.0.0.1:8080';
const project = process.env.GCLOUD_PROJECT?.startsWith('demo-') ? process.env.GCLOUD_PROJECT : 'demo-caesar';
const root = `http://${host}/v1/projects/${project}/databases/(default)/documents`;
const hour = 3600 * 1000;
const day = 24 * hour;

function idToken(uid) {
  const encode = (value) => Buffer.from(JSON.stringify(value)).toString('base64url');
  const now = Math.floor(Date.now() / 1000);
  return `${encode({ alg: 'none', typ: 'JWT' })}.${encode({
    iss: `https://securetoken.google.com/${project}`,
    aud: project,
    iat: now,
    exp: now + 3600,
    auth_time: now,
    sub: uid,
    user_id: uid,
    firebase: { sign_in_provider: 'google.com', identities: {} },
  })}.`;
}

/** A device: its token stays valid after the account is deleted elsewhere, as a real ID token does for up to an hour. */
function client(uid) {
  const headers = { 'Content-Type': 'application/json' };
  if (uid === 'owner') headers.Authorization = 'Bearer owner';
  else if (uid) headers.Authorization = `Bearer ${idToken(uid)}`;
  const call = (method, url, body) =>
    fetch(url, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
  return {
    get: (path) => call('GET', `${root}/${path}`),
    delete: (path) => call('DELETE', `${root}/${path}`),
    /** set() / set(merge) as the SDK sends it; serverTimestamp fields become REQUEST_TIME transforms. */
    set: (path, data, { serverTimestamps = [], merge = false } = {}) =>
      call('POST', `${root}:commit`, {
        writes: [
          {
            update: { name: `projects/${project}/databases/(default)/documents/${path}`, fields: fields(data) },
            ...(merge ? { updateMask: { fieldPaths: Object.keys(data) } } : {}),
            updateTransforms: serverTimestamps.map((fieldPath) => ({ fieldPath, setToServerValue: 'REQUEST_TIME' })),
          },
        ],
      }),
    update: (path, data) =>
      call('POST', `${root}:commit`, {
        writes: [
          {
            update: { name: `projects/${project}/databases/(default)/documents/${path}`, fields: fields(data) },
            updateMask: { fieldPaths: Object.keys(data) },
            currentDocument: { exists: true },
          },
        ],
      }),
  };
}

function value(v) {
  if (v === null) return { nullValue: null };
  if (v instanceof Date) return { timestampValue: v.toISOString() };
  if (typeof v === 'string') return { stringValue: v };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (Number.isInteger(v)) return { integerValue: String(v) };
  return { doubleValue: v };
}

function fields(data) {
  return Object.fromEntries(Object.entries(data).map(([key, v]) => [key, value(v)]));
}

async function allowed(pending) {
  const response = await pending;
  assert.ok(response.ok, `expected success, got ${response.status}: ${await response.text()}`);
}

async function denied(pending) {
  const response = await pending;
  assert.equal(response.status, 403, `expected permission denied, got ${response.status}: ${await response.text()}`);
}

const admin = client('owner');
const deviceA = client('u1');
const deviceB = client('u1');
const otherUser = client('u2');
const signedOut = client(null);

const today = new Date();
const dayBoard = `d${today.toISOString().slice(0, 10)}_hard`;

const session = (id) => ({ id, puzzleDate: '2026-12-13', configId: 'c', status: 1, updatedAt: 1, clientUpdatedAt: 1 });
const profile = () => ({
  nickname: 'Swift Fox',
  nicknameSource: 'generated',
  colorIndex: 1,
  updatedAt: new Date(),
  schemaVersion: 1,
  bestStreakMedium: 0,
  currentStreakMedium: 0,
  bestStreakHard: 1,
  currentStreakHard: 1,
});
const entry = (uid) => ({
  uid,
  nickname: 'Swift Fox',
  colorIndex: 1,
  timeMs: 60000,
  extra: 0,
  reachedAt: new Date(),
  expireAt: new Date(Date.now() + 30 * day),
});
const deletionRecord = (lifetime = day) => ({ expireAt: new Date(Date.now() + lifetime) });

/** What the app writes on sign-in in `_ensureUserDoc`. */
const ensureUserDoc = (device, uid) =>
  device.set(`users/${uid}`, { uid, isAnonymous: false }, { merge: true, serverTimestamps: ['createdAt', 'updatedAt'] });

async function seedAccount(uid) {
  await allowed(admin.set(`users/${uid}`, { uid }));
  await allowed(admin.set(`users/${uid}/sessions/s1`, session('s1')));
  await allowed(admin.set(`users/${uid}/configs/c1`, { id: 'c1', configJson: '[]', updatedAt: 1 }));
  await allowed(admin.set(`publicUsers/${uid}`, profile()));
  await allowed(admin.set(`leaderboards/${dayBoard}/entries/${uid}`, entry(uid)));
}

before(async () => {
  const rules = await readFile(new URL('../../firestore.rules', import.meta.url), 'utf8');
  const response = await fetch(`http://${host}/emulator/v1/projects/${project}:securityRules`, {
    method: 'PUT',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ rules: { files: [{ name: 'firestore.rules', content: rules }] } }),
  });
  assert.ok(response.ok, `rules not loaded: ${await response.text()}`);
});

beforeEach(async () => {
  const response = await fetch(`http://${host}/emulator/v1/projects/${project}/databases/(default)/documents`, {
    method: 'DELETE',
  });
  assert.ok(response.ok);
});

describe('an account without a deletion record', () => {
  test('first sign-in of a new UID creates its user document and data', async () => {
    await allowed(ensureUserDoc(otherUser, 'u2'));
    await allowed(otherUser.set('users/u2/sessions/s1', session('s1'), { serverTimestamps: ['serverUpdatedAt'] }));
    await allowed(otherUser.set('publicUsers/u2', profile()));
    await allowed(otherUser.set(`leaderboards/${dayBoard}/entries/u2`, entry('u2')));
  });

  test('both devices of a live account write as before', async () => {
    await seedAccount('u1');
    await allowed(ensureUserDoc(deviceA, 'u1'));
    await allowed(deviceB.set('users/u1/sessions/s2', session('s2')));
    await allowed(deviceB.update(`leaderboards/${dayBoard}/entries/u1`, { nickname: 'Calm Owl' }));
  });

  test('nobody writes into another account', async () => {
    await denied(otherUser.set('users/u1/sessions/s1', session('s1')));
  });
});

describe('deletion record', () => {
  test('only the owner creates it, with a bounded lifetime and nothing else', async () => {
    await denied(otherUser.set('accountDeletions/u1', deletionRecord()));
    await denied(signedOut.set('accountDeletions/u1', deletionRecord()));
    await denied(deviceA.set('accountDeletions/u1', { ...deletionRecord(), email: 'a@b.c' }));
    await denied(deviceA.set('accountDeletions/u1', deletionRecord(30 * 60 * 1000)));
    await denied(deviceA.set('accountDeletions/u1', deletionRecord(3 * day)));
    await allowed(deviceA.set('accountDeletions/u1', deletionRecord()));
  });

  test('is read by a signed-in player, not without a session, and never listed', async () => {
    await allowed(deviceA.set('accountDeletions/u1', deletionRecord()));
    await allowed(otherUser.get('accountDeletions/u1'));
    await denied(signedOut.get('accountDeletions/u1'));
    await denied(signedOut.get('accountDeletions'));
    await denied(otherUser.get('accountDeletions'));
  });

  test('a retry renews it, but nobody shortens or removes it', async () => {
    await allowed(deviceA.set('accountDeletions/u1', deletionRecord(day)));
    await allowed(deviceB.set('accountDeletions/u1', deletionRecord(day + hour)));
    await denied(deviceB.set('accountDeletions/u1', deletionRecord(2 * hour)));
    await denied(deviceA.delete('accountDeletions/u1'));
    await denied(otherUser.delete('accountDeletions/u1'));
  });
});

describe('a deletion in progress on device A', () => {
  beforeEach(async () => {
    await seedAccount('u1');
    await allowed(deviceA.set('accountDeletions/u1', deletionRecord()));
  });

  test('device B with a still valid token cannot create anything', async () => {
    await denied(deviceB.set('users/u1/sessions/s2', session('s2'), { serverTimestamps: ['serverUpdatedAt'] }));
    await denied(deviceB.set('users/u1/assists/a1', { assistedAt: 1 }));
    await denied(otherUser.set('users/u1/sessions/s3', session('s3')));
  });

  test("device B's updates of documents not yet deleted are erased by the cleanup", async () => {
    await allowed(deviceB.set('users/u1/sessions/s1', session('s1'), { merge: true }));
    await allowed(deviceB.update(`leaderboards/${dayBoard}/entries/u1`, { nickname: 'Calm Owl' }));

    await allowed(deviceA.delete('users/u1/sessions/s1'));
    await allowed(deviceA.delete(`leaderboards/${dayBoard}/entries/u1`));

    assert.equal((await admin.get('users/u1/sessions/s1')).status, 404);
    assert.equal((await admin.get(`leaderboards/${dayBoard}/entries/u1`)).status, 404);
  });

  test('after the cleanup every write of device B is a create and is refused', async () => {
    for (const path of ['users/u1/sessions/s1', 'users/u1/configs/c1', `leaderboards/${dayBoard}/entries/u1`,
      'publicUsers/u1', 'users/u1']) {
      await allowed(deviceA.delete(path));
    }

    await denied(ensureUserDoc(deviceB, 'u1'));
    await denied(deviceB.set('users/u1/sessions/s1', session('s1'), { merge: true }));
    await denied(deviceB.set('users/u1/configs/c1', { id: 'c1', configJson: '[]', updatedAt: 2 }));
    await denied(deviceB.set('publicUsers/u1', profile()));
    await denied(deviceB.set(`leaderboards/${dayBoard}/entries/u1`, entry('u1')));
  });

  test("device B's queued offline writes are refused when they reach the server", async () => {
    const queued = [
      () => deviceB.set('users/u1/sessions/offline', session('offline'), { merge: true }),
      () => deviceB.set('users/u1/solvedSolutions/x', { puzzleDate: '2026-12-13', updatedAt: 2 }, { merge: true }),
      () => deviceB.set('users/u1/solutionCounts/2026-12-13__c', { totalSolutions: 3 }, { merge: true }),
    ];
    for (const write of queued) await denied(write());
  });

  test('the deleting device still reads and deletes everything', async () => {
    await allowed(deviceA.get('users/u1/sessions/s1'));
    await allowed(deviceA.delete('users/u1/sessions/s1'));
    await allowed(deviceA.delete('users/u1/configs/c1'));
    await allowed(deviceA.delete(`leaderboards/${dayBoard}/entries/u1`));
    await allowed(deviceA.delete('publicUsers/u1'));
    await allowed(deviceA.delete('users/u1'));
  });

  test('writes of device B interleaved with the cleanup leave nothing behind', async () => {
    const cleanup = [
      'users/u1/sessions/s1',
      'users/u1/configs/c1',
      `leaderboards/${dayBoard}/entries/u1`,
      'publicUsers/u1',
      'users/u1',
    ];
    const rewrites = [
      () => deviceB.set('users/u1/sessions/s1', session('s1')),
      () => deviceB.set('users/u1/configs/c1', { id: 'c1', configJson: '[]', updatedAt: 2 }),
      () => deviceB.set(`leaderboards/${dayBoard}/entries/u1`, entry('u1')),
      () => deviceB.set('publicUsers/u1', profile()),
      () => ensureUserDoc(deviceB, 'u1'),
    ];
    // Each rewrite lands as an update before its delete, or as a refused create after it.
    await Promise.all(cleanup.flatMap((path, index) => [allowed(deviceA.delete(path)), rewrites[index]()]));
    for (const path of cleanup) {
      assert.equal((await admin.get(path)).status, 404, `${path} was written back`);
    }
  });

  test('a retry after a failed cleanup can still delete and renew the record', async () => {
    await allowed(deviceA.delete('users/u1/sessions/s1'));
    await allowed(deviceA.set('accountDeletions/u1', deletionRecord(day + hour)));
    await allowed(deviceA.delete('users/u1/configs/c1'));
  });

  test('another account is not affected', async () => {
    await allowed(ensureUserDoc(otherUser, 'u2'));
    await allowed(otherUser.set('users/u2/sessions/s1', session('s1')));
  });
});

describe('an interrupted deletion', () => {
  test('stops blocking the still existing account once its record expires', async () => {
    await seedAccount('u1');
    await allowed(admin.set('accountDeletions/u1', { expireAt: new Date(Date.now() - hour) }));

    await allowed(ensureUserDoc(deviceB, 'u1'));
    await allowed(deviceB.set('users/u1/sessions/s2', session('s2')));
    await allowed(deviceB.set('publicUsers/u1', profile()));
  });

  test('can be finished later with a new record', async () => {
    await allowed(admin.set('accountDeletions/u1', { expireAt: new Date(Date.now() - hour) }));
    await allowed(deviceA.set('accountDeletions/u1', deletionRecord()));
    await denied(deviceB.set('users/u1/sessions/s2', session('s2')));
  });
});
