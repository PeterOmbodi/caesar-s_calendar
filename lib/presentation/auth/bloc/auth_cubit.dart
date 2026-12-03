import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:caesar_puzzle/application/contracts/puzzle_history_repository.dart';
import 'package:caesar_puzzle/application/puzzle_history_use_case.dart';
import 'package:caesar_puzzle/infrastructure/auth/auth_failure.dart';
import 'package:caesar_puzzle/infrastructure/auth/auth_service.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_runner.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:injectable/injectable.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  ) : super(AuthState.initial(isAvailable: _auth.isAvailable)) {
    _init();
  }

  final AuthService _auth;
  final PuzzleHistoryRepository _historyRepository;
  final SyncService _syncService;
  final PuzzleHistoryUseCase _puzzleHistoryUseCase;
  final SyncRunner _syncRunner;

  static const _lastCloudUidKey = 'last_cloud_uid';

  StreamSubscription<User?>? _sub;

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
    final currentUser = _auth.currentUser;
    try {
      if (await _resumeInterruptedDeletion(currentUser)) return;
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
      await _runWithSyncPaused(() => _completeSignedInUserTransition(currentUser.uid));
    } catch (e) {
      emit(state.copyWith(isLoading: false, failure: AuthFailure.from(e)));
    }
  }

  Future<void> signInWithGoogle() async {
    emit(state.copyWith(isLoading: true, failure: null));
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
    emit(state.copyWith(isLoading: true, failure: null));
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
    emit(state.copyWith(isLoading: true, failure: null, pendingCloudReplace: null));
    try {
      await _runWithSyncPaused(() async {
        if (previousUid != null) {
          await _setLastCloudUid(previousUid);
        }
        await _auth.signOut();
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
      await _runWithSyncPaused(() async {
        await _auth.signOut();
      });
      emit(state.copyWith(user: null, isLoading: false, failure: null));
    } catch (e) {
      emit(state.copyWith(isLoading: false, failure: AuthFailure.from(e)));
    }
  }

  Future<void> deleteAccount() async {
    final uid = _auth.currentUser?.uid;
    emit(state.copyWith(isLoading: true, failure: null));
    try {
      await _runWithSyncPaused(() async {
        await _auth.deleteCurrentAccount();
        try {
          await _finishLocalDeletion();
        } catch (e) {
          throw AccountDeletionFailure(
            AccountDeletionStage.localCleanup,
            cause: e,
            retriedOnLaunch: await _recordAuthDeleted(uid),
          );
        }
      });
      emit(state.copyWith(user: null, isLoading: false, failure: null));
    } on AuthCanceledFailure {
      emit(state.copyWith(isLoading: false, failure: null));
    } catch (e) {
      emit(state.copyWith(user: _auth.currentUser, isLoading: false, failure: AuthFailure.from(e)));
    }
  }

  /// True when an interrupted deletion decides the launch state.
  Future<bool> _resumeInterruptedDeletion(final User? currentUser) async {
    final pending = await _auth.pendingAccountDeletion();
    if (pending == null) return false;
    if (pending.authDeleted) {
      if (currentUser == null) {
        await _finishLocalDeletion();
      } else {
        // Another account's sign-in already replaced the local profile.
        await _auth.clearPendingAccountDeletion();
      }
      return false;
    }
    // The account still exists: keep its local data and the marker until deletion is finished.
    if (currentUser?.uid != pending.uid) return false;
    emit(
      state.copyWith(
        user: currentUser,
        isLoading: false,
        failure: const AccountDeletionIncompleteFailure(),
      ),
    );
    return true;
  }

  /// The flow's own update may have failed; without it the next launch keeps the data of a deleted account.
  Future<bool> _recordAuthDeleted(final String? uid) async {
    if (uid == null) return false;
    try {
      await _auth.markAccountDeletionAuthDeleted(uid);
      return true;
    } catch (e) {
      debugPrint('Account deletion marker not updated: $e');
      return false;
    }
  }

  /// The marker is cleared last, so a failure here is retried on the next launch.
  Future<void> _finishLocalDeletion() async {
    await _resetLocalProfile();
    await _clearLastCloudUid();
    await _auth.clearPendingAccountDeletion();
  }

  Future<void> _runWithSyncPaused(final Future<void> Function() action) async {
    await _syncRunner.pause();
    try {
      await action();
    } finally {
      if (state.pendingCloudReplace == null) {
        _syncRunner.resume(requestImmediateSync: false);
      }
    }
  }

  void _onUserChanged(final User? user) {
    emit(state.copyWith(user: user, isLoading: false));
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
        final bool hasCloudData;
        try {
          hasCloudData = await _syncService.hasCloudData(uid);
        } catch (_) {
          await _auth.signOut();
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
      await _auth.signOut();
      rethrow;
    }
    await _setLastCloudUid(uid);
    await _syncRunner.runExclusiveSync();
    final deletionPending = (await _auth.pendingAccountDeletion())?.uid == uid;
    emit(
      state.copyWith(
        isLoading: false,
        failure: deletionPending ? const AccountDeletionIncompleteFailure() : null,
        pendingCloudReplace: null,
      ),
    );
  }

  Future<void> _prepareLocalDataForSignedInUser(final String uid) async {
    final lastCloudUid = await _getLastCloudUid();
    if (lastCloudUid == uid) return;
    final hasCloudData = await _syncService.hasCloudData(uid);

    final shouldClearLocalData = lastCloudUid != uid && (lastCloudUid != null || hasCloudData);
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

  Future<String?> _getLastCloudUid() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_lastCloudUidKey);
  }

  Future<void> _setLastCloudUid(final String uid) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastCloudUidKey, uid);
  }

  Future<void> _clearLastCloudUid() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_lastCloudUidKey);
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }
}
