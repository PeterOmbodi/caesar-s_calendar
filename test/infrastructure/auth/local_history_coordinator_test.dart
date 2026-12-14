import 'package:caesar_puzzle/application/models/puzzle_session_data.dart';
import 'package:caesar_puzzle/application/models/puzzle_session_status.dart';
import 'package:caesar_puzzle/application/puzzle_history_use_case.dart';
import 'package:caesar_puzzle/infrastructure/auth/deleted_account_notice.dart';
import 'package:caesar_puzzle/infrastructure/auth/local_history_coordinator.dart';
import 'package:caesar_puzzle/infrastructure/auth/local_profile_store.dart';
import 'package:caesar_puzzle/infrastructure/persistence/drift/app_database.dart';
import 'package:caesar_puzzle/infrastructure/persistence/drift/daos/puzzle_history_dao.dart';
import 'package:caesar_puzzle/infrastructure/persistence/puzzle_history_repository_impl.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_service.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/memory_value_store.dart';

const _bound = 'last_cloud_uid';
const _retained = 'retained_history_uid';

void main() {
  late AppDatabase db;
  late _Repository repository;
  late MemoryValueStore store;
  late LocalProfileStore profile;
  late DeletedAccountNotices notices;
  late LocalHistoryCoordinator coordinator;
  late String? signedInUid;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repository = _Repository(PuzzleHistoryDao(db));
    store = MemoryValueStore();
    profile = LocalProfileStore(store);
    notices = DeletedAccountNotices(store);
    coordinator = LocalHistoryCoordinator(repository, PuzzleHistoryUseCase(repository), _Sync(), profile, notices);
    signedInUid = 'u2';
  });

  tearDown(() => db.close());

  bool stillSignedIn(final String uid) => signedInUid == uid;

  /// Another tab signs in to [uid] and binds the profile to it.
  void otherTabSignsIn(final String uid) {
    signedInUid = uid;
    store.values[_bound] = uid;
  }

  Future<void> keptHistoryOf(final String uid) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final configId = await repository.upsertConfig(configJson: '[]');
    await repository.createSession(
      PuzzleSessionData(
        id: '',
        puzzleDate: DateTime(2026, 12, 14),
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
    await profile.retain(uid);
    await notices.open(uid);
  }

  group('discarding the kept history', () {
    test('clears the rows, the marker and the question', () async {
      await keptHistoryOf('u0');

      expect(await coordinator.discardKept(stillSignedIn: () => stillSignedIn('u2')), isTrue);

      expect(await repository.hasAnyLocalSessions(), isFalse);
      expect(store.values[_retained], isNull);
      expect(await notices.current(), isNull);
    });

    test('a switch during the clearing still finishes it and leaves the new binding', () async {
      await keptHistoryOf('u0');
      repository.onClear = () => otherTabSignsIn('u3');

      expect(await coordinator.discardKept(stillSignedIn: () => stillSignedIn('u2')), isFalse);

      expect(await repository.hasAnyLocalSessions(), isFalse);
      expect(store.values[_retained], isNull);
      expect(await notices.current(), isNull);
      expect(store.values[_bound], 'u3');
    });

    test('a switch before the clearing keeps the rows and the marker', () async {
      await keptHistoryOf('u0');
      otherTabSignsIn('u3');

      expect(await coordinator.discardKept(stillSignedIn: () => stillSignedIn('u2')), isFalse);

      expect(await repository.hasAnyLocalSessions(), isTrue);
      expect(store.values[_retained], 'u0');
      expect(store.values[_bound], 'u3');
    });

    test('a history kept for another account meanwhile keeps its marker', () async {
      await keptHistoryOf('u0');
      repository.onClear = () => store.values[_retained] = 'u9';

      await coordinator.discardKept(stillSignedIn: () => stillSignedIn('u2'));

      expect(store.values[_retained], 'u9');
    });

    test('without a kept history nothing is cleared', () async {
      await keptHistoryOf('u0');
      await profile.clearRetained();

      expect(await coordinator.discardKept(stillSignedIn: () => stillSignedIn('u2')), isFalse);

      expect(await repository.hasAnyLocalSessions(), isTrue);
    });
  });

  group('uploading the kept history', () {
    test('binds the account and releases the marker', () async {
      await keptHistoryOf('u0');

      expect(await coordinator.uploadKeptTo('u2', stillSignedIn: () => stillSignedIn('u2')), isTrue);

      expect(await repository.hasAnyLocalSessions(), isTrue);
      expect(store.values[_bound], 'u2');
      expect(store.values[_retained], isNull);
    });

    test('a switch during the upload keeps the rows and the marker', () async {
      await keptHistoryOf('u0');
      repository.onMarkForUpload = () => otherTabSignsIn('u3');

      expect(await coordinator.uploadKeptTo('u2', stillSignedIn: () => stillSignedIn('u2')), isFalse);

      expect(await repository.hasAnyLocalSessions(), isTrue);
      expect(store.values[_retained], 'u0');
      expect(store.values[_bound], 'u3');
    });
  });
}

class _Repository extends PuzzleHistoryRepositoryImpl {
  _Repository(super.dao);

  void Function()? onClear;
  void Function()? onMarkForUpload;

  @override
  Future<void> clearLocalData() {
    onClear?.call();
    return super.clearLocalData();
  }

  @override
  Future<void> markAllLocalDataForUpload() {
    onMarkForUpload?.call();
    return super.markAllLocalDataForUpload();
  }
}

class _Sync implements SyncService {
  @override
  Future<void> clearAllSyncCheckpoints() async {}

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}
