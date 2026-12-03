# Race room cleanup

Race rooms live in Firebase Realtime Database (RTDB). The GitHub Actions workflow `Clean up race rooms` (`.github/workflows/cleanup-rooms.yml`) deletes inactive rooms. It runs on Firebase Spark with the Admin SDK and RTDB access only.

## Rules

A room is deleted when either holds:

- more than 24 hours since its last activity and no player is shown online;
- more than 7 days since its last activity, even if a player is still shown online (a stuck flag).

Activity is the latest of the room's `createdAt` (reset when a race starts), `startAt`, `firstFinishAt` and each player's `joinedAt`, `lastSeen`, `finishedAt`, `gaveUpAt`, `outAt`, `board.at`. These are inactivity thresholds, not a maximum room age: any player's activity postpones deletion. Deleting an account does not delete its race records; they go with the room.

The whole room is deleted, including every player's UID, nickname, device ID, board and results. Each deletion is a transaction that rechecks the current room: if it was replaced (different `hostUid` or `createdAt`) or became active since the scan, it is kept. A room deleted meanwhile is not recreated.

## Schedule and configuration

- Cron `17 3 * * *` (03:17 UTC daily) from the default branch; manual `workflow_dispatch` with **dry run** checked by default. Dry runs are titled "Clean up race rooms (dry run)". GitHub may delay or skip scheduled runs.
- Secret `FIREBASE_SERVICE_ACCOUNT` (service account JSON with RTDB read/write) and variable `FIREBASE_DATABASE_URL`. Credentials stay in GitHub secrets only.
- `STALE_HOURS` (default 24) changes the first threshold; `DRY_RUN=true` reports without writing.
- Code: `tool/race_cleanup/src` — `rooms.ts` (room model, limits, read), `stale_rooms.ts` (rules, deletion), `runtime.ts` (time limits, retries, error codes), `job.ts` (configuration, one run); CLI `tool/cleanup_rooms.mjs`.

## Limits and errors

- At most 500 rooms and 8 MiB per read. A larger pool fails the run without deleting anything.
- Each remote call is limited to 30 s, and the whole run to 4 minutes (the workflow stops at 5).
- Transient failures (network, call timeout) get up to 3 attempts. Pool limit, configuration errors and a spent run budget fail at once.
- A failed run logs `race_cleanup_job_failed {code}` and exits 1, so GitHub sends its usual failure notification. A successful run logs `race_stale_scan {rooms, stale, deleted, dryRun}` and `race_cleanup_job_completed {dryRun}`. Logs never contain UIDs or credentials.

## Local checks

From the repository root:

```sh
npm ci --prefix tool/race_cleanup && npm test --prefix tool/race_cleanup
firebase emulators:exec --project demo-race-cleanup --only database 'npm run test:emulator --prefix tool/race_cleanup'
```

The emulator test uses a throwaway key and the `demo-` project; it never touches production.

## Recovery

1. Open the failed run and read the `code` in `race_cleanup_job_failed`: `invalid-config` (secret/variable), `timeout` or a network code (RTDB unavailable), `deadline-exceeded` (run too slow), `scan-limit-exceeded` (pool larger than the limits), or a permission error.
2. Fix the cause. Do not raise limits without checking why the pool grew.
3. Actions → "Clean up race rooms" → Run workflow on the default branch with dry run, check the counts, then run again with dry run unchecked.

Missed runs need nothing special: the next successful run deletes every room that is inactive by then.
