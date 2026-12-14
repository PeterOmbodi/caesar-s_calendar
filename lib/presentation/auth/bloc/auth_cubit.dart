import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:caesar_puzzle/application/contracts/puzzle_history_repository.dart';
import 'package:caesar_puzzle/application/puzzle_history_use_case.dart';
import 'package:caesar_puzzle/infrastructure/auth/account_deletion.dart';
import 'package:caesar_puzzle/infrastructure/auth/account_session_monitor.dart';
import 'package:caesar_puzzle/infrastructure/auth/auth_failure.dart';
import 'package:caesar_puzzle/infrastructure/auth/auth_service.dart';
import 'package:caesar_puzzle/infrastructure/auth/deleted_account_notice.dart';
import 'package:caesar_puzzle/infrastructure/auth/local_profile_store.dart';
import 'package:caesar_puzzle/infrastructure/auth/notice_leadership.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_runner.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';

part 'auth_cubit.freezed.dart';
part 'auth_state.dart';

@lazySingleton
class AuthCubit extends Cubit<AuthState> {
  AuthCubit(
    this._auth,
    this._historyRepository,
    this._syncService,
    this._puzzleHistoryUseCase,
    this._syncRunner,
    this._profile,
    this._notices,
    this._session,
    this._leadership,
  ) : _noticePollInterval = const Duration(seconds: 1),
      super(AuthState.initial(isAvailable: _auth.isAvailable)) {
    _init();
  }

  @visibleForTesting
  AuthCubit.withNoticeTimings(
    this._auth,
    this._historyRepository,
    this._syncService,
    this._puzzleHistoryUseCase,
    this._syncRunner,
    this._profile,
    this._notices,
    this._session,
    this._leadership, {
    required this._noticePollInterval,
  }) : super(AuthState.initial(isAvailable: _auth.isAvailable)) {
    _init();
  }

  final AuthService _auth;
  final PuzzleHistoryRepository _historyRepository;
  final SyncService _syncService;
  final PuzzleHistoryUseCase _puzzleHistoryUseCase;
  final SyncRunner _syncRunner;
  final LocalProfileStore _profile;
  final DeletedAccountNotices _notices;
  final AccountSessionMonitor _session;
  final NoticeLeadership _leadership;

  /// How often an open deleted-account question checks whether it was settled elsewhere, e.g. by a sign-in.
  final Duration _noticePollInterval;

  final DateTime _launchedAt = DateTime.now();

  StreamSubscription<User?>? _sub;
  StreamSubscription<SessionCheck>? _endings;
  Timer? _noticePoll;
  String? _askingAbout;

  /// This tab's turn to ask; completing it lets the next waiting tab ask.
  Completer<void>? _turn;
  String? _lastUid;
  String? _handlingDeletionOf;

  /// A sign-out this cubit started, so its auth event is not mistaken for a lost session.
  String? _expectedSignOutUid;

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
    final currentUser = _auth.currentUser;
    _lastUid = currentUser?.uid;
    try {
      if (await _resumeInterruptedDeletion(currentUser)) return;
      await _resumeDeletedAccountNotice();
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

  Future<void> signInWithGoogle() async {
    emit(state.copyWith(isLoading: true, failure: null, endedSessionUid: null));
    try {
      await _runWithSyncPaused(() async {
        final result = await _auth.signInWithGoogle();
        await _handleAuthResult(result);
      });
    } catch (e) {
      emit(state.copyWith(isLoading: false, failure: AuthFailure.from(e)));
    }
  }

  Future<void> signInWithApple() async {
    emit(state.copyWith(isLoading: true, failure: null, endedSessionUid: null));
    try {
      await _runWithSyncPaused(() async {
        final result = await _auth.signInWithApple();
        await _handleAuthResult(result);
      });
    } catch (e) {
      emit(state.copyWith(isLoading: false, failure: AuthFailure.from(e)));
    }
  }

  Future<void> signOut() async {
    final previousUid = _auth.currentUser?.uid;
    emit(state.copyWith(isLoading: true, failure: null, pendingCloudReplace: null, pendingRetainedHistory: null));
    try {
      await _runWithSyncPaused(() async {
        if (previousUid != null && await _profile.retainedFrom() == null) {
          await _profile.bind(previousUid);
        }
        await _signOutLocally();
      });
      emit(state.copyWith(user: null, isLoading: false, failure: null));
    } catch (e) {
      emit(state.copyWith(isLoading: false, failure: AuthFailure.from(e)));
    }
  }

  Future<void> confirmCloudReplace() async {
    final request = state.pendingCloudReplace;
    if (request == null) return;
    emit(state.copyWith(isLoading: true, failure: null, pendingCloudReplace: null));
    try {
      await _runWithSyncPaused(() async {
        await _completeSignedInUserTransition(request.uid);
      });
    } catch (e) {
      emit(state.copyWith(isLoading: false, failure: AuthFailure.from(e)));
    }
  }

  Future<void> cancelCloudReplace() async {
    emit(state.copyWith(isLoading: true, failure: null, pendingCloudReplace: null));
    try {
      await _runWithSyncPaused(_signOutLocally);
      emit(state.copyWith(user: null, isLoading: false, failure: null));
    } catch (e) {
      emit(state.copyWith(isLoading: false, failure: AuthFailure.from(e)));
    }
  }

  /// The player agreed to add the kept history to the signed-in account.
  Future<void> uploadRetainedHistory() async {
    final request = state.pendingRetainedHistory;
    if (request == null) return;
    emit(state.copyWith(isLoading: true, failure: null, pendingRetainedHistory: null));
    try {
      await _runWithSyncPaused(() async {
        if (_auth.currentUser?.uid != request.uid) return;
        await _historyRepository.markAllLocalDataForUpload();
        await _syncService.clearAllSyncCheckpoints();
        // Bound before released: until released, sync stays off and the question returns after a crash.
        await _profile.bind(request.uid);
        await _releaseRetainedHistory();
        await _syncRunner.runExclusiveSync();
      });
      emit(state.copyWith(isLoading: false));
    } catch (e) {
      emit(state.copyWith(isLoading: false, failure: AuthFailure.from(e)));
    }
  }

  /// The player chose to delete the kept history and continue with the signed-in account.
  Future<void> discardRetainedHistory() async {
    final request = state.pendingRetainedHistory;
    if (request == null) return;
    emit(state.copyWith(isLoading: true, failure: null, pendingRetainedHistory: null));
    try {
      await _runWithSyncPaused(() async {
        if (_auth.currentUser?.uid != request.uid) return;
        await _historyRepository.clearLocalData();
        _puzzleHistoryUseCase.resetSession();
        await _releaseRetainedHistory();
        await _completeSignedInUserTransition(request.uid);
      });
    } catch (e) {
      emit(state.copyWith(isLoading: false, failure: AuthFailure.from(e)));
    }
  }

  /// Signing in is canceled; the kept history stays on this device.
  Future<void> cancelRetainedHistory() async {
    emit(state.copyWith(isLoading: true, failure: null, pendingRetainedHistory: null));
    try {
      await _runWithSyncPaused(_signOutLocally);
      emit(state.copyWith(user: null, isLoading: false, failure: null));
    } catch (e) {
      emit(state.copyWith(isLoading: false, failure: AuthFailure.from(e)));
    }
  }

  /// Cloud data is always deleted; the history on this device only when [deleteLocalHistory] is set.
  Future<void> deleteAccount({final bool deleteLocalHistory = false}) async {
    emit(state.copyWith(isLoading: true, failure: null));
    try {
      await _runWithSyncPaused(() async {
        final uid = _auth.currentUser?.uid;
        if (uid == null) throw const AuthUnavailableFailure('No signed-in user to delete');
        _expectedSignOutUid = uid;
        try {
          await _auth.deleteCurrentAccount(deleteLocalHistory: deleteLocalHistory);
        } catch (_) {
          _expectedSignOutUid = null;
          rethrow;
        }
        await _auth.finishAccountDeletionLocally(uid, ({required final bool deleteHistory}) async {
          await _clearDeletedProfile(uid, deleteHistory: deleteHistory);
        });
      });
      emit(state.copyWith(user: null, isLoading: false, failure: null));
    } on AuthCanceledFailure {
      emit(state.copyWith(isLoading: false, failure: null));
    } catch (e) {
      emit(state.copyWith(user: _auth.currentUser, isLoading: false, failure: AuthFailure.from(e)));
    }
  }

  Future<void> keepDeletedAccountHistory() => _decideDeletedAccount(LocalHistoryDecision.keep);

  Future<void> deleteDeletedAccountHistory() => _decideDeletedAccount(LocalHistoryDecision.delete);

  /// The dialog was dismissed: nothing is deleted, other open tabs do not ask, the next launch does.
  void postponeDeletedAccountDecision() {
    final uid = state.deletedAccountUid;
    _stopNoticePolling();
    emit(state.copyWith(deletedAccountUid: null));
    if (uid == null) {
      _endTurn();
      return;
    }
    unawaited(
      _notices
          .postpone(uid, DateTime.now())
          .catchError((final Object e) => debugPrint('Deleted account notice not postponed: $e'))
          .whenComplete(_endTurn),
    );
  }

  void dismissEndedSession() => emit(state.copyWith(endedSessionUid: null));

  /// True when an interrupted deletion decides the launch state.
  Future<bool> _resumeInterruptedDeletion(final User? currentUser) async {
    switch (await _auth.interruptedAccountDeletion()) {
      case NoInterruptedAccountDeletion():
        return false;
      case AccountDeletionLocalCleanupPending(:final uid):
        await _auth.finishAccountDeletionLocally(uid, ({required final bool deleteHistory}) async {
          await _clearDeletedProfile(uid, deleteHistory: deleteHistory);
        });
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

  /// A question left open, or a decision that a closed tab or a killed app did not apply.
  Future<void> _resumeDeletedAccountNotice() async {
    if ((await _notices.current())?.uid case final uid?) _askAboutDeletedAccount(uid);
  }

  /// Waits for this tab's turn, so that one tab of the browser asks at a time.
  void _askAboutDeletedAccount(final String uid) {
    if (_askingAbout == uid) return;
    _askingAbout = uid;
    unawaited(
      _leadership
          .runExclusive(() => _askDuringTurn(uid))
          .catchError((final Object e) => debugPrint('Deleted account question failed: $e'))
          .whenComplete(() {
            if (_askingAbout == uid) _askingAbout = null;
          }),
    );
  }

  /// Holds the turn until the question is answered, postponed or settled elsewhere.
  Future<void> _askDuringTurn(final String uid) async {
    if (isClosed) return;
    final notice = await _notices.current();
    if (notice == null || notice.uid != uid) return;
    if (notice.decision case final decision?) {
      await _runWithSyncPaused(() => _applyHistoryDecision(uid, decision));
      return;
    }
    if (notice.postponedAt case final at? when !at.isBefore(_launchedAt)) return;
    if (await _profile.retainedFrom() != uid) {
      await _notices.close(uid);
      return;
    }
    if (isClosed) return;
    final turn = _turn = Completer<void>();
    emit(state.copyWith(deletedAccountUid: uid));
    _startNoticePolling(uid);
    await turn.future;
  }

  void _endTurn() {
    final turn = _turn;
    _turn = null;
    if (turn != null && !turn.isCompleted) turn.complete();
  }

  /// Only the history of [uid] is deleted, and only when the player chose it; otherwise it stays retained.
  Future<void> _clearDeletedProfile(final String uid, {required final bool deleteHistory}) async {
    final ownsHistory = await _profile.boundUid() == uid || await _profile.retainedFrom() == uid;
    if (deleteHistory) {
      if (ownsHistory) {
        await _historyRepository.clearLocalData();
        _puzzleHistoryUseCase.resetSession();
      }
      if (await _profile.retainedFrom() == uid) await _profile.clearRetained();
    } else if (ownsHistory) {
      await _profile.retain(uid);
    }
    await _syncService.clearAllSyncCheckpoints();
    await _profile.unbind(uid);
    _session.forget();
  }

  /// Retained first: after a crash the history can then be neither imported by nor wiped for another account.
  Future<void> _detachHistoryFrom(final String uid) async {
    await _profile.retain(uid);
    await _syncService.clearAllSyncCheckpoints();
    await _profile.unbind(uid);
  }

  Future<void> _releaseRetainedHistory() async {
    final from = await _profile.retainedFrom();
    await _profile.clearRetained();
    if (from != null) await _notices.close(from);
  }

  /// True when the player must first decide about kept history; the request is emitted and sync stays paused.
  Future<bool> _askAboutRetainedHistory(final String uid) async {
    final bound = await _profile.boundUid();
    if (bound != null && bound != uid && await _mayHaveBeenDeleted(bound)) {
      await _detachHistoryFrom(bound);
    }
    if (await _profile.retainedFrom() == null) return false;
    if (!await _historyRepository.hasAnyLocalSessions()) {
      await _releaseRetainedHistory();
      return false;
    }
    emit(
      state.copyWith(isLoading: false, failure: null, pendingRetainedHistory: RetainedHistoryRequest(uid: uid)),
    );
    return true;
  }

  /// Signing in to another account would otherwise replace the history of a deleted one without asking. A started
  /// deletion is enough: the player is asked instead of the history being replaced, which is safe either way.
  Future<bool> _mayHaveBeenDeleted(final String uid) async {
    try {
      return await _auth.hasAccountDeletionRecord(uid);
    } catch (_) {
      await _signOutLocally();
      rethrow;
    }
  }

  Future<void> _decideDeletedAccount(final LocalHistoryDecision decision) async {
    final uid = state.deletedAccountUid;
    if (uid == null) return;
    _stopNoticePolling();
    emit(state.copyWith(isLoading: true, failure: null, deletedAccountUid: null));
    try {
      final decided = await _notices.decide(uid, decision);
      if (decided != null) await _runWithSyncPaused(() => _applyHistoryDecision(uid, decided));
      emit(state.copyWith(isLoading: false));
    } catch (e) {
      emit(state.copyWith(isLoading: false, failure: AuthFailure.from(e)));
    } finally {
      _endTurn();
    }
  }

  /// Applying twice is harmless, so the next turn may finish what a closed tab started.
  Future<void> _applyHistoryDecision(final String uid, final LocalHistoryDecision decision) async {
    // History handed over to another account is not this question's to delete.
    final stillRetained = await _profile.retainedFrom() == uid && await _profile.boundUid() == null;
    if (decision == LocalHistoryDecision.delete && stillRetained) {
      await _historyRepository.clearLocalData();
      _puzzleHistoryUseCase.resetSession();
      await _profile.clearRetained();
    }
    await _notices.close(uid);
  }

  void _startNoticePolling(final String uid) {
    _stopNoticePolling();
    _noticePoll = Timer.periodic(_noticePollInterval, (_) => unawaited(_pollNotice(uid)));
  }

  void _stopNoticePolling() {
    _noticePoll?.cancel();
    _noticePoll = null;
  }

  /// Signing in with upload or deletion of the kept history closes the notice, also in another tab.
  Future<void> _pollNotice(final String uid) async {
    if (state.deletedAccountUid != uid) {
      _stopNoticePolling();
      return;
    }
    try {
      if ((await _notices.current())?.uid == uid) return;
      _stopNoticePolling();
      if (state.deletedAccountUid == uid) emit(state.copyWith(deletedAccountUid: null));
      _endTurn();
    } catch (e) {
      debugPrint('Deleted account notice check failed: $e');
    }
  }

  Future<void> _onSessionEnded(final SessionCheck check) async {
    try {
      switch (check) {
        case SessionAccountDeleted(:final uid):
          await _onAccountDeletedElsewhere(uid);
        case SessionEnded(:final uid):
          await _onSessionLost(uid);
        case SessionValid() || SessionAbsent() || SessionUnverified():
          return;
      }
    } catch (e) {
      emit(state.copyWith(isLoading: false, failure: AuthFailure.from(e)));
    }
  }

  Future<void> _onAccountDeletedElsewhere(final String uid) async {
    // Checks of several triggers can report the same deletion at once.
    if (state.deletedAccountUid == uid || _askingAbout == uid || _handlingDeletionOf == uid) return;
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
    if (await _profile.boundUid() != uid && await _profile.retainedFrom() != uid) return;
    await _runWithSyncPaused(() async {
      await _notices.open(uid);
      if (await _profile.boundUid() == uid) await _detachHistoryFrom(uid);
      if (_auth.currentUser?.uid == uid) await _signOutLocally();
      _session.forget();
    });
    emit(
      state.copyWith(
        user: _auth.currentUser,
        isLoading: false,
        failure: null,
        pendingCloudReplace: null,
        pendingRetainedHistory: null,
        endedSessionUid: null,
      ),
    );
    _askAboutDeletedAccount(uid);
  }

  /// The history and its binding stay: signing in to the same account continues as before.
  Future<void> _onSessionLost(final String uid) async {
    if (await _auth.isAccountDeletionPendingFor(uid)) return;
    if (_auth.currentUser?.uid == uid) await _runWithSyncPaused(_signOutLocally);
    if (_auth.currentUser != null) return;
    emit(state.copyWith(user: null, isLoading: false, endedSessionUid: uid));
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
      if (state.pendingCloudReplace == null && state.pendingRetainedHistory == null) {
        _syncRunner.resume(requestImmediateSync: false);
      }
    }
  }

  void _onUserChanged(final User? user) {
    final previous = _lastUid;
    _lastUid = user?.uid;
    // A reauthentication also refreshes the token, mid-operation; the operation itself ends the loading.
    emit(state.copyWith(user: user));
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
        final bool hasCloudData;
        try {
          hasCloudData = await _syncService.hasCloudData(uid);
        } catch (_) {
          await _signOutLocally();
          rethrow;
        }
        final hasLocalSessions = await _historyRepository.hasAnyLocalSessions();
        if (hasCloudData && hasLocalSessions) {
          emit(
            state.copyWith(
              isLoading: false,
              failure: null,
              pendingCloudReplace: PendingCloudReplaceRequest(uid: uid),
            ),
          );
          return;
        }
        await _completeSignedInUserTransition(uid);
      },
    );
  }

  /// Until local data is prepared for [uid], a sync could upload another profile's data into it, so a failure there
  /// signs out.
  Future<void> _completeSignedInUserTransition(final String uid) async {
    try {
      await _prepareLocalDataForSignedInUser(uid);
    } catch (_) {
      await _signOutLocally();
      rethrow;
    }
    await _profile.bind(uid);
    await _syncRunner.runExclusiveSync();
    final deletionPending = await _auth.isAccountDeletionPendingFor(uid);
    emit(
      state.copyWith(
        isLoading: false,
        failure: deletionPending ? const AccountDeletionIncompleteFailure() : null,
        pendingCloudReplace: null,
      ),
    );
  }

  Future<void> _prepareLocalDataForSignedInUser(final String uid) async {
    // Kept history is neither imported nor wiped here; the player decides about it first.
    if (await _profile.retainedFrom() != null) throw StateError('Kept history has no decision yet');
    final lastCloudUid = await _profile.boundUid();
    if (lastCloudUid == uid) return;
    final hasCloudData = await _syncService.hasCloudData(uid);

    final shouldClearLocalData = lastCloudUid != null || hasCloudData;
    if (shouldClearLocalData) {
      await _resetLocalProfile();
      return;
    }

    if (lastCloudUid == null) {
      await _syncService.clearAllSyncCheckpoints();
    }
  }

  Future<void> _resetLocalProfile() async {
    await _historyRepository.clearLocalData();
    await _syncService.clearAllSyncCheckpoints();
    _puzzleHistoryUseCase.resetSession();
  }

  @override
  Future<void> close() async {
    _stopNoticePolling();
    _endTurn();
    await _sub?.cancel();
    await _endings?.cancel();
    return super.close();
  }
}
