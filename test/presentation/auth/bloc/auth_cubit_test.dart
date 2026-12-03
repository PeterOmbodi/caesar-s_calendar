import 'dart:async';

import 'package:caesar_puzzle/application/contracts/puzzle_history_repository.dart';
import 'package:caesar_puzzle/application/puzzle_history_use_case.dart';
import 'package:caesar_puzzle/infrastructure/auth/account_deletion.dart';
import 'package:caesar_puzzle/infrastructure/auth/auth_failure.dart';
import 'package:caesar_puzzle/infrastructure/auth/auth_service.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_runner.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_service.dart';
import 'package:caesar_puzzle/presentation/auth/bloc/auth_cubit.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late _Auth auth;
  late _Sync sync;
  late _Runner runner;
  late _History history;

  AuthCubit cubit() => AuthCubit(auth, history, sync, PuzzleHistoryUseCase(history), runner);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    auth = _Auth();
    sync = _Sync();
    runner = _Runner();
    history = _History();
  });

  test('a failed cloud-data check after sign-in signs out before any sync', () async {
    sync.hasCloudDataError = StateError('offline');
    final authCubit = cubit();
    await pumpEventQueue();

    await authCubit.signInWithGoogle();

    expect(auth.signOutCount, 1);
    expect(runner.exclusiveSyncs, 0);
    expect(authCubit.state.failure, isNotNull);
    expect((await SharedPreferences.getInstance()).getString('last_cloud_uid'), isNull);
    await authCubit.close();
  });

  test('sync stays paused while the player decides whether to replace local data', () async {
    sync.cloudData = true;
    final authCubit = cubit();
    await pumpEventQueue();

    await authCubit.signInWithGoogle();

    expect(authCubit.state.pendingCloudReplace, isNotNull);
    expect(runner.paused, isTrue);

    await authCubit.cancelCloudReplace();

    expect(runner.paused, isFalse);
    expect(runner.exclusiveSyncs, 0);
    await authCubit.close();
  });

  test('launch with the same account needs no cloud check, so offline it stays signed in', () async {
    SharedPreferences.setMockInitialValues({'last_cloud_uid': 'u1'});
    auth.user = _User();
    sync.hasCloudDataError = StateError('offline');

    final authCubit = cubit();
    await pumpEventQueue();

    expect(auth.signOutCount, 0);
    expect(runner.exclusiveSyncs, 1);
    expect(runner.paused, isFalse);
    await authCubit.close();
  });

  test('canceling the provider dialog during sign-in shows nothing', () async {
    auth.signInResult = const Left(AuthCanceledFailure());
    final authCubit = cubit();
    await pumpEventQueue();

    await authCubit.signInWithGoogle();

    expect(authCubit.state.failure, isNull);
    expect(authCubit.state.isLoading, isFalse);
    await authCubit.close();
  });

  group('account deletion', () {
    Future<AuthCubit> signedIn() async {
      SharedPreferences.setMockInitialValues({'last_cloud_uid': 'u1'});
      auth.user = _User();
      final authCubit = cubit();
      await pumpEventQueue();
      return authCubit;
    }

    test('canceling the identity check keeps the account, local data and no error', () async {
      final authCubit = await signedIn();
      auth.deleteErrors.add(const AuthCanceledFailure());

      await authCubit.deleteAccount();

      expect(authCubit.state.user, isNotNull);
      expect(authCubit.state.isLoading, isFalse);
      expect(authCubit.state.failure, isNull);
      expect(history.clearCount, 0);
      expect((await SharedPreferences.getInstance()).getString('last_cloud_uid'), 'u1');
      expect(runner.paused, isFalse);
      await authCubit.close();
    });

    for (final failure in [
      const AccountDeletionFailure(AccountDeletionStage.cloudCleanup),
      const AccountDeletionFailure(AccountDeletionStage.appleRevoke),
      const AccountDeletionFailure(AccountDeletionStage.authDeletion),
    ]) {
      test('a ${failure.stage.name} failure is shown and is not reported as a deletion', () async {
        final authCubit = await signedIn();
        auth.deleteErrors.add(failure);

        await authCubit.deleteAccount();

        expect(authCubit.state.user, isNotNull);
        expect(authCubit.state.isLoading, isFalse);
        expect(authCubit.state.failure, same(failure));
        expect(history.clearCount, 0);
        expect(auth.pending?.uid, 'u1', reason: 'sync stays blocked until deletion finishes');
        expect(auth.pending?.authDeleted, isFalse);
        await authCubit.close();
      });
    }

    test('deleting again after a failure finishes and clears the local profile', () async {
      final authCubit = await signedIn();
      auth.deleteErrors.add(const AccountDeletionFailure(AccountDeletionStage.appleRevoke));
      await authCubit.deleteAccount();

      await authCubit.deleteAccount();

      expect(auth.deleteCount, 2);
      expect(authCubit.state.user, isNull);
      expect(authCubit.state.failure, isNull);
      expect(history.clearCount, 1);
      expect(auth.pending, isNull);
      expect((await SharedPreferences.getInstance()).getString('last_cloud_uid'), isNull);
      await authCubit.close();
    });

    test('a local cleanup failure after the account is gone is reported, not hidden', () async {
      final authCubit = await signedIn();
      history.clearError = StateError('locked');

      await authCubit.deleteAccount();

      expect(
        authCubit.state.failure,
        isA<AccountDeletionFailure>().having((final f) => f.stage, 'stage', AccountDeletionStage.localCleanup),
      );
      expect(auth.pending?.authDeleted, isTrue, reason: 'the next launch retries the local cleanup');
      await authCubit.close();
    });

    test('launching after an interrupted deletion keeps sync off and asks to finish it', () async {
      SharedPreferences.setMockInitialValues({'last_cloud_uid': 'u1'});
      auth
        ..user = _User()
        ..pending = const AccountDeletionProgress(uid: 'u1');

      final authCubit = cubit();
      await pumpEventQueue();

      expect(authCubit.state.user, isNotNull);
      expect(authCubit.state.failure, isA<AccountDeletionIncompleteFailure>());
      expect(runner.exclusiveSyncs, 0);
      expect(history.clearCount, 0);
      await authCubit.close();
    });

    test('launching signed out after the Auth user was deleted clears the leftover local profile', () async {
      SharedPreferences.setMockInitialValues({'last_cloud_uid': 'u1'});
      auth.pending = const AccountDeletionProgress(uid: 'u1', authDeleted: true);

      final authCubit = cubit();
      await pumpEventQueue();

      expect(history.clearCount, 1);
      expect(auth.pending, isNull);
      expect((await SharedPreferences.getInstance()).getString('last_cloud_uid'), isNull);
      await authCubit.close();
    });

    test('signing out after a failed deletion keeps local history across a relaunch', () async {
      final authCubit = await signedIn();
      auth.deleteErrors.add(const AccountDeletionFailure(AccountDeletionStage.cloudCleanup));
      await authCubit.deleteAccount();
      await authCubit.signOut();
      await authCubit.close();

      final relaunched = cubit();
      await pumpEventQueue();

      expect(history.clearCount, 0);
      expect(auth.pending?.uid, 'u1', reason: 'the account still exists and its deletion is unfinished');
      expect((await SharedPreferences.getInstance()).getString('last_cloud_uid'), 'u1');
      expect(relaunched.state.failure, isNull);
      await relaunched.close();
    });

    test('when the Auth-deleted stage and local cleanup both fail, no relaunch cleanup is promised', () async {
      final authCubit = await signedIn();
      auth
        ..flowRecordsAuthDeleted = false
        ..markError = StateError('disk full');
      history.clearError = StateError('locked');

      await authCubit.deleteAccount();
      await authCubit.close();

      expect(
        authCubit.state.failure,
        isA<AccountDeletionFailure>()
            .having((final f) => f.stage, 'stage', AccountDeletionStage.localCleanup)
            .having((final f) => f.retriedOnLaunch, 'retriedOnLaunch', isFalse),
      );

      history.clearError = null;
      final relaunched = cubit();
      await pumpEventQueue();

      expect(history.clearCount, 0, reason: 'a deleted account cannot be told apart from a signed-out one');
      await relaunched.close();
    });

    test('a failed Auth-deleted stage is recorded again, so the next launch clears local data', () async {
      final authCubit = await signedIn();
      auth.flowRecordsAuthDeleted = false;
      history.clearError = StateError('locked');

      await authCubit.deleteAccount();
      await authCubit.close();

      expect(
        authCubit.state.failure,
        isA<AccountDeletionFailure>().having((final f) => f.retriedOnLaunch, 'retriedOnLaunch', isTrue),
      );
      expect(auth.pending?.authDeleted, isTrue);

      history.clearError = null;
      final relaunched = cubit();
      await pumpEventQueue();

      expect(history.clearCount, 1);
      expect(auth.pending, isNull);
      await relaunched.close();
    });

    test('signing in again to an account with an unfinished deletion asks to finish it', () async {
      SharedPreferences.setMockInitialValues({'last_cloud_uid': 'u1'});
      auth.pending = const AccountDeletionProgress(uid: 'u1');
      final authCubit = cubit();
      await pumpEventQueue();

      await authCubit.signInWithGoogle();

      expect(authCubit.state.failure, isA<AccountDeletionIncompleteFailure>());
      expect(history.clearCount, 0);
      await authCubit.close();
    });
  });
}

class _Auth implements AuthService {
  final _changes = StreamController<User?>.broadcast();
  User? user;
  int signOutCount = 0;

  @override
  bool get isAvailable => true;

  @override
  User? get currentUser => user;

  @override
  Stream<User?> userChanges() => _changes.stream;

  Either<AuthFailure, UserCredential>? signInResult;

  @override
  Future<Either<AuthFailure, UserCredential>> signInWithGoogle() async {
    if (signInResult case final result?) return result;
    user = _User();
    return Right(_Credential());
  }

  @override
  Future<void> signOut() async {
    signOutCount++;
    user = null;
  }

  /// The real recovery protocol over an in-memory marker.
  final marker = _MemoryMarker();
  late final _recovery = AccountDeletionRecovery(marker);
  bool flowRecordsAuthDeleted = true;
  final deleteErrors = <Object>[];
  int deleteCount = 0;

  AccountDeletionProgress? get pending => marker.progress;
  set pending(final AccountDeletionProgress? value) => marker.progress = value;
  set markError(final Object? error) => marker.markError = error;

  /// As in [AccountDeletionFlow], failures after reauthentication leave the marker set.
  @override
  Future<void> deleteCurrentAccount() async {
    deleteCount++;
    if (deleteErrors.isNotEmpty) {
      final error = deleteErrors.removeAt(0);
      if (error is! AuthCanceledFailure) pending = AccountDeletionProgress(uid: user!.uid);
      throw error;
    }
    pending = AccountDeletionProgress(uid: user!.uid, authDeleted: flowRecordsAuthDeleted);
    user = null;
  }

  @override
  Future<InterruptedAccountDeletion> interruptedAccountDeletion() => _recovery.onLaunch(user?.uid);

  @override
  Future<void> finishAccountDeletionLocally(final String uid, final Future<void> Function() resetLocalProfile) =>
      _recovery.finishLocally(uid, resetLocalProfile);

  @override
  Future<bool> isAccountDeletionPendingFor(final String uid) => _recovery.isPendingFor(uid);

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _User implements User {
  @override
  String get uid => 'u1';

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _Credential implements UserCredential {
  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _Sync implements SyncService {
  bool cloudData = false;
  Object? hasCloudDataError;

  @override
  Future<bool> hasCloudData(final String uid) async {
    if (hasCloudDataError case final error?) throw error;
    return cloudData;
  }

  @override
  Future<void> clearAllSyncCheckpoints() async {}

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _History implements PuzzleHistoryRepository {
  int clearCount = 0;
  Object? clearError;

  @override
  Future<bool> hasAnyLocalSessions() async => true;

  @override
  Future<void> clearLocalData() async {
    if (clearError case final error?) throw error;
    clearCount++;
  }

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _Runner implements SyncRunner {
  bool paused = false;
  int exclusiveSyncs = 0;

  @override
  Future<void> pause() async {
    paused = true;
  }

  @override
  void resume({final bool requestImmediateSync = true}) {
    paused = false;
  }

  @override
  Future<void> runExclusiveSync() async {
    exclusiveSyncs++;
  }

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _MemoryMarker implements AccountDeletionMarker {
  AccountDeletionProgress? progress;
  Object? markError;

  @override
  Future<AccountDeletionProgress?> read() async => progress;

  @override
  Future<void> start(final String uid) async {
    progress = AccountDeletionProgress(uid: uid);
  }

  @override
  Future<void> markAuthDeleted(final String uid) async {
    if (markError case final error?) throw error;
    progress = AccountDeletionProgress(uid: uid, authDeleted: true);
  }

  @override
  Future<void> clear() async {
    progress = null;
  }
}
