import 'package:caesar_puzzle/application/contracts/puzzle_history_repository.dart';
import 'package:caesar_puzzle/application/puzzle_history_use_case.dart';
import 'package:caesar_puzzle/infrastructure/auth/deleted_account_notice.dart';
import 'package:caesar_puzzle/infrastructure/auth/local_profile_store.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_service.dart';
import 'package:injectable/injectable.dart';

/// The local game history and the account it belongs to: binding, keeping it after a deletion, uploading it to
/// another account and clearing it. Callers pause sync around these changes.
@lazySingleton
class LocalHistoryCoordinator {
  const LocalHistoryCoordinator(this._history, this._useCase, this._sync, this._profile, this._notices);

  final PuzzleHistoryRepository _history;
  final PuzzleHistoryUseCase _useCase;
  final SyncService _sync;
  final LocalProfileStore _profile;
  final DeletedAccountNotices _notices;

  Future<String?> retainedFrom() => _profile.retainedFrom();

  Future<bool> isBoundTo(final String uid) async => await _profile.boundUid() == uid;

  /// After a sign-out the history stays bound, so signing in to the same account continues it.
  Future<void> keepBoundAfterSignOut(final String uid) async {
    if (await _profile.retainedFrom() == null) await _profile.bind(uid);
  }

  Future<void> finishDeletionOf(final String uid, {required final bool deleteHistory}) async {
    final ownsHistory = await _profile.boundUid() == uid || await _profile.retainedFrom() == uid;
    if (deleteHistory) {
      if (ownsHistory) await _clear();
      if (await _profile.retainedFrom() == uid) await _profile.clearRetained();
    } else if (ownsHistory) {
      await _profile.retain(uid);
    }
    await _sync.clearAllSyncCheckpoints();
    await _profile.unbind(uid);
  }

  /// Retained first: after a crash the history can then be neither imported by nor wiped for another account.
  Future<void> detachFrom(final String uid) async {
    await _profile.retain(uid);
    await _sync.clearAllSyncCheckpoints();
    await _profile.unbind(uid);
  }

  /// [mayHaveBeenDeleted] guards the history still bound to another account: without it, signing in to [uid] would
  /// replace the history of a deleted account without asking. A started deletion is enough: the player is then
  /// asked, which is safe either way. Nothing changes once [uid] is no longer signed in.
  Future<bool> needsDecisionBeforeSignIn(
    final String uid, {
    required final bool Function() stillSignedIn,
    required final Future<bool> Function(String boundUid) mayHaveBeenDeleted,
  }) async {
    final bound = await _profile.boundUid();
    if (bound != null && bound != uid && await mayHaveBeenDeleted(bound)) {
      if (!stillSignedIn()) return false;
      await detachFrom(bound);
    }
    final kept = await _profile.retainedFrom();
    if (kept == null) return false;
    final hasSessions = await _history.hasAnyLocalSessions();
    if (!stillSignedIn()) return false;
    if (!hasSessions) {
      await _release(kept);
      return false;
    }
    return true;
  }

  /// False, with the history still kept, when [uid] was signed out meanwhile, e.g. by a sign-in in another tab.
  /// The rows stay queued for upload, which is harmless: sync stays off until the history is bound again.
  Future<bool> uploadKeptTo(final String uid, {required final bool Function() stillSignedIn}) async {
    final kept = await _profile.retainedFrom();
    if (kept == null) return false;
    await _history.markAllLocalDataForUpload();
    await _sync.clearAllSyncCheckpoints();
    if (!stillSignedIn()) return false;
    // Bound before released: until released, sync stays off and the question returns after a crash.
    await _profile.bind(uid);
    await _release(kept);
    return true;
  }

  /// False, with the history still kept, when the player signed out before the clearing: another tab may still
  /// upload it. A started clearing is finished for the kept history, so no marker outlives deleted rows; false then
  /// only tells the caller not to continue a sign-in that is no longer current.
  Future<bool> discardKept({required final bool Function() stillSignedIn}) async {
    final kept = await _profile.retainedFrom();
    if (kept == null || !stillSignedIn()) return false;
    await _clear();
    await _release(kept);
    return stillSignedIn();
  }

  /// Applying twice is harmless, so another tab or launch may finish what a closed one started.
  Future<void> applyDecision(final String uid, final LocalHistoryDecision decision) async {
    // History handed over to another account is not this question's to delete.
    final stillRetained = await _profile.retainedFrom() == uid && await _profile.boundUid() == null;
    if (decision == LocalHistoryDecision.delete && stillRetained) {
      await _clear();
      await _profile.clearRetained();
    }
    await _notices.close(uid);
  }

  Future<bool> wouldReplaceWithCloudData(final String uid) async =>
      await _sync.hasCloudData(uid) && await _history.hasAnyLocalSessions();

  /// Until this succeeds, a sync could upload another account's history into [uid]. False, with nothing changed,
  /// when [uid] is no longer signed in by the time the history would be cleared: it may belong to the new account.
  Future<bool> prepareFor(final String uid, {required final bool Function() stillSignedIn}) async {
    // Kept history is neither imported nor wiped here; the player decides about it first.
    if (await _profile.retainedFrom() != null) throw StateError('Kept history has no decision yet');
    final bound = await _profile.boundUid();
    if (bound == uid) return true;
    final replace = bound != null || await _sync.hasCloudData(uid);
    if (!stillSignedIn()) return false;
    if (replace) await _clear();
    await _sync.clearAllSyncCheckpoints();
    return true;
  }

  Future<void> bind(final String uid) => _profile.bind(uid);

  Future<void> _clear() async {
    await _history.clearLocalData();
    _useCase.resetSession();
  }

  /// Only the marker of [kept]: another tab may have kept another history meanwhile.
  Future<void> _release(final String kept) async {
    if (await _profile.retainedFrom() == kept) await _profile.clearRetained();
    await _notices.close(kept);
  }
}
