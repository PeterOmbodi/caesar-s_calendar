import 'package:caesar_puzzle/infrastructure/auth/auth_failure.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const appleProviderId = 'apple.com';
const googleProviderId = 'google.com';

/// Result of the fresh sign-in that authorizes deletion.
final class AccountReauthentication {
  const AccountReauthentication({required this.uid, this.appleAuthorizationCode});

  final String uid;

  /// Single-use code from Apple, valid for a few minutes; required to revoke Sign in with Apple access.
  final String? appleAuthorizationCode;
}

/// Platform operations used by [AccountDeletionFlow].
abstract interface class AccountDeletionSteps {
  String? get currentUid;

  Set<String> get providerIds;

  /// Whether Sign in with Apple access can be revoked from this client.
  bool get canRevokeAppleAccess;

  /// Throws [AuthCanceledFailure] when the player cancels and [AccountDeletionWrongUserFailure] for another account.
  Future<AccountReauthentication> reauthenticate();

  /// Must tolerate already missing data, so a retry can finish an interrupted cleanup.
  Future<void> deleteCloudData(final String uid);

  Future<void> revokeAppleAccess(final String authorizationCode);

  Future<void> deleteAuthUser();

  Future<void> signOutProviderSessions();
}

/// Persists the UID whose deletion has started, so sync cannot upload the deleted data again.
abstract interface class AccountDeletionMarker {
  Future<String?> read();

  Future<void> write(final String uid);

  Future<void> clear();
}

final class SharedPreferencesAccountDeletionMarker implements AccountDeletionMarker {
  const SharedPreferencesAccountDeletionMarker();

  static const _key = 'pending_account_deletion_uid';

  @override
  Future<String?> read() async => (await SharedPreferences.getInstance()).getString(_key);

  @override
  Future<void> write(final String uid) async {
    final saved = await (await SharedPreferences.getInstance()).setString(_key, uid);
    if (!saved) throw StateError('Account deletion marker was not saved');
  }

  @override
  Future<void> clear() async {
    await (await SharedPreferences.getInstance()).remove(_key);
  }
}

/// Deletes the signed-in account: reauthentication, cloud data, Apple revoke, then the Firebase Auth user.
///
/// Every failure is reported as an [AuthFailure]; nothing after a failed step runs, so the account survives and a
/// retry starts again with a fresh reauthentication. The local profile is cleared by the caller afterwards.
final class AccountDeletionFlow {
  const AccountDeletionFlow({required this.steps, required this.marker});

  final AccountDeletionSteps steps;
  final AccountDeletionMarker marker;

  Future<void> run() async {
    final uid = steps.currentUid;
    if (uid == null) throw const AuthUnavailableFailure('No signed-in user to delete');

    final revokesApple = steps.providerIds.contains(appleProviderId);
    if (revokesApple && !steps.canRevokeAppleAccess) throw const AccountDeletionUnsupportedFailure();

    final confirmed = await _guard(AccountDeletionStage.reauthentication, steps.reauthenticate);
    if (confirmed.uid != uid) throw const AccountDeletionWrongUserFailure();
    final appleCode = revokesApple ? _requireAppleCode(confirmed) : null;

    await _guard(AccountDeletionStage.preparation, () => marker.write(uid));
    // Cloud data first: once the user is deleted, security rules reject the cleanup.
    await _guard(AccountDeletionStage.cloudCleanup, () => steps.deleteCloudData(uid));
    if (appleCode != null) {
      final code = appleCode;
      await _guard(AccountDeletionStage.appleRevoke, () => steps.revokeAppleAccess(code));
    }
    await _guard(AccountDeletionStage.authDeletion, steps.deleteAuthUser);

    try {
      await steps.signOutProviderSessions();
    } catch (e) {
      // The account is gone; a stale provider session must not turn that into a failure.
      debugPrint('Provider sign-out after account deletion failed: $e');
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
