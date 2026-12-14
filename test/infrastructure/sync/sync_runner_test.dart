import 'dart:async';

import 'package:caesar_puzzle/infrastructure/achievements/public_profile_service.dart';
import 'package:caesar_puzzle/infrastructure/auth/account_session_monitor.dart';
import 'package:caesar_puzzle/infrastructure/auth/auth_service.dart';
import 'package:caesar_puzzle/infrastructure/auth/local_profile_store.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_runner.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_service.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_status_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/memory_value_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Auth auth;
  late _Sync sync;
  late _Profile publicProfile;
  late SyncStatusService status;
  late MemoryValueStore store;
  late _Session session;
  late SyncRunner runner;

  setUp(() async {
    auth = _Auth();
    sync = _Sync();
    publicProfile = _Profile();
    status = SyncStatusService();
    store = MemoryValueStore();
    session = _Session();
    runner = SyncRunner(auth, sync, publicProfile, status, LocalProfileStore(store), session);
    await LocalProfileStore(store).bind('u1');
  });

  tearDown(() async {
    await runner.dispose();
    await status.dispose();
  });

  test('start can register lifecycle handling without requesting sync', () async {
    final tracking = _TrackingSyncRunner();

    tracking.start(requestImmediateSync: false);

    expect(tracking.requestCount, 0);
    await tracking.dispose();
  });

  test('start requests sync by default', () async {
    final tracking = _TrackingSyncRunner();

    tracking.start();

    expect(tracking.requestCount, 1);
    await tracking.dispose();
  });

  test('a failed sync is retried and clears the error once it succeeds', () async {
    final delays = SyncRunner.retryDelays;
    addTearDown(() => SyncRunner.retryDelays = delays);
    SyncRunner.retryDelays = const [Duration(milliseconds: 5)];
    sync.failures = 1;

    runner.requestSync();
    await Future<void>.delayed(const Duration(milliseconds: 1));
    expect(status.state.lastError, isNotNull);

    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(sync.syncCount, 2);
    expect(status.state.lastError, isNull);
  });

  test('exclusive sync updates status after completing sync and profile publish', () async {
    await runner.pause();
    await runner.runExclusiveSync();

    expect(sync.syncCount, 1);
    expect(publicProfile.publishCount, 1);
    expect(status.state.isSyncing, isFalse);
    expect(status.state.lastSuccessAtMs, isNotNull);
  });

  test('an interrupted account deletion blocks sync and profile publishing', () async {
    auth.deletionPending = true;

    runner
      ..requestSync()
      ..publishProfileNow();
    await pumpEventQueue();
    await runner.pause();
    await runner.runExclusiveSync();

    expect(sync.syncCount, 0);
    expect(publicProfile.publishCount, 0);
  });

  group('local history of another account', () {
    test('history bound to no account is not uploaded on launch', () async {
      await LocalProfileStore(store).unbind('u1');

      runner.requestSync();
      await pumpEventQueue();
      await runner.pause();
      await runner.runExclusiveSync();

      expect(sync.syncCount, 0);
      expect(publicProfile.publishCount, 0);
    });

    test('history kept from a deleted account waits for the player even if the new account is bound', () async {
      await LocalProfileStore(store).retain('u0');

      runner.requestSync();
      await pumpEventQueue();

      expect(sync.syncCount, 0);
    });

    test('a binding of another account blocks the signed-in one', () async {
      await LocalProfileStore(store).bind('u2');

      runner.requestSync();
      await pumpEventQueue();

      expect(sync.syncCount, 0);
    });
  });

  group('session check', () {
    test('runs before writes', () async {
      runner.requestSync();
      await pumpEventQueue();

      expect(session.checks, ['u1']);
      expect(sync.syncCount, 1);
    });

    test('offline, the work waits for a retry instead of failing', () async {
      final delays = SyncRunner.retryDelays;
      addTearDown(() => SyncRunner.retryDelays = delays);
      // Long enough that the checks below run before the retry.
      SyncRunner.retryDelays = const [Duration(milliseconds: 200)];
      session.results = [const SessionUnverified()];

      runner.requestSync();
      await pumpEventQueue();
      expect(sync.syncCount, 0);
      expect(status.state.lastError, isNull, reason: 'offline play is not an error');

      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(sync.syncCount, 1);
    });

    for (final ended in [const SessionAccountDeleted('u1'), const SessionEnded('u1')]) {
      test('${ended.runtimeType} drops queued writes without retrying', () async {
        final delays = SyncRunner.retryDelays;
        addTearDown(() => SyncRunner.retryDelays = delays);
        SyncRunner.retryDelays = const [Duration(milliseconds: 5)];
        session.results = [ended];

        runner
          ..requestSync()
          ..publishProfileNow();
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(sync.syncCount, 0);
        expect(publicProfile.publishCount, 0);
      });
    }

    test('returning to the app checks the session again', () async {
      runner
        ..start(requestImmediateSync: false)
        ..requestSync();
      await pumpEventQueue();

      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(state);
      }
      await pumpEventQueue();

      expect(session.forced, [false, true]);
    });

    test('refused writes make the next run check the session again', () async {
      final delays = SyncRunner.retryDelays;
      addTearDown(() => SyncRunner.retryDelays = delays);
      SyncRunner.retryDelays = const [Duration(milliseconds: 5)];
      sync.error = FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied');

      runner.requestSync();
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(session.forced.take(2), [false, true]);
    });
  });

  test('a sign-out during sync stops before the next round for the old account', () async {
    sync.onSync = () {
      auth.user = null;
      runner.requestSync();
    };

    runner.requestSync();
    await pumpEventQueue();

    expect(sync.syncCount, 1);
  });
}

class _TrackingSyncRunner extends SyncRunner {
  _TrackingSyncRunner()
    : super(_Auth(), _Sync(), _Profile(), _FakeSyncStatusService(), LocalProfileStore(MemoryValueStore()), _Session());

  int requestCount = 0;

  @override
  void requestSync() {
    requestCount++;
  }
}

class _Auth implements AuthService {
  bool deletionPending = false;
  User? user = _FakeUser();

  @override
  Future<bool> isSyncBlockedByAccountDeletion() async => deletionPending;

  @override
  bool get isAvailable => true;

  @override
  User? get currentUser => user;

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUser implements User {
  @override
  String get uid => 'u1';

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _Session implements AccountSessionMonitor {
  List<SessionCheck> results = [];
  final checks = <String?>[];
  final forced = <bool>[];

  @override
  Future<SessionCheck> verify({final String? expectedUid, final bool force = false}) async {
    checks.add(expectedUid);
    forced.add(force);
    return results.isEmpty ? const SessionValid() : results.removeAt(0);
  }

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sync implements SyncService {
  int syncCount = 0;
  int failures = 0;
  Object? error;
  void Function()? onSync;

  @override
  Future<void> syncOnce() async {
    syncCount++;
    onSync?.call();
    if (error case final e?) throw e;
    if (failures > 0) {
      failures--;
      throw StateError('offline');
    }
  }

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _Profile implements PublicProfileService {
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
