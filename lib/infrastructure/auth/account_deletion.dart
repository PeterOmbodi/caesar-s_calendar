import 'package:caesar_puzzle/infrastructure/auth/auth_failure.dart';
import 'package:flutter/foundation.dart';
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

/// Blocks sync for a UID whose deletion has started, so deleted data is not uploaded again.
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

/// Stops at the first failed step and keeps the account; a retry starts with a fresh reauthentication.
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
    // Security rules reject cleanup once the Auth user is deleted.
    await _guard(AccountDeletionStage.cloudCleanup, () => steps.deleteCloudData(uid));
    if (appleCode != null) {
      final code = appleCode;
      await _guard(AccountDeletionStage.appleRevoke, () => steps.revokeAppleAccess(code));
    }
    await _guard(AccountDeletionStage.authDeletion, steps.deleteAuthUser);

    try {
      await steps.signOutProviderSessions();
    } catch (e) {
      // The account is already deleted.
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
