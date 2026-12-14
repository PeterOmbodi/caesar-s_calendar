import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:caesar_puzzle/infrastructure/auth/account_deletion.dart';
import 'package:caesar_puzzle/infrastructure/auth/account_session_monitor.dart';
import 'package:caesar_puzzle/infrastructure/auth/auth_failure.dart';
import 'package:caesar_puzzle/infrastructure/auth/auth_service.dart';
import 'package:caesar_puzzle/infrastructure/auth/deleted_account_notice.dart';
import 'package:caesar_puzzle/infrastructure/auth/deleted_account_notice_coordinator.dart';
import 'package:caesar_puzzle/infrastructure/auth/local_history_coordinator.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_runner.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';

part 'auth_cubit.freezed.dart';
part 'auth_state.dart';

@lazySingleton
class AuthCubit extends Cubit<AuthState> {
  AuthCubit(this._auth, this._syncRunner, this._session, this._history, this._deletedAccount)
    : super(AuthState.initial(isAvailable: _auth.isAvailable)) {
    _init();
  }

  final AuthService _auth;
  final SyncRunner _syncRunner;
  final AccountSessionMonitor _session;
  final LocalHistoryCoordinator _history;
  final DeletedAccountNoticeCoordinator _deletedAccount;

  StreamSubscription<User?>? _sub;
  StreamSubscription<SessionCheck>? _endings;
  StreamSubscription<String?>? _asked;
  String? _lastUid;
  String? _handlingDeletionOf;

  String? _retainedHistoryFor;
  String? _cloudReplaceFor;
  String? _deletedAccountUid;
  String? _endedSessionOf;

  /// A sign-out this cubit started, so its auth event is not mistaken for a lost session.
  String? _expectedSignOutUid;

  bool get canRevokeAppleAccess => _auth.canRevokeAppleAccess;

  /// Sign-in questions first, as the player is waiting on them; then the deletion notice; the plain sign-out last.
  AuthPrompt? get _prompt {
    if (_retainedHistoryFor case final uid?) return AuthPrompt.retainedHistory(uid: uid);
    if (_cloudReplaceFor case final uid?) return AuthPrompt.cloudReplace(uid: uid);
    if (_deletedAccountUid case final uid?) return AuthPrompt.accountDeleted(uid: uid);
    if (_endedSessionOf case final uid?) return AuthPrompt.sessionEnded(uid: uid);
    return null;
  }

  Future<void> _init() async {
    if (!_auth.isAvailable) {
      emit(state.copyWith(isLoading: false));
      return;
    }
    await _sub?.cancel();
    _sub = _auth.userChanges().listen(
      _onUserChanged,
      onError: (final Object e, _) => emit(state.copyWith(isLoading: false, failure: AuthFailure.from(e))),
    );
    _endings = _session.endings.listen((final check) => unawaited(_onSessionEnded(check)));
    _asked = _deletedAccount.asked.listen((final uid) {
      _deletedAccountUid = uid;
      emit(state.copyWith(prompt: _prompt));
    });
    final currentUser = _auth.currentUser;
    _lastUid = currentUser?.uid;
    try {
      if (await _resumeInterruptedDeletion(currentUser)) return;
      await _deletedAccount.resume();
    } catch (e) {
      emit(state.copyWith(user: currentUser, isLoading: false, failure: AuthFailure.from(e)));
      return;
    }
    if (currentUser == null) {
      emit(state.copyWith(user: null, isLoading: false, failure: null));
      return;
    }

    emit(state.copyWith(user: currentUser, isLoading: true, failure: null));
    try {
      await _runWithSyncPaused(() async {
        if (await _askAboutRetainedHistory(currentUser.uid)) return;
        await _completeSignedInUserTransition(currentUser.uid);
      });
    } catch (e) {
      emit(state.copyWith(isLoading: false, failure: AuthFailure.from(e)));
    }
  }

  Future<void> signInWithGoogle() => _signIn(_auth.signInWithGoogle);

  Future<void> signInWithApple() => _signIn(_auth.signInWithApple);

  Future<void> signOut() async {
    final previousUid = _auth.currentUser?.uid;
    _cloudReplaceFor = null;
    _retainedHistoryFor = null;
    emit(state.copyWith(isLoading: true, failure: null, prompt: _prompt));
    await _guarded(() async {
      await _runWithSyncPaused(() async {
        if (previousUid != null) await _history.keepBoundAfterSignOut(previousUid);
        await _signOutLocally();
      });
      emit(state.copyWith(user: null, isLoading: false, failure: null));
    });
  }

  Future<void> confirmCloudReplace() => _answerCloudReplace(_completeSignedInUserTransition);

  Future<void> cancelCloudReplace() => _answerCloudReplace((_) => _cancelSignIn());

  Future<void> uploadRetainedHistory() => _answerRetainedHistory((final uid) async {
    if (await _history.uploadKeptTo(uid, stillSignedIn: () => _isSignedIn(uid))) {
      await _syncRunner.runExclusiveSync();
    }
  });

  Future<void> discardRetainedHistory() => _answerRetainedHistory((final uid) async {
    if (await _history.discardKept(stillSignedIn: () => _isSignedIn(uid))) {
      await _completeSignedInUserTransition(uid);
    }
  });

  Future<void> cancelRetainedHistory() => _answerRetainedHistory((_) => _cancelSignIn());

  Future<void> deleteAccount({final bool deleteLocalHistory = false, final String? expectedUid}) async {
    emit(state.copyWith(isLoading: true, failure: null));
    try {
      await _runWithSyncPaused(() async {
        final uid = _auth.currentUser?.uid;
        if (uid == null) throw const AuthUnavailableFailure('No signed-in user to delete');
        _expectedSignOutUid = uid;
        try {
          await _auth.deleteCurrentAccount(deleteLocalHistory: deleteLocalHistory, expectedUid: expectedUid);
        } catch (_) {
          _expectedSignOutUid = null;
          rethrow;
        }
        await _finishDeletionLocally(uid);
      });
      emit(state.copyWith(user: null, isLoading: false, failure: null));
    } on AuthCanceledFailure {
      emit(state.copyWith(isLoading: false, failure: null));
    } catch (e) {
      emit(state.copyWith(user: _auth.currentUser, isLoading: false, failure: AuthFailure.from(e)));
    }
  }

  Future<void> keepDeletedAccountHistory() => _answerDeletedAccount(LocalHistoryDecision.keep);

  Future<void> deleteDeletedAccountHistory() => _answerDeletedAccount(LocalHistoryDecision.delete);

  void postponeDeletedAccountDecision() => unawaited(_deletedAccount.postpone());

  void dismissEndedSession() {
    _endedSessionOf = null;
    emit(state.copyWith(prompt: _prompt));
  }

  Future<void> _signIn(final Future<Either<AuthFailure, UserCredential>> Function() provider) async {
    _endedSessionOf = null;
    emit(state.copyWith(isLoading: true, failure: null, prompt: _prompt));
    await _guarded(() => _runWithSyncPaused(() async => _handleAuthResult(await provider())));
  }

  Future<void> _guarded(final Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      emit(state.copyWith(isLoading: false, failure: AuthFailure.from(e)));
    }
  }

  Future<void> _answerCloudReplace(final Future<void> Function(String uid) answer) async {
    final uid = _cloudReplaceFor;
    if (uid == null) return;
    _cloudReplaceFor = null;
    await _answerFor(uid, answer);
  }

  Future<void> _answerRetainedHistory(final Future<void> Function(String uid) answer) async {
    final uid = _retainedHistoryFor;
    if (uid == null) return;
    _retainedHistoryFor = null;
    await _answerFor(uid, answer);
  }

  /// Another tab may have signed in to another account while the question was open: then nothing changes, so the
  /// answer can neither clear that account's history nor sign it out.
  Future<void> _answerFor(final String uid, final Future<void> Function(String uid) answer) async {
    emit(state.copyWith(isLoading: true, failure: null, prompt: _prompt));
    await _guarded(() async {
      await _runWithSyncPaused(() async {
        if (_auth.currentUser?.uid == uid) await answer(uid);
      });
      emit(state.copyWith(isLoading: false));
    });
  }

  Future<void> _cancelSignIn() async {
    await _signOutLocally();
    emit(state.copyWith(user: null, failure: null));
  }

  /// Questions of a session that is gone would act on whoever is signed in now.
  bool _dropPromptsNotFor(final String? uid) {
    final stale = (_cloudReplaceFor ?? uid) != uid || (_retainedHistoryFor ?? uid) != uid;
    if (_cloudReplaceFor != uid) _cloudReplaceFor = null;
    if (_retainedHistoryFor != uid) _retainedHistoryFor = null;
    return stale;
  }

  Future<void> _answerDeletedAccount(final LocalHistoryDecision decision) async {
    if (_deletedAccountUid == null) return;
    emit(state.copyWith(isLoading: true, failure: null));
    await _guarded(() async {
      await _deletedAccount.answer(decision);
      emit(state.copyWith(isLoading: false));
    });
  }

  Future<void> _finishDeletionLocally(final String uid) async {
    await _auth.finishAccountDeletionLocally(uid, ({required final bool deleteHistory}) async {
      await _history.finishDeletionOf(uid, deleteHistory: deleteHistory);
      _session.forget();
    });
  }

  /// True when an interrupted deletion decides the launch state.
  Future<bool> _resumeInterruptedDeletion(final User? currentUser) async {
    switch (await _auth.interruptedAccountDeletion()) {
      case NoInterruptedAccountDeletion():
        return false;
      case AccountDeletionLocalCleanupPending(:final uid):
        await _finishDeletionLocally(uid);
        return false;
      case AccountDeletionUnfinished():
        emit(
          state.copyWith(
            user: currentUser,
            isLoading: false,
            failure: const AccountDeletionIncompleteFailure(),
          ),
        );
        return true;
    }
  }

  /// True when the player must first decide about kept history; the request is emitted and sync stays paused.
  Future<bool> _askAboutRetainedHistory(final String uid) async {
    final needed = await _forSignInOf(
      uid,
      () => _history.needsDecisionBeforeSignIn(
        uid,
        stillSignedIn: () => _isSignedIn(uid),
        mayHaveBeenDeleted: _auth.hasAccountDeletionRecord,
      ),
    );
    if (needed == null) {
      emit(state.copyWith(isLoading: false));
      return true;
    }
    if (needed) {
      _retainedHistoryFor = uid;
      emit(state.copyWith(isLoading: false, failure: null, prompt: _prompt));
    }
    return needed;
  }

  bool _isSignedIn(final String uid) => _auth.currentUser?.uid == uid;

  /// A step of signing in to [uid]. Null when another account was signed in meanwhile, e.g. in another tab: its late
  /// result or failure is ignored and that account stays signed in. A failure for [uid] itself signs it out, since a
  /// half-prepared local history must not sync.
  Future<T?> _forSignInOf<T>(final String uid, final Future<T> Function() step) async {
    try {
      final result = await step();
      return _isSignedIn(uid) ? result : null;
    } catch (_) {
      if (!_isSignedIn(uid)) return null;
      await _signOutLocally();
      rethrow;
    }
  }

  Future<void> _onSessionEnded(final SessionCheck check) => _guarded(() async {
    switch (check) {
      case SessionAccountDeleted(:final uid):
        await _onAccountDeletedElsewhere(uid);
      case SessionEnded(:final uid):
        await _onSessionLost(uid);
      case SessionValid() || SessionAbsent() || SessionUnverified():
        return;
    }
  });

  Future<void> _onAccountDeletedElsewhere(final String uid) async {
    // Checks of several triggers can report the same deletion at once.
    if (_deletedAccount.isHandling(uid) || _handlingDeletionOf == uid) return;
    _handlingDeletionOf = uid;
    try {
      await _endDeletedAccountSession(uid);
    } finally {
      _handlingDeletionOf = null;
    }
  }

  Future<void> _endDeletedAccountSession(final String uid) async {
    // Deleted on this device or in another tab of this browser: the choice made there applies.
    if (await _auth.isAccountDeletionPendingFor(uid)) {
      if (_auth.currentUser == null) emit(state.copyWith(user: null, isLoading: false));
      return;
    }
    // A late answer about an account whose history this device no longer holds.
    if (!await _history.isBoundTo(uid) && await _history.retainedFrom() != uid) return;
    await _runWithSyncPaused(() async {
      await _deletedAccount.open(uid);
      if (await _history.isBoundTo(uid)) await _history.detachFrom(uid);
      if (_auth.currentUser?.uid == uid) await _signOutLocally();
      _session.forget();
    });
    _cloudReplaceFor = null;
    _retainedHistoryFor = null;
    _endedSessionOf = null;
    emit(state.copyWith(user: _auth.currentUser, isLoading: false, failure: null, prompt: _prompt));
    _deletedAccount.ask(uid);
  }

  /// The history and its binding stay: signing in to the same account continues as before.
  Future<void> _onSessionLost(final String uid) async {
    if (await _auth.isAccountDeletionPendingFor(uid)) return;
    if (_auth.currentUser?.uid == uid) await _runWithSyncPaused(_signOutLocally);
    if (_auth.currentUser != null) return;
    _endedSessionOf = uid;
    emit(state.copyWith(user: null, isLoading: false, prompt: _prompt));
  }

  Future<void> _signOutLocally() async {
    _expectedSignOutUid = _auth.currentUser?.uid;
    _session.forget();
    await _auth.signOut();
  }

  Future<void> _runWithSyncPaused(final Future<void> Function() action) async {
    await _syncRunner.pause();
    try {
      await action();
    } finally {
      if (_cloudReplaceFor == null && _retainedHistoryFor == null) {
        _syncRunner.resume(requestImmediateSync: false);
      }
    }
  }

  void _onUserChanged(final User? user) {
    final previous = _lastUid;
    _lastUid = user?.uid;
    final dropped = _dropPromptsNotFor(user?.uid);
    // A reauthentication also refreshes the token, mid-operation; the operation itself ends the loading.
    emit(state.copyWith(user: user, prompt: _prompt));
    // The dropped question held sync paused.
    if (dropped) _syncRunner.resume(requestImmediateSync: false);
    if (user != null || previous == null) return;
    if (_expectedSignOutUid == previous) {
      _expectedSignOutUid = null;
      return;
    }
    // The SDK drops a deleted or disabled user, or another tab signed out.
    unawaited(_session.explainLostSession(previous));
  }

  Future<void> _handleAuthResult(final Either<AuthFailure, UserCredential> result) async {
    await result.fold(
      (final failure) async {
        emit(state.copyWith(isLoading: false, failure: failure is AuthCanceledFailure ? null : failure));
      },
      (_) async {
        final uid = _auth.currentUser?.uid;
        if (uid == null) {
          emit(state.copyWith(isLoading: false, failure: AuthUnknownFailure(StateError('Signed-in user is missing'))));
          return;
        }
        if (await _askAboutRetainedHistory(uid)) return;
        final replacesLocal = await _forSignInOf(uid, () => _history.wouldReplaceWithCloudData(uid));
        if (replacesLocal == null) {
          emit(state.copyWith(isLoading: false));
          return;
        }
        if (replacesLocal) {
          _cloudReplaceFor = uid;
          emit(state.copyWith(isLoading: false, failure: null, prompt: _prompt));
          return;
        }
        await _completeSignedInUserTransition(uid);
      },
    );
  }

  /// Until local data is prepared for [uid], a sync could upload another profile's data into it, so a failure there
  /// signs out.
  Future<void> _completeSignedInUserTransition(final String uid) async {
    final prepared = await _forSignInOf(uid, () => _history.prepareFor(uid, stillSignedIn: () => _isSignedIn(uid)));
    if (prepared != true || !_isSignedIn(uid)) {
      emit(state.copyWith(isLoading: false));
      return;
    }
    await _history.bind(uid);
    await _syncRunner.runExclusiveSync();
    final deletionPending = await _auth.isAccountDeletionPendingFor(uid);
    _cloudReplaceFor = null;
    emit(
      state.copyWith(
        isLoading: false,
        failure: deletionPending ? const AccountDeletionIncompleteFailure() : null,
        prompt: _prompt,
      ),
    );
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    await _endings?.cancel();
    await _asked?.cancel();
    await _deletedAccount.dispose();
    return super.close();
  }
}
