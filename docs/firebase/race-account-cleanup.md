# Task 3 — existing daily room cleanup

Simplified 2026-12-03 at the owner's request. This supersedes both the Functions design and the expanded Spark orphan sweep. Use the existing daily cleanup of inactive rooms. No Blaze, Functions, Auth user lookups, separate per-account room cleanup or new monitoring system.

## Scope and implementation status

Implemented locally on 2026-12-03; not committed, not merged, nothing run against production.

- `tool/race_cleanup/` keeps only the inactive-room cleanup: `src/rooms.ts` (bounded read, limits, per-call timeout, retries, error codes), `src/stale_rooms.ts` (rules and transactional deletion), `src/job.ts` (config, one run, nonzero exit on failure). The orphan stage, Admin Auth calls, the Auth-emulator suite and the daily check script were removed. Dependencies unchanged: pinned `firebase-admin` 13.6.0 (RTDB only), `typescript` 5.9.3.
- `tool/cleanup_rooms.mjs` is the CLI; `.github/workflows/cleanup-rooms.yml` installs/builds only `tool/race_cleanup`, keeps cron `17 3 * * *` and `workflow_dispatch` with dry run (dry runs are titled "… (dry run)"). `firebase.json` unchanged (the emulator test uses the default RTDB port 9000).
- The untracked `functions/` directory from the cancelled variant is not referenced and was left for the owner to remove (with its two `.gitignore` lines).
- Client: unchanged room-disappearance fixes in `RaceRoomCubit` (closed room stops progress timer and late writes). `accountDeleteMessage` unchanged.

The cleanup service account needs only the existing RTDB access. Never expose Admin credentials in the client, repository or logs.

## Existing retention rules to verify

- No online players and more than 24 hours since the last activity: eligible for deletion.
- More than seven days since the last activity: eligible even with a stuck online flag.
- Activity includes the room and player timestamps already used by `lastActivity`.
- These are **inactivity thresholds**. They are neither an absolute maximum room age nor a deadline measured from account deletion. Another player's activity can extend the room's lifetime.
- Remove the entire eligible room, including UID, nickname, device identifier, board and results. Recheck current activity and room identity inside a transaction; never delete an active/replaced room using an old snapshot.

Do not add Auth lookup, orphan-user scanning or a separate deletion queue. Existing client leave/close remains best effort; no new cross-room account cleanup is needed for this task.

## Schedule and errors

Retain `17 3 * * *` — 03:17 UTC daily — and manual `workflow_dispatch` with dry run. The scheduled workflow must be on the default branch and enabled. Preserve nonzero exit on errors and normal GitHub Actions failure notifications. Do not add a heartbeat service, a mandatory daily human SLA check or new paid infrastructure.

A job scheduled daily does not mean every room is removed within 24 hours. Eligibility depends on inactivity; actual deletion also depends on a successful run. Do not promise immediate room removal after deleting an account, or removal in the first scheduled pass after that deletion.

## Error behaviour

Every remote call is bounded to 30 s (the Admin RTDB client otherwise waits forever when unreachable); a run makes 3 attempts with 1 s / 2 s backoff (worst case ≈ 93 s, inside the 5-minute workflow timeout). Limits: 500 rooms / 8 MiB, overflow fails visibly without writes (`scan-limit-exceeded`). Logs: `race_stale_scan {rooms, stale, deleted, dryRun}`, `race_cleanup_job_completed {dryRun}`; on failure `race_cleanup_retry`, `race_cleanup_job_failed {code}` and exit 1. Logs carry codes and counts only.

## Minimal verification

Reuse the existing stale-cleanup tests. Check:

1. Active/fresh rooms survive.
2. Offline rooms idle for more than 24 hours are removed.
3. A stuck online flag does not preserve a room idle for more than seven days.
4. A room that becomes active or is replaced between scan and transaction survives.
5. Dry run writes nothing; errors are visible; rerun is safe.

Use local tests or a disposable RTDB emulator for deletion checks. Auth and Functions emulators are unnecessary for this task. Historical orphan/Functions test totals do not prove the simplified release path passed; run the affected stale/job tests after removing the orphan stage.

Local results 2026-12-03 (Linux VM, Node 22, dependencies from the owner's `npm ci`): `npm test --prefix tool/race_cleanup` — **23/23 passed**, strict TypeScript build clean. Covered: fresh/active rooms kept; offline > 24 h removed, 23 h kept; online flag defers, stuck online > 7 days removed; another player's recent activity keeps a month-old room; every activity timestamp counts; replaced or re-activated room survives the transaction; concurrently deleted room not recreated; dry run performs no transactions; failed write visible and rerun safe; pool limits; timeouts/retries; config and CLI exit code. A real Admin SDK run against an unreachable database failed with `timeout` after retries and exited 1. **Not run here:** the RTDB-emulator test `test/emulator.cjs` (no Firebase CLI) — run with `firebase emulators:exec --project demo-race-cleanup --only database 'npm run test:emulator --prefix tool/race_cleanup'`; Flutter tests/analyze (no FVM).

Before release, verify one successful non-dry run of the intended workflow on the default branch and inspect the summary. Do not run deletion against real data solely to satisfy this check without the owner's instruction. Manual recovery after a failure is the existing workflow dry run followed by a reviewed non-dry run after fixing the cause.

## UI and privacy policy

Describe race records as temporary room data removed with inactive rooms under the rules above. Do not claim that deleting the Auth account anonymizes remaining UID/nickname/device data; do not promise an account-triggered cleanup that no longer exists.

No policy change is needed: published sections 6 and 8 already say that started rooms are removed by the daily cleanup of inactive rooms and that race records go with the room, not with account deletion.

This is a simplified storage/cleanup approach, not a certification that all Apple account-deletion requirements are met. Task 2 (Auth/Firestore/local deletion and Apple token revocation) remains separate. The observed App Review rejection was 4.3(a); it did not request a new room-cleanup subsystem.
