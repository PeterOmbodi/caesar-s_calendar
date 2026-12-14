import 'dart:async';

import 'package:caesar_puzzle/application/contracts/puzzle_history_repository.dart';
import 'package:caesar_puzzle/application/puzzle_history_use_case.dart';
import 'package:caesar_puzzle/infrastructure/auth/account_deletion.dart';
import 'package:caesar_puzzle/infrastructure/auth/account_session_monitor.dart';
import 'package:caesar_puzzle/infrastructure/auth/auth_failure.dart';
import 'package:caesar_puzzle/infrastructure/auth/auth_service.dart';
import 'package:caesar_puzzle/infrastructure/auth/deleted_account_notice.dart';
import 'package:caesar_puzzle/infrastructure/auth/deleted_account_notice_coordinator.dart';
import 'package:caesar_puzzle/infrastructure/auth/local_history_coordinator.dart';
import 'package:caesar_puzzle/infrastructure/auth/local_profile_store.dart';
import 'package:caesar_puzzle/infrastructure/auth/notice_leadership.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_runner.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_service.dart';
import 'package:caesar_puzzle/presentation/auth/bloc/auth_cubit.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/memory_value_store.dart';

const _bound = 'last_cloud_uid';
const _retained = 'retained_history_uid';

void main() {
  late _Auth auth;
  late _Sync sync;
  late _Runner runner;
  late _History history;
  late _Session session;
  late MemoryValueStore store;
  late NoticeLeadership leadership;

  /// One app instance, or one browser tab: all of them share the storage, the database and the lock.
  AuthCubit cubit() {
    final notices = DeletedAccountNotices(store);
    final localHistory = LocalHistoryCoordinator(
      history,
      PuzzleHistoryUseCase(history),
      sync,
      LocalProfileStore(store),
      notices,
    );
    return AuthCubit(
      auth,
      runner,
      session,
      localHistory,
      DeletedAccountNoticeCoordinator.withPollInterval(
        notices,
        leadership,
        localHistory,
        runner,
        const Duration(milliseconds: 5),
      ),
    );
  }

  setUp(() {
    store = MemoryValueStore();
    leadership = InProcessNoticeLeadership();
    auth = _Auth();
    sync = _Sync();
    runner = _Runner();
    history = _History();
    session = _Session();
  });

  tearDown(() => session.dispose());

  Future<AuthCubit> signedIn([final String uid = 'u1']) async {
    store.values[_bound] = uid;
    auth.user = _User(uid);
    final authCubit = cubit();
    await pumpEventQueue();
    return authCubit;
  }

  test('a failed cloud-data check after sign-in signs out before any sync', () async {
    sync.hasCloudDataError = StateError('offline');
    final authCubit = cubit();
    await pumpEventQueue();

    await authCubit.signInWithGoogle();

    expect(auth.signOutCount, 1);
    expect(runner.exclusiveSyncs, 0);
    expect(authCubit.state.failure, isNotNull);
    expect(store.values[_bound], isNull);
    await authCubit.close();
  });

  test('sync stays paused while the player decides whether to replace local data', () async {
    sync.cloudData = true;
    final authCubit = cubit();
    await pumpEventQueue();

    await authCubit.signInWithGoogle();

    expect(authCubit.state.cloudReplaceFor, isNotNull);
    expect(runner.paused, isTrue);

    await authCubit.cancelCloudReplace();

    expect(runner.paused, isFalse);
    expect(runner.exclusiveSyncs, 0);
    await authCubit.close();
  });

  test('launch with the same account needs no cloud check, so offline it stays signed in', () async {
    sync.hasCloudDataError = StateError('offline');

    final authCubit = await signedIn();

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

  test('switching to another live account replaces local data as before', () async {
    store.values[_bound] = 'u0';
    final authCubit = cubit();
    await pumpEventQueue();

    await authCubit.signInWithGoogle();

    expect(history.clearCount, 1);
    expect(store.values[_bound], 'u1');
    expect(authCubit.state.retainedFor, isNull);
    await authCubit.close();
  });

  group('account deletion on this device', () {
    test('canceling the identity check keeps the account, local data and no error', () async {
      final authCubit = await signedIn();
      auth.deleteErrors.add(const AuthCanceledFailure());

      await authCubit.deleteAccount();

      expect(authCubit.state.user, isNotNull);
      expect(authCubit.state.isLoading, isFalse);
      expect(authCubit.state.failure, isNull);
      expect(history.clearCount, 0);
      expect(store.values[_bound], 'u1');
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

        await authCubit.deleteAccount(deleteLocalHistory: true);

        expect(authCubit.state.user, isNotNull);
        expect(authCubit.state.isLoading, isFalse);
        expect(authCubit.state.failure, same(failure));
        expect(history.clearCount, 0);
        expect(auth.pending?.uid, 'u1', reason: 'sync stays blocked until deletion finishes');
        expect(auth.pending?.authDeleted, isFalse);
        expect(auth.pending?.deleteLocalHistory, isTrue, reason: 'the choice is recorded before any step');
        await authCubit.close();
      });
    }

    test('by default the history stays on the device, detached from the deleted account', () async {
      final authCubit = await signedIn();

      await authCubit.deleteAccount();

      expect(authCubit.state.user, isNull);
      expect(authCubit.state.failure, isNull);
      expect(history.clearCount, 0);
      expect(store.values[_bound], isNull);
      expect(store.values[_retained], 'u1');
      expect(sync.checkpointResets, 1);
      expect(auth.pending, isNull);
      await authCubit.close();
    });

    test('the checked option deletes the history too', () async {
      final authCubit = await signedIn();

      await authCubit.deleteAccount(deleteLocalHistory: true);

      expect(history.clearCount, 1);
      expect(store.values[_bound], isNull);
      expect(store.values[_retained], isNull);
      await authCubit.close();
    });

    test('deleting again after a failure finishes it with the new choice', () async {
      final authCubit = await signedIn();
      auth.deleteErrors.add(const AccountDeletionFailure(AccountDeletionStage.appleRevoke));
      await authCubit.deleteAccount(deleteLocalHistory: true);

      await authCubit.deleteAccount();

      expect(auth.deleteCount, 2);
      expect(authCubit.state.user, isNull);
      expect(history.clearCount, 0);
      expect(store.values[_retained], 'u1');
      await authCubit.close();
    });

    test('a token refresh after the identity check keeps the screen locked until the deletion ends', () async {
      final authCubit = await signedIn();
      bool? loadingAfterRefresh;
      auth.duringDelete = () async {
        auth.emitUser();
        await pumpEventQueue();
        loadingAfterRefresh = authCubit.state.isLoading;
      };

      await authCubit.deleteAccount();

      expect(loadingAfterRefresh, isTrue);
      expect(authCubit.state.isLoading, isFalse);
      await authCubit.close();
    });

    test('a dialog confirmed for an account that was replaced meanwhile deletes nothing', () async {
      final authCubit = await signedIn();

      await authCubit.deleteAccount(expectedUid: 'u0');

      expect(authCubit.state.failure, isA<AccountDeletionWrongUserFailure>());
      expect(authCubit.state.isLoading, isFalse);
      expect(authCubit.state.user?.uid, 'u1');
      expect(auth.pending, isNull);
      expect(history.clearCount, 0);
      await authCubit.close();
    });

    test('the deletion does not count as a lost session', () async {
      final authCubit = await signedIn();

      await authCubit.deleteAccount();
      await pumpEventQueue();

      expect(session.explained, isEmpty);
      await authCubit.close();
    });

    test('a local cleanup failure after the account is gone is reported, not hidden', () async {
      final authCubit = await signedIn();
      history.clearError = StateError('locked');

      await authCubit.deleteAccount(deleteLocalHistory: true);

      expect(
        authCubit.state.failure,
        isA<AccountDeletionFailure>().having((final f) => f.stage, 'stage', AccountDeletionStage.localCleanup),
      );
      expect(auth.pending?.authDeleted, isTrue, reason: 'the next launch retries the local cleanup');
      expect(auth.pending?.deleteLocalHistory, isTrue);
      await authCubit.close();
    });

    test('launching after an interrupted deletion keeps sync off and asks to finish it', () async {
      store.values[_bound] = 'u1';
      auth
        ..user = _User('u1')
        ..pending = const AccountDeletionProgress(uid: 'u1', deleteLocalHistory: true);

      final authCubit = cubit();
      await pumpEventQueue();

      expect(authCubit.state.user, isNotNull);
      expect(authCubit.state.failure, isA<AccountDeletionIncompleteFailure>());
      expect(runner.exclusiveSyncs, 0);
      expect(history.clearCount, 0);
      await authCubit.close();
    });

    test('a relaunch after the Auth user was deleted follows the recorded choice', () async {
      store.values[_bound] = 'u1';
      auth.pending = const AccountDeletionProgress(uid: 'u1', authDeleted: true, deleteLocalHistory: true);

      final authCubit = cubit();
      await pumpEventQueue();

      expect(history.clearCount, 1);
      expect(auth.pending, isNull);
      expect(store.values[_bound], isNull);
      await authCubit.close();
    });

    test('a marker of an earlier build without a choice keeps the history', () async {
      store.values[_bound] = 'u1';
      auth.pending = const AccountDeletionProgress(uid: 'u1', authDeleted: true);

      final authCubit = cubit();
      await pumpEventQueue();

      expect(history.clearCount, 0);
      expect(auth.pending, isNull);
      expect(store.values[_bound], isNull);
      expect(store.values[_retained], 'u1');
      await authCubit.close();
    });

    test('signing out after a failed deletion keeps local history across a relaunch', () async {
      final authCubit = await signedIn();
      auth.deleteErrors.add(const AccountDeletionFailure(AccountDeletionStage.cloudCleanup));
      await authCubit.deleteAccount(deleteLocalHistory: true);
      await authCubit.signOut();
      await authCubit.close();

      final relaunched = cubit();
      await pumpEventQueue();

      expect(history.clearCount, 0);
      expect(auth.pending?.uid, 'u1', reason: 'the account still exists and its deletion is unfinished');
      expect(store.values[_bound], 'u1');
      expect(relaunched.state.failure, isNull);
      await relaunched.close();
    });

    test('when the Auth-deleted stage and local cleanup both fail, no relaunch cleanup is promised', () async {
      final authCubit = await signedIn();
      auth
        ..flowRecordsAuthDeleted = false
        ..markError = StateError('disk full');
      history.clearError = StateError('locked');

      await authCubit.deleteAccount(deleteLocalHistory: true);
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

      await authCubit.deleteAccount(deleteLocalHistory: true);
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
      store.values[_bound] = 'u1';
      auth.pending = const AccountDeletionProgress(uid: 'u1');
      final authCubit = cubit();
      await pumpEventQueue();

      await authCubit.signInWithGoogle();

      expect(authCubit.state.failure, isA<AccountDeletionIncompleteFailure>());
      expect(history.clearCount, 0);
      await authCubit.close();
    });
  });

  group('history kept from a deleted account', () {
    Future<AuthCubit> signedOutWithKeptHistory() async {
      store.values[_retained] = 'u0';
      auth.signInUid = 'u2';
      final authCubit = cubit();
      await pumpEventQueue();
      return authCubit;
    }

    for (final cloudData in [false, true]) {
      test('is neither imported nor wiped on sign-in (cloud data: $cloudData)', () async {
        sync.cloudData = cloudData;
        final authCubit = await signedOutWithKeptHistory();

        await authCubit.signInWithApple();

        expect(authCubit.state.retainedFor, 'u2');
        expect(authCubit.state.cloudReplaceFor, isNull);
        expect(runner.exclusiveSyncs, 0);
        expect(runner.paused, isTrue);
        expect(history.clearCount, 0);
        expect(history.uploadMarks, 0);
        expect(store.values[_bound], isNull);
        await authCubit.close();
      });
    }

    test('is uploaded to the new account only after consent', () async {
      final authCubit = await signedOutWithKeptHistory();
      await authCubit.signInWithGoogle();

      await authCubit.uploadRetainedHistory();

      expect(history.uploadMarks, 1);
      expect(history.clearCount, 0);
      expect(store.values[_bound], 'u2');
      expect(store.values[_retained], isNull);
      expect(runner.exclusiveSyncs, 1);
      expect(runner.paused, isFalse);
      await authCubit.close();
    });

    test('can be deleted, then the new account continues normally', () async {
      final authCubit = await signedOutWithKeptHistory();
      await authCubit.signInWithGoogle();

      await authCubit.discardRetainedHistory();

      expect(history.clearCount, 1);
      expect(history.uploadMarks, 0);
      expect(store.values[_retained], isNull);
      expect(store.values[_bound], 'u2');
      expect(runner.exclusiveSyncs, 1);
      await authCubit.close();
    });

    for (final (name, answer) in [
      ('uploading', (final AuthCubit c) => c.uploadRetainedHistory()),
      ('deleting', (final AuthCubit c) => c.discardRetainedHistory()),
    ]) {
      test('$name after another account signed in meanwhile changes nothing and ends the loading', () async {
        final authCubit = await signedOutWithKeptHistory();
        await authCubit.signInWithGoogle();
        auth.user = _User('u3');

        await answer(authCubit);

        expect(authCubit.state.isLoading, isFalse);
        expect(history.clearCount, 0);
        expect(history.uploadMarks, 0);
        expect(store.values[_retained], 'u0');
        expect(runner.paused, isFalse);
        await authCubit.close();
      });
    }

    test('canceling signs out and keeps it', () async {
      final authCubit = await signedOutWithKeptHistory();
      await authCubit.signInWithGoogle();

      await authCubit.cancelRetainedHistory();

      expect(authCubit.state.user, isNull);
      expect(history.clearCount, 0);
      expect(store.values[_retained], 'u0');
      expect(runner.exclusiveSyncs, 0);
      await authCubit.close();
    });

    test('the question returns after the app was closed with it open', () async {
      store.values[_retained] = 'u0';
      auth.user = _User('u2');

      final authCubit = cubit();
      await pumpEventQueue();

      expect(authCubit.state.retainedFor, 'u2');
      expect(runner.exclusiveSyncs, 0);
      expect(history.clearCount, 0);
      await authCubit.close();
    });

    test('without any sessions left there is nothing to ask', () async {
      history.hasSessions = false;
      final authCubit = await signedOutWithKeptHistory();

      await authCubit.signInWithGoogle();

      expect(authCubit.state.retainedFor, isNull);
      expect(store.values[_retained], isNull);
      expect(runner.exclusiveSyncs, 1);
      await authCubit.close();
    });

    test('an account deleted while this device was off is recognized before switching', () async {
      store.values[_bound] = 'u0';
      auth
        ..deletionRecords.add('u0')
        ..signInUid = 'u2';
      final authCubit = cubit();
      await pumpEventQueue();

      await authCubit.signInWithGoogle();

      expect(history.clearCount, 0, reason: 'the old binding would otherwise wipe it');
      expect(authCubit.state.retainedFor, 'u2');
      expect(store.values[_retained], 'u0');
      await authCubit.close();
    });
  });

  group('account deleted on another device', () {
    test('ends the session and asks about the history, which stays until then', () async {
      final authCubit = await signedIn();

      session.end(const SessionAccountDeleted('u1'));
      await pumpEventQueue();

      expect(authCubit.state.user, isNull);
      expect(authCubit.state.deletedFor, 'u1');
      expect(auth.signOutCount, 1);
      expect(history.clearCount, 0);
      expect(store.values[_bound], isNull);
      expect(store.values[_retained], 'u1');
      expect(runner.paused, isFalse);
      await authCubit.close();
    });

    test('keeping the history closes the question', () async {
      final authCubit = await signedIn();
      session.end(const SessionAccountDeleted('u1'));
      await pumpEventQueue();

      await authCubit.keepDeletedAccountHistory();

      expect(authCubit.state.deletedFor, isNull);
      expect(history.clearCount, 0);
      expect(store.values[_retained], 'u1');
      expect(store.values, isNot(contains('deleted_account_notice')));
      await authCubit.close();
    });

    test('deleting the history clears only this profile', () async {
      final authCubit = await signedIn();
      session.end(const SessionAccountDeleted('u1'));
      await pumpEventQueue();

      await authCubit.deleteDeletedAccountHistory();

      expect(history.clearCount, 1);
      expect(store.values[_retained], isNull);
      expect(store.values, isNot(contains('deleted_account_notice')));
      await authCubit.close();
    });

    test('dismissing keeps everything and asks again on the next launch', () async {
      final authCubit = await signedIn();
      session.end(const SessionAccountDeleted('u1'));
      await pumpEventQueue();

      authCubit.postponeDeletedAccountDecision();
      await pumpEventQueue();
      await authCubit.close();
      await Future<void>.delayed(const Duration(milliseconds: 1));
      final relaunched = cubit();
      await pumpEventQueue();

      expect(history.clearCount, 0);
      expect(relaunched.state.deletedFor, 'u1');
      await relaunched.close();
    });

    test('a repeated event asks once', () async {
      final authCubit = await signedIn();
      final states = <AuthState>[];
      final sub = authCubit.stream.listen(states.add);

      session
        ..end(const SessionAccountDeleted('u1'))
        ..end(const SessionAccountDeleted('u1'));
      await pumpEventQueue();

      expect(auth.signOutCount, 1);
      expect(states.where((final s) => s.deletedFor == 'u1').length, greaterThanOrEqualTo(1));
      authCubit.postponeDeletedAccountDecision();
      session.end(const SessionAccountDeleted('u1'));
      await pumpEventQueue();
      expect(auth.signOutCount, 1);
      await sub.cancel();
      await authCubit.close();
    });

    test('a late answer about an old account leaves the new one alone', () async {
      final authCubit = await signedIn('u2');

      session.end(const SessionAccountDeleted('u1'));
      await pumpEventQueue();

      expect(authCubit.state.user?.uid, 'u2');
      expect(authCubit.state.deletedFor, isNull);
      expect(store.values[_bound], 'u2');
      await authCubit.close();
    });

    test('history handed to a new account meanwhile is not deleted by the old question', () async {
      final authCubit = await signedIn();
      session.end(const SessionAccountDeleted('u1'));
      await pumpEventQueue();
      final question = authCubit.state.deletedFor;
      authCubit.postponeDeletedAccountDecision();

      auth.signInUid = 'u2';
      await authCubit.signInWithGoogle();
      await authCubit.uploadRetainedHistory();
      expect(store.values[_bound], 'u2');

      final otherTab = DeletedAccountNotices(store);
      expect(await otherTab.decide(question!, LocalHistoryDecision.delete), isNull, reason: 'the question is closed');
      expect(history.clearCount, 0);
      await authCubit.close();
    });

    test('a deletion started in another tab of this browser asks nothing here', () async {
      final authCubit = await signedIn();
      auth.pending = const AccountDeletionProgress(uid: 'u1', authDeleted: true, deleteLocalHistory: false);
      auth.user = null;

      session.end(const SessionAccountDeleted('u1'));
      await pumpEventQueue();

      expect(authCubit.state.deletedFor, isNull);
      expect(authCubit.state.user, isNull);
      expect(history.clearCount, 0);
      await authCubit.close();
    });

    group('browser tabs', () {
      Future<List<AuthCubit>> twoTabs() async {
        store.values[_bound] = 'u1';
        auth.user = _User('u1');
        final tabs = [cubit(), cubit()];
        await pumpEventQueue();
        session.end(const SessionAccountDeleted('u1'));
        await pumpEventQueue();
        return tabs;
      }

      Iterable<AuthCubit> asking(final List<AuthCubit> tabs) =>
          tabs.where((final t) => !t.isClosed && t.state.deletedFor == 'u1');

      Future<void> closeAll(final List<AuthCubit> tabs) async {
        for (final tab in tabs) {
          if (!tab.isClosed) await tab.close();
        }
      }

      test('only one tab asks', () async {
        final tabs = await twoTabs();

        expect(asking(tabs), hasLength(1));
        await closeAll(tabs);
      });

      test('an answer in the asking tab settles the question for the other one', () async {
        final tabs = await twoTabs();

        await asking(tabs).single.keepDeletedAccountHistory();
        await pumpEventQueue();

        expect(asking(tabs), isEmpty);
        expect(store.values, isNot(contains('deleted_account_notice')));
        await closeAll(tabs);
      });

      test('the decision is applied once', () async {
        final tabs = await twoTabs();

        await asking(tabs).single.deleteDeletedAccountHistory();
        await pumpEventQueue();

        expect(history.clearCount, 1);
        expect(asking(tabs), isEmpty);
        await closeAll(tabs);
      });

      test('closing the asking tab hands the question to the other one', () async {
        final tabs = await twoTabs();
        final first = asking(tabs).single;

        await first.close();
        await pumpEventQueue();

        expect(asking(tabs).single, isNot(same(first)));
        await closeAll(tabs);
      });

      test('a decision stored by a tab closed before applying it is finished by the next turn', () async {
        final tabs = await twoTabs();
        final first = asking(tabs).single;

        await DeletedAccountNotices(store).decide('u1', LocalHistoryDecision.delete);
        await first.close();
        await pumpEventQueue();

        expect(history.clearCount, 1);
        expect(asking(tabs), isEmpty);
        expect(store.values, isNot(contains('deleted_account_notice')));
        await closeAll(tabs);
      });

      test('dismissing in one tab keeps the other quiet; the next launch asks', () async {
        final tabs = await twoTabs();

        asking(tabs).single.postponeDeletedAccountDecision();
        await pumpEventQueue();

        expect(asking(tabs), isEmpty);
        expect(history.clearCount, 0);
        await closeAll(tabs);

        await Future<void>.delayed(const Duration(milliseconds: 1));
        final relaunched = cubit();
        await pumpEventQueue();
        expect(relaunched.state.deletedFor, 'u1');
        await relaunched.close();
      });

      test('a sign-in that takes the history over closes the question in the asking tab', () async {
        final tabs = await twoTabs();

        await DeletedAccountNotices(store).close('u1');
        await Future<void>.delayed(const Duration(milliseconds: 30));

        expect(asking(tabs), isEmpty);
        await closeAll(tabs);
      });
    });
  });

  test('a sign-in question takes priority over the deletion notice, which returns after it', () async {
    final authCubit = await signedIn();
    session.end(const SessionAccountDeleted('u1'));
    await pumpEventQueue();
    expect(authCubit.state.prompt, const AuthPrompt.accountDeleted(uid: 'u1'));

    auth.signInUid = 'u2';
    await authCubit.signInWithGoogle();
    expect(authCubit.state.prompt, const AuthPrompt.retainedHistory(uid: 'u2'));

    await authCubit.cancelRetainedHistory();
    expect(authCubit.state.prompt, const AuthPrompt.accountDeleted(uid: 'u1'));
    await authCubit.close();
  });

  group('a question left open while another tab signed in to another account', () {
    Future<AuthCubit> askedToReplace() async {
      sync.cloudData = true;
      final authCubit = cubit();
      await pumpEventQueue();
      await authCubit.signInWithGoogle();
      expect(authCubit.state.cloudReplaceFor, 'u1');
      return authCubit;
    }

    void otherTabSignsIn(final String uid) {
      auth.user = _User(uid);
      store.values[_bound] = uid;
    }

    test("confirming the replacement for the old account keeps the new account's history", () async {
      final authCubit = await askedToReplace();
      otherTabSignsIn('u2');

      await authCubit.confirmCloudReplace();

      expect(history.clearCount, 0);
      expect(store.values[_bound], 'u2');
      expect(auth.user?.uid, 'u2');
      expect(authCubit.state.isLoading, isFalse);
      await authCubit.close();
    });

    test('canceling the replacement for the old account does not sign the new one out', () async {
      final authCubit = await askedToReplace();
      otherTabSignsIn('u2');

      await authCubit.cancelCloudReplace();

      expect(auth.signOutCount, 0);
      expect(auth.user?.uid, 'u2');
      expect(authCubit.state.isLoading, isFalse);
      await authCubit.close();
    });

    test('canceling the kept-history question for the old account does not sign the new one out', () async {
      store.values[_retained] = 'u0';
      auth.signInUid = 'u2';
      final authCubit = cubit();
      await pumpEventQueue();
      await authCubit.signInWithGoogle();
      otherTabSignsIn('u3');

      await authCubit.cancelRetainedHistory();

      expect(auth.signOutCount, 0);
      expect(auth.user?.uid, 'u3');
      expect(store.values[_retained], 'u0');
      expect(authCubit.state.isLoading, isFalse);
      await authCubit.close();
    });

    test('the switch itself closes the question and lets sync run again', () async {
      final authCubit = await askedToReplace();
      expect(runner.paused, isTrue);

      otherTabSignsIn('u2');
      auth.emitUser();
      await pumpEventQueue();

      expect(authCubit.state.prompt, isNull);
      expect(runner.paused, isFalse);
      await authCubit.close();
    });

    test('a switch while preparing the history for the old account clears and binds nothing', () async {
      final authCubit = await askedToReplace();
      sync.onHasCloudData = () => otherTabSignsIn('u2');

      await authCubit.confirmCloudReplace();

      expect(history.clearCount, 0);
      expect(store.values[_bound], 'u2');
      expect(auth.signOutCount, 0);
      expect(runner.exclusiveSyncs, 0);
      expect(authCubit.state.isLoading, isFalse);
      await authCubit.close();
    });
  });

  group('another tab signs in while a sign-in is still checking', () {
    void otherTabSignsIn(final String uid) {
      auth.user = _User(uid);
      store.values[_bound] = uid;
    }

    Future<AuthCubit> launched() async {
      final authCubit = cubit();
      await pumpEventQueue();
      return authCubit;
    }

    test('a late cloud-data answer for the previous account asks nothing and leaves sync running', () async {
      sync
        ..cloudData = true
        ..onHasCloudData = () => otherTabSignsIn('u2');
      final authCubit = await launched();

      await authCubit.signInWithGoogle();

      expect(authCubit.state.prompt, isNull);
      expect(authCubit.state.isLoading, isFalse);
      expect(runner.paused, isFalse);
      expect(history.clearCount, 0);
      expect(store.values[_bound], 'u2');
      await authCubit.close();
    });

    test('a late cloud-data failure for the previous account does not sign the new one out', () async {
      sync
        ..hasCloudDataError = StateError('offline')
        ..onHasCloudData = () => otherTabSignsIn('u2');
      final authCubit = await launched();

      await authCubit.signInWithGoogle();

      expect(auth.signOutCount, 0);
      expect(auth.user?.uid, 'u2');
      expect(authCubit.state.isLoading, isFalse);
      await authCubit.close();
    });

    test('a late failure preparing the history for the previous account does not sign the new one out', () async {
      store.values[_bound] = 'u0';
      history.clearError = StateError('locked');
      history.onClear = () => otherTabSignsIn('u2');
      final authCubit = await launched();

      await authCubit.signInWithGoogle();

      expect(auth.signOutCount, 0);
      expect(auth.user?.uid, 'u2');
      expect(authCubit.state.isLoading, isFalse);
      await authCubit.close();
    });

    test('a late deletion-record failure for the previous account does not sign the new one out', () async {
      store.values[_bound] = 'u0';
      auth.deletionRecordError = StateError('offline');
      auth.onDeletionRecordCheck = () => otherTabSignsIn('u2');
      final authCubit = await launched();

      await authCubit.signInWithGoogle();

      expect(auth.signOutCount, 0);
      expect(auth.user?.uid, 'u2');
      expect(store.values[_retained], isNull);
      await authCubit.close();
    });

    Future<AuthCubit> askedAboutKeptHistory() async {
      store.values[_retained] = 'u0';
      auth.signInUid = 'u2';
      final authCubit = await launched();
      await authCubit.signInWithGoogle();
      expect(authCubit.state.retainedFor, 'u2');
      return authCubit;
    }

    test('a switch while uploading the kept history leaves it kept and binds the new account', () async {
      final authCubit = await askedAboutKeptHistory();
      history.onMarkForUpload = () => otherTabSignsIn('u3');

      await authCubit.uploadRetainedHistory();

      expect(store.values[_bound], 'u3');
      expect(store.values[_retained], 'u0');
      expect(runner.exclusiveSyncs, 0);
      expect(authCubit.state.isLoading, isFalse);
      await authCubit.close();
    });

    test('a switch while deleting the kept history finishes the deletion and leaves the new account bound', () async {
      final authCubit = await askedAboutKeptHistory();
      final clearsBefore = history.clearCount;
      history.onClear = () => otherTabSignsIn('u3');

      await authCubit.discardRetainedHistory();

      expect(history.clearCount, clearsBefore + 1);
      expect(store.values[_retained], isNull);
      expect(store.values[_bound], 'u3');
      expect(runner.exclusiveSyncs, 0);
      expect(authCubit.state.isLoading, isFalse);
      await authCubit.close();
    });

    test('a failure for the account still signing in signs it out, as before', () async {
      sync.hasCloudDataError = StateError('offline');
      final authCubit = await launched();

      await authCubit.signInWithGoogle();

      expect(auth.signOutCount, 1);
      expect(authCubit.state.failure, isNotNull);
      await authCubit.close();
    });
  });

  group('session ended without proof of deletion', () {
    test('signs out, keeps history and binding, and offers to sign in again', () async {
      final authCubit = await signedIn();

      session.end(const SessionEnded('u1'));
      await pumpEventQueue();

      expect(authCubit.state.user, isNull);
      expect(authCubit.state.endedFor, 'u1');
      expect(authCubit.state.deletedFor, isNull);
      expect(history.clearCount, 0);
      expect(store.values[_bound], 'u1');
      expect(store.values[_retained], isNull);
      await authCubit.close();
    });

    test('a session dropped by the SDK is explained; an own sign-out is not', () async {
      final authCubit = await signedIn();

      await authCubit.signOut();
      await pumpEventQueue();
      expect(session.explained, isEmpty);

      auth.user = _User('u1');
      auth.emitUser();
      auth.user = null;
      auth.emitUser();
      await pumpEventQueue();

      expect(session.explained, ['u1']);
      await authCubit.close();
    });
  });
}

class _Auth implements AuthService {
  final _changes = StreamController<User?>.broadcast();
  User? user;
  String signInUid = 'u1';
  int signOutCount = 0;
  final deletionRecords = <String>{};

  void emitUser() => _changes.add(user);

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
    user = _User(signInUid);
    return Right(_Credential());
  }

  @override
  Future<Either<AuthFailure, UserCredential>> signInWithApple() => signInWithGoogle();

  @override
  Future<void> signOut() async {
    signOutCount++;
    user = null;
    emitUser();
  }

  Object? deletionRecordError;
  void Function()? onDeletionRecordCheck;

  @override
  Future<bool> hasAccountDeletionRecord(final String uid) async {
    onDeletionRecordCheck?.call();
    if (deletionRecordError case final error?) throw error;
    return deletionRecords.contains(uid);
  }

  /// The real recovery protocol over an in-memory marker.
  final marker = _MemoryMarker();
  late final _recovery = AccountDeletionRecovery(marker);
  bool flowRecordsAuthDeleted = true;
  final deleteErrors = <Object>[];
  int deleteCount = 0;

  /// Runs inside the deletion, after the identity check.
  Future<void> Function()? duringDelete;

  AccountDeletionProgress? get pending => marker.progress;
  set pending(final AccountDeletionProgress? value) => marker.progress = value;
  set markError(final Object? error) => marker.markError = error;

  /// As in [AccountDeletionFlow], failures after reauthentication leave the marker set with the choice.
  @override
  Future<void> deleteCurrentAccount({final bool deleteLocalHistory = false, final String? expectedUid}) async {
    final uid = user!.uid;
    if (expectedUid != null && expectedUid != uid) throw const AccountDeletionWrongUserFailure();
    deleteCount++;
    if (duringDelete case final hook?) await hook();
    if (deleteErrors.isNotEmpty) {
      final error = deleteErrors.removeAt(0);
      if (error is! AuthCanceledFailure) {
        pending = AccountDeletionProgress(uid: uid, deleteLocalHistory: deleteLocalHistory);
      }
      throw error;
    }
    pending = AccountDeletionProgress(
      uid: uid,
      authDeleted: flowRecordsAuthDeleted,
      deleteLocalHistory: deleteLocalHistory,
    );
    user = null;
    emitUser();
  }

  @override
  Future<InterruptedAccountDeletion> interruptedAccountDeletion() => _recovery.onLaunch(user?.uid);

  @override
  Future<void> finishAccountDeletionLocally(
    final String uid,
    final Future<void> Function({required bool deleteHistory}) resetLocalProfile,
  ) => _recovery.finishLocally(uid, resetLocalProfile);

  @override
  Future<bool> isAccountDeletionPendingFor(final String uid) => _recovery.isPendingFor(uid);

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _User implements User {
  _User(this.uid);

  @override
  final String uid;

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
  int checkpointResets = 0;

  void Function()? onHasCloudData;

  @override
  Future<bool> hasCloudData(final String uid) async {
    onHasCloudData?.call();
    if (hasCloudDataError case final error?) throw error;
    return cloudData;
  }

  @override
  Future<void> clearAllSyncCheckpoints() async {
    checkpointResets++;
  }

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _History implements PuzzleHistoryRepository {
  int clearCount = 0;
  int uploadMarks = 0;
  bool hasSessions = true;
  Object? clearError;

  @override
  Future<bool> hasAnyLocalSessions() async => hasSessions;

  void Function()? onClear;

  @override
  Future<void> clearLocalData() async {
    onClear?.call();
    if (clearError case final error?) throw error;
    clearCount++;
  }

  void Function()? onMarkForUpload;

  @override
  Future<void> markAllLocalDataForUpload() async {
    onMarkForUpload?.call();
    uploadMarks++;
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

class _Session implements AccountSessionMonitor {
  final _endings = StreamController<SessionCheck>.broadcast();
  final explained = <String>[];

  void end(final SessionCheck check) => _endings.add(check);

  @override
  Stream<SessionCheck> get endings => _endings.stream;

  @override
  Future<SessionCheck> explainLostSession(final String uid) async {
    explained.add(uid);
    return SessionEnded(uid);
  }

  @override
  void forget() {}

  @override
  Future<void> dispose() => _endings.close();

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _MemoryMarker implements AccountDeletionMarker {
  AccountDeletionProgress? progress;
  Object? markError;

  @override
  Future<AccountDeletionProgress?> read() async => progress;

  @override
  Future<void> start(final String uid, {required final bool deleteLocalHistory}) async {
    progress = AccountDeletionProgress(uid: uid, deleteLocalHistory: deleteLocalHistory);
  }

  @override
  Future<void> markAuthDeleted(final String uid) async {
    if (markError case final error?) throw error;
    progress = AccountDeletionProgress(
      uid: uid,
      authDeleted: true,
      deleteLocalHistory: progress?.uid == uid ? progress?.deleteLocalHistory : null,
    );
  }

  @override
  Future<void> clear() async {
    progress = null;
  }
}

extension on AuthState {
  String? get cloudReplaceFor => switch (prompt) {
    CloudReplacePrompt(:final uid) => uid,
    _ => null,
  };

  String? get retainedFor => switch (prompt) {
    RetainedHistoryPrompt(:final uid) => uid,
    _ => null,
  };

  String? get deletedFor => switch (prompt) {
    AccountDeletedPrompt(:final uid) => uid,
    _ => null,
  };

  String? get endedFor => switch (prompt) {
    SessionEndedPrompt(:final uid) => uid,
    _ => null,
  };
}
