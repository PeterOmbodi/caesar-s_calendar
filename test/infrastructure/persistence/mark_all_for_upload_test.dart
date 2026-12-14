import 'package:caesar_puzzle/application/models/puzzle_session_data.dart';
import 'package:caesar_puzzle/application/models/puzzle_session_status.dart';
import 'package:caesar_puzzle/infrastructure/persistence/drift/app_database.dart';
import 'package:caesar_puzzle/infrastructure/persistence/drift/daos/puzzle_history_dao.dart';
import 'package:caesar_puzzle/infrastructure/persistence/puzzle_history_repository_impl.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_state.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late PuzzleHistoryRepositoryImpl repository;
  final date = DateTime(2026, 12, 13);
  final now = DateTime.now().millisecondsSinceEpoch;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = PuzzleHistoryRepositoryImpl(PuzzleHistoryDao(db));
  });

  tearDown(() => db.close());

  /// History synced to a previous account: clean rows with that account's remote ids.
  Future<void> syncedToPreviousAccount() async {
    final configId = await repository.upsertConfig(configJson: '[]');
    final sessionId = await repository.createSession(
      PuzzleSessionData(
        id: '',
        puzzleDate: date,
        configId: configId,
        difficulty: PuzzleSessionDifficulty.hard,
        status: PuzzleSessionStatus.solved,
        startedAt: now - 60000,
        firstMoveAt: now - 60000,
        lastResumedAt: null,
        activeElapsedMs: 1000,
        updatedAt: now,
        completedAt: now,
        moveIndex: 0,
        moveHistoryVersion: 1,
        pieces: const [],
        moveHistory: const [],
      ),
    );
    await repository.markSessionSolved(
      sessionId: sessionId,
      puzzleDate: date,
      configId: configId,
      solutionSignatures: const ['sig'],
      completedAt: date,
    );
    await repository.upsertSolutionCount(puzzleDate: date, configId: configId, totalSolutions: 3);
    await repository.markPuzzleAssisted(puzzleDate: date, configId: configId);

    final clean = Value(SyncState.clean.code);
    await db.update(db.puzzleConfigs).write(PuzzleConfigsCompanion(syncState: clean, remoteId: const Value('old')));
    await db.update(db.puzzleSessions).write(PuzzleSessionsCompanion(syncState: clean, remoteId: const Value('old')));
    await db
        .update(db.puzzleSolvedSolutions)
        .write(PuzzleSolvedSolutionsCompanion(syncState: clean, remoteId: const Value('old')));
    await db
        .update(db.puzzleSolutionCounts)
        .write(PuzzleSolutionCountsCompanion(syncState: clean, remoteId: const Value('old')));
    await db.update(db.puzzleAssists).write(PuzzleAssistsCompanion(syncState: clean, remoteId: const Value('old')));
  }

  test('queues every kept row for upload and drops the remote ids of the previous account', () async {
    await syncedToPreviousAccount();

    await repository.markAllLocalDataForUpload();

    final rows = [
      for (final row in await db.select(db.puzzleConfigs).get()) (row.syncState, row.remoteId),
      for (final row in await db.select(db.puzzleSessions).get()) (row.syncState, row.remoteId),
      for (final row in await db.select(db.puzzleSolvedSolutions).get()) (row.syncState, row.remoteId),
      for (final row in await db.select(db.puzzleSolutionCounts).get()) (row.syncState, row.remoteId),
      for (final row in await db.select(db.puzzleAssists).get()) (row.syncState, row.remoteId),
    ];
    expect(rows, hasLength(5));
    expect(rows, everyElement((SyncState.dirty.code, null)));
  });

  test('keeps the history itself', () async {
    await syncedToPreviousAccount();

    await repository.markAllLocalDataForUpload();

    final configId = (await db.select(db.puzzleConfigs).getSingle()).id;
    expect(await repository.hasAnyLocalSessions(), isTrue);
    expect(await repository.isPuzzleAssisted(puzzleDate: date, configId: configId), isTrue);
  });
}
