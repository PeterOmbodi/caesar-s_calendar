import 'dart:async';

import 'package:caesar_puzzle/infrastructure/auth/auth_failure.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('authFailureFromWebPopupError', () {
    test('reports a blocked sign-in window as a popup failure', () {
      final failure = authFailureFromWebPopupError(FirebaseAuthException(code: 'popup-blocked'));

      expect(failure, isA<AuthPopupFailure>());
    });

    test('treats a popup closed before sign-in completes the same way', () {
      final failure = authFailureFromWebPopupError(FirebaseAuthException(code: 'popup-closed-by-user'));

      expect(failure, isA<AuthPopupFailure>());
    });

    test('treats a popup that times out the same way', () {
      final failure = authFailureFromWebPopupError(TimeoutException('Timed out waiting for sign-in popup'));

      expect(failure, isA<AuthPopupFailure>());
    });

    test('classifies other Firebase errors and keeps them as the cause', () {
      final error = FirebaseAuthException(code: 'network-request-failed', message: 'Network error');

      final failure = authFailureFromWebPopupError(error);

      expect(failure, isA<AuthNetworkFailure>());
      expect(failure.cause, same(error));
    });
  });

  group('AuthFailure.from', () {
    test('passes auth failures through unchanged', () {
      const failure = AccountDeletionWrongUserFailure();

      expect(AuthFailure.from(failure), same(failure));
    });

    test('recognises network errors', () {
      expect(AuthFailure.from(TimeoutException('slow')), isA<AuthNetworkFailure>());
      expect(
        AuthFailure.from(FirebaseException(plugin: 'cloud_firestore', code: 'unavailable')),
        isA<AuthNetworkFailure>(),
      );
    });

    test('wraps anything else as unknown with the original cause', () {
      final error = StateError('boom');

      final failure = AuthFailure.from(error);

      expect(failure, isA<AuthUnknownFailure>());
      expect(failure.cause, same(error));
    });
  });
}
