import 'dart:convert';

import 'package:caesar_puzzle/infrastructure/auth/auth_failure.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';
import 'package:shared_preferences/shared_preferences.dart';

const appleProviderId = 'apple.com';
const googleProviderId = 'google.com';

final class AccountReauthentication {
  const AccountReauthentication({required this.uid, this.appleAuthorizationCode});

  final String uid;

  /// Single-use and short-lived, so every attempt needs a fresh one.
  final String? appleAuthorizationCode;
}

abstract interface class AccountDeletionSteps {
  String? get currentUid;

  Set<String> get providerIds;

  bool get canRevokeAppleAccess;

  /// Throws [AuthCanceledFailure] or [AccountDeletionWrongUserFailure] without side effects.
  Future<AccountReauthentication> reauthenticate();

  /// Must succeed when data is already gone, so a retry can finish.
  Future<void> deleteCloudData(final String uid);

  Future<void> revokeAppleAccess(final String authorizationCode);

  Future<void> deleteAuthUser();

  Future<void> signOutProviderSessions();
}

final class AccountDeletionProgress {
  const AccountDeletionProgress({required this.uid, this.authDeleted = false, this.deleteLocalHistory});

  final String uid;

  /// Until then the account may still exist, so its local profile must be kept.
  final bool authDeleted;

  /// The player's choice in the deletion dialog. Null in markers of earlier builds, which keep the history.
  final bool? deleteLocalHistory;
}

/// Blocks sync for a UID whose deletion has started, so deleted data is not uploaded again.
abstract interface class AccountDeletionMarker {
  Future<AccountDeletionProgress?> read();

  Future<void> start(final String uid, {required final bool deleteLocalHistory});

  /// Keeps the history choice recorded by [start] for the same UID.
  Future<void> markAuthDeleted(final String uid);

  Future<void> clear();
}

@LazySingleton(as: AccountDeletionMarker)
final class SharedPreferencesAccountDeletionMarker implements AccountDeletionMarker {
  SharedPreferencesAccountDeletionMarker() : _preferences = SharedPreferences.getInstance;

  @visibleForTesting
  SharedPreferencesAccountDeletionMarker.withPreferences(this._preferences);

  static const _key = 'pending_account_deletion_uid';

  final Future<SharedPreferences> Function() _preferences;

  @override
  Future<AccountDeletionProgress?> read() async {
    final preferences = await _preferences();
    // Another browser tab may have written it.
    await preferences.reload();
    final raw = preferences.getString(_key);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded case {'uid': final String uid, 'authDeleted': final bool authDeleted}) {
        return AccountDeletionProgress(
          uid: uid,
          authDeleted: authDeleted,
          deleteLocalHistory: switch (decoded) {
            {'deleteLocalHistory': final bool choice} => choice,
            _ => null,
          },
        );
      }
    } on FormatException {
      // Earlier builds stored the bare UID.
    }
    return AccountDeletionProgress(uid: raw);
  }

  @override
  Future<void> start(final String uid, {required final bool deleteLocalHistory}) =>
      _write(AccountDeletionProgress(uid: uid, deleteLocalHistory: deleteLocalHistory));

  @override
  Future<void> markAuthDeleted(final String uid) async {
    final current = await read();
    await _write(
      AccountDeletionProgress(
        uid: uid,
        authDeleted: true,
        deleteLocalHistory: current?.uid == uid ? current?.deleteLocalHistory : null,
      ),
    );
  }

  Future<void> _write(final AccountDeletionProgress progress) async {
    final saved = await (await _preferences()).setString(
      _key,
      jsonEncode({
        'uid': progress.uid,
        'authDeleted': progress.authDeleted,
        if (progress.deleteLocalHistory case final choice?) 'deleteLocalHistory': choice,
      }),
    );
    if (!saved) throw StateError('Account deletion marker was not saved');
  }

  @override
  Future<void> clear() async {
    final removed = await (await _preferences()).remove(_key);
    if (!removed) throw StateError('Account deletion marker was not removed');
  }
}

sealed class InterruptedAccountDeletion {
  const InterruptedAccountDeletion();
}

final class NoInterruptedAccountDeletion extends InterruptedAccountDeletion {
  const NoInterruptedAccountDeletion();
}

/// The Auth user is gone but its local profile was not cleared.
final class AccountDeletionLocalCleanupPending extends InterruptedAccountDeletion {
  const AccountDeletionLocalCleanupPending(this.uid);

  final String uid;
}

/// The signed-in account is the one whose deletion stopped; sync stays off for it.
final class AccountDeletionUnfinished extends InterruptedAccountDeletion {
  const AccountDeletionUnfinished();
}

/// Reads and completes the deletion stage recorded by [AccountDeletionFlow].
final class AccountDeletionRecovery {
  const AccountDeletionRecovery(this._marker);

  final AccountDeletionMarker _marker;

  Future<InterruptedAccountDeletion> onLaunch(final String? currentUid) async {
    final pending = await _marker.read();
    if (pending == null) return const NoInterruptedAccountDeletion();
    if (pending.authDeleted) {
      if (currentUid == null) return AccountDeletionLocalCleanupPending(pending.uid);
      // Another account's sign-in already replaced the local profile.
      await _marker.clear();
      return const NoInterruptedAccountDeletion();
    }
    // Without the Auth-deleted stage the account may still exist, so its local data and the marker stay.
    return pending.uid == currentUid ? const AccountDeletionUnfinished() : const NoInterruptedAccountDeletion();
  }

  Future<bool> isPendingFor(final String uid) async => (await _marker.read())?.uid == uid;

  /// Throws [AccountDeletionFailure] with [AccountDeletionFailure.retriedOnLaunch] telling whether the next launch
  /// repeats the cleanup.
  Future<void> finishLocally(
    final String uid,
    final Future<void> Function({required bool deleteHistory}) resetLocalProfile,
  ) async {
    try {
      final pending = await _marker.read();
      await resetLocalProfile(deleteHistory: pending?.uid == uid && pending?.deleteLocalHistory == true);
      await _marker.clear();
    } catch (e) {
      throw AccountDeletionFailure(
        AccountDeletionStage.localCleanup,
        cause: e,
        retriedOnLaunch: await _recordAuthDeleted(uid),
      );
    }
  }

  /// The flow's own update may have failed; without it the next launch keeps the data of a deleted account.
  Future<bool> _recordAuthDeleted(final String uid) async {
    try {
      await _marker.markAuthDeleted(uid);
      return true;
    } catch (e) {
      debugPrint('Account deletion marker not updated: $e');
      return false;
    }
  }
}

/// Until the Auth user is deleted, stops at the first failed step and keeps the account; a retry starts with a fresh
/// reauthentication. Failures after that are only logged, and [AccountDeletionRecovery] finishes the local part.
final class AccountDeletionFlow {
  const AccountDeletionFlow({required this.steps, required this.marker});

  final AccountDeletionSteps steps;
  final AccountDeletionMarker marker;

  /// [deleteLocalHistory] is recorded before any irreversible step, so a relaunch after a crash follows it.
  Future<void> run({final bool deleteLocalHistory = false, final String? expectedUid}) async {
    final uid = steps.currentUid;
    if (uid == null) throw const AuthUnavailableFailure('No signed-in user to delete');
    if (expectedUid != null && uid != expectedUid) throw const AccountDeletionWrongUserFailure();

    final revokesApple = steps.providerIds.contains(appleProviderId);
    if (revokesApple && !steps.canRevokeAppleAccess) throw const AccountDeletionUnsupportedFailure();

    final confirmed = await _guard(AccountDeletionStage.reauthentication, steps.reauthenticate);
    if (confirmed.uid != uid) throw const AccountDeletionWrongUserFailure();
    final appleCode = revokesApple ? _requireAppleCode(confirmed) : null;

    _ensureSameUser(uid, AccountDeletionStage.preparation);
    await _guard(
      AccountDeletionStage.preparation,
      () => marker.start(uid, deleteLocalHistory: deleteLocalHistory),
    );
    // Another browser tab can sign in to another account meanwhile, so each irreversible step checks the account.
    // Security rules reject cleanup once the Auth user is deleted.
    _ensureSameUser(uid, AccountDeletionStage.cloudCleanup);
    await _guard(AccountDeletionStage.cloudCleanup, () => steps.deleteCloudData(uid));
    if (appleCode != null) {
      final code = appleCode;
      _ensureSameUser(uid, AccountDeletionStage.appleRevoke);
      await _guard(AccountDeletionStage.appleRevoke, () => steps.revokeAppleAccess(code));
    }
    _ensureSameUser(uid, AccountDeletionStage.authDeletion);
    await _guard(AccountDeletionStage.authDeletion, steps.deleteAuthUser);

    // The account is already deleted, so these failures are only logged; the caller clears local data next.
    try {
      await marker.markAuthDeleted(uid);
    } catch (e) {
      debugPrint('Account deletion marker not updated: $e');
    }
    try {
      await steps.signOutProviderSessions();
    } catch (e) {
      debugPrint('Provider sign-out after account deletion failed: $e');
    }
  }

  /// Before [stage]. Once cloud data is deleted, the player is told that and asked to delete the account again.
  void _ensureSameUser(final String uid, final AccountDeletionStage stage) {
    if (steps.currentUid == uid) return;
    switch (stage) {
      case AccountDeletionStage.reauthentication ||
          AccountDeletionStage.preparation ||
          AccountDeletionStage.cloudCleanup:
        throw const AccountDeletionWrongUserFailure();
      case AccountDeletionStage.appleRevoke || AccountDeletionStage.authDeletion || AccountDeletionStage.localCleanup:
        throw AccountDeletionFailure(stage, cause: StateError('Another account was signed in during the deletion'));
    }
  }

  static String _requireAppleCode(final AccountReauthentication confirmed) {
    final code = confirmed.appleAuthorizationCode;
    if (code == null || code.isEmpty) {
      throw AccountDeletionFailure(
        AccountDeletionStage.reauthentication,
        cause: StateError('Apple returned no authorization code'),
      );
    }
    return code;
  }

  static Future<T> _guard<T>(final AccountDeletionStage stage, final Future<T> Function() action) async {
    try {
      return await action();
    } on AuthFailure {
      rethrow;
    } catch (e) {
      debugPrint('Account deletion failed at ${stage.name}: $e');
      throw AccountDeletionFailure(stage, cause: e);
    }
  }
}
