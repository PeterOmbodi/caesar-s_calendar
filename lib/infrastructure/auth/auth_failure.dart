import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';

/// No player-facing text here; see `AuthFailureMessage`.
sealed class AuthFailure {
  const AuthFailure([this.cause]);

  factory AuthFailure.from(final Object error) => switch (error) {
    final AuthFailure failure => failure,
    _ when _isNetworkError(error) => AuthNetworkFailure(error),
    _ => AuthUnknownFailure(error),
  };

  /// For logs only.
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

/// Firebase is off or the provider is unsupported on this platform.
final class AuthUnavailableFailure extends AuthFailure {
  const AuthUnavailableFailure([super.cause]);
}

final class AuthCanceledFailure extends AuthFailure {
  const AuthCanceledFailure();
}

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

/// Stages up to [preparation] leave everything untouched.
enum AccountDeletionStage { reauthentication, preparation, cloudCleanup, appleRevoke, authDeletion, localCleanup }

final class AccountDeletionFailure extends AuthFailure {
  const AccountDeletionFailure(this.stage, {final Object? cause, this.retriedOnLaunch = true}) : super(cause);

  final AccountDeletionStage stage;

  /// For [AccountDeletionStage.localCleanup]: false when the next launch cannot tell that the account is gone.
  final bool retriedOnLaunch;
}

final class AccountDeletionWrongUserFailure extends AuthFailure {
  const AccountDeletionWrongUserFailure();
}

/// Apple access cannot be revoked on this platform; nothing is changed.
final class AccountDeletionUnsupportedFailure extends AuthFailure {
  const AccountDeletionUnsupportedFailure();
}

/// Sync stays off until the interrupted deletion is finished.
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
