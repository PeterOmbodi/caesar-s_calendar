import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';

/// Why an auth operation failed. Carries no player-facing text: the presentation layer maps each case to a
/// localized message, and the sealed hierarchy makes that mapping exhaustive.
sealed class AuthFailure {
  const AuthFailure([this.cause]);

  /// Wraps any error; [AuthFailure]s pass through unchanged.
  factory AuthFailure.from(final Object error) => switch (error) {
    final AuthFailure failure => failure,
    _ when _isNetworkError(error) => AuthNetworkFailure(error),
    _ => AuthUnknownFailure(error),
  };

  /// Diagnostic detail for logs; never shown to the player.
  final Object? cause;

  @override
  String toString() => cause == null ? '$runtimeType' : '$runtimeType($cause)';
}

enum AuthProviderKind {
  google('Google'),
  apple('Apple');

  const AuthProviderKind(this.label);

  final String label;
}

/// Firebase is disabled or the provider is not supported on this platform.
final class AuthUnavailableFailure extends AuthFailure {
  const AuthUnavailableFailure([super.cause]);
}

/// The player closed the provider's dialog; nothing is shown.
final class AuthCanceledFailure extends AuthFailure {
  const AuthCanceledFailure();
}

/// The browser blocked or closed the sign-in popup.
final class AuthPopupFailure extends AuthFailure {
  const AuthPopupFailure([super.cause]);
}

final class AuthNetworkFailure extends AuthFailure {
  const AuthNetworkFailure([super.cause]);
}

final class AuthUnknownFailure extends AuthFailure {
  const AuthUnknownFailure([super.cause]);
}

final class AuthAccountSwitchRequiredFailure extends AuthFailure {
  const AuthAccountSwitchRequiredFailure(this.providerKind, {this.credential});

  final AuthProviderKind providerKind;
  final AuthCredential? credential;
}

/// Step of account deletion that failed. Stages up to [preparation] leave everything untouched.
enum AccountDeletionStage { reauthentication, preparation, cloudCleanup, appleRevoke, authDeletion, localCleanup }

final class AccountDeletionFailure extends AuthFailure {
  const AccountDeletionFailure(this.stage, {final Object? cause}) : super(cause);

  final AccountDeletionStage stage;
}

/// The provider confirmed a different account than the one being deleted.
final class AccountDeletionWrongUserFailure extends AuthFailure {
  const AccountDeletionWrongUserFailure();
}

/// Sign in with Apple access cannot be revoked on this platform, so deletion is refused before anything changes.
final class AccountDeletionUnsupportedFailure extends AuthFailure {
  const AccountDeletionUnsupportedFailure();
}

/// A previous deletion stopped after cloud data was removed; sync stays off until the deletion is finished.
final class AccountDeletionIncompleteFailure extends AuthFailure {
  const AccountDeletionIncompleteFailure();
}

bool _isNetworkError(final Object error) => switch (error) {
  TimeoutException() => true,
  FirebaseException(:final code) => code == 'network-request-failed' || code == 'unavailable',
  _ => false,
};

AuthFailure authFailureFromWebPopupError(final Object error) {
  if (error is FirebaseAuthException) {
    if (_isWebPopupFailureCode(error.code) || _looksLikeWebPopupFailure(error.message)) {
      return const AuthPopupFailure();
    }
    return AuthFailure.from(error);
  }
  if (error is TimeoutException || _looksLikeWebPopupFailure(error.toString())) {
    return const AuthPopupFailure();
  }
  return AuthFailure.from(error);
}

bool _isWebPopupFailureCode(final String code) => switch (code) {
  'popup-blocked' || 'auth/popup-blocked' => true,
  'popup-closed-by-user' || 'auth/popup-closed-by-user' => true,
  'cancelled-popup-request' || 'auth/cancelled-popup-request' => true,
  'web-context-cancelled' || 'auth/web-context-cancelled' => true,
  _ => false,
};

bool _looksLikeWebPopupFailure(final String? message) {
  if (message == null) return false;
  final normalized = message.toLowerCase();
  return normalized.contains('popup') &&
      (normalized.contains('blocked') ||
          normalized.contains('closed') ||
          normalized.contains('cancelled') ||
          normalized.contains('canceled') ||
          normalized.contains('timeout') ||
          normalized.contains('timed out'));
}
