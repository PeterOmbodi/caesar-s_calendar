import 'package:caesar_puzzle/infrastructure/achievements/public_profile_service.dart';
import 'package:caesar_puzzle/infrastructure/auth/auth_service.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_runner.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_service.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_status_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('start can register lifecycle handling without requesting sync', () async {
    final runner = _TrackingSyncRunner();

    runner.start(requestImmediateSync: false);

    expect(runner.requestCount, 0);
    await runner.dispose();
  });

  test('start requests sync by default', () async {
    final runner = _TrackingSyncRunner();

    runner.start();

    expect(runner.requestCount, 1);
    await runner.dispose();
  });

  test('a failed sync is retried and clears the error once it succeeds', () async {
    final delays = SyncRunner.retryDelays;
    addTearDown(() => SyncRunner.retryDelays = delays);
    SyncRunner.retryDelays = const [Duration(milliseconds: 5)];
    final sync = _FakeSyncService()..failures = 1;
    final status = SyncStatusService();
    final runner = SyncRunner(_SignedInAuthService(), sync, _FakePublicProfileService(), status);

    runner.requestSync();
    await Future<void>.delayed(const Duration(milliseconds: 1));
    expect(status.state.lastError, isNotNull);

    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(sync.syncCount, 2);
    expect(status.state.lastError, isNull);
    await runner.dispose();
    await status.dispose();
  });

  test('exclusive sync updates status after completing sync and profile publish', () async {
    final sync = _FakeSyncService();
    final profile = _FakePublicProfileService();
    final status = SyncStatusService();
    final runner = SyncRunner(_FakeAuthService(), sync, profile, status);

    await runner.pause();
    await runner.runExclusiveSync();

    expect(sync.syncCount, 1);
    expect(profile.publishCount, 1);
    expect(status.state.isSyncing, isFalse);
    expect(status.state.lastSuccessAtMs, isNotNull);
    await runner.dispose();
    await status.dispose();
  });

  test('an interrupted account deletion blocks sync and profile publishing', () async {
    final sync = _FakeSyncService();
    final profile = _FakePublicProfileService();
    final status = SyncStatusService();
    final runner = SyncRunner(_SignedInAuthService()..deletionPending = true, sync, profile, status);

    runner
      ..requestSync()
      ..publishProfileNow();
    await pumpEventQueue();
    await runner.pause();
    await runner.runExclusiveSync();

    expect(sync.syncCount, 0);
    expect(profile.publishCount, 0);
    await runner.dispose();
    await status.dispose();
  });
}

class _TrackingSyncRunner extends SyncRunner {
  _TrackingSyncRunner()
    : super(_FakeAuthService(), _FakeSyncService(), _FakePublicProfileService(), _FakeSyncStatusService());

  int requestCount = 0;

  @override
  void requestSync() {
    requestCount++;
  }
}

class _FakeAuthService implements AuthService {
  @override
  Future<bool> isSyncBlockedByAccountDeletion() async => false;

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _SignedInAuthService implements AuthService {
  bool deletionPending = false;

  @override
  Future<bool> isSyncBlockedByAccountDeletion() async => deletionPending;

  @override
  bool get isAvailable => true;

  @override
  User? get currentUser => _FakeUser();

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUser implements User {
  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSyncService implements SyncService {
  int syncCount = 0;
  int failures = 0;

  @override
  Future<void> syncOnce() async {
    syncCount++;
    if (failures > 0) {
      failures--;
      throw StateError('offline');
    }
  }

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePublicProfileService implements PublicProfileService {
  int publishCount = 0;

  @override
  Future<void> publishNow() async {
    publishCount++;
  }

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSyncStatusService implements SyncStatusService {
  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}
