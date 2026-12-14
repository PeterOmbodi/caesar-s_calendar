import 'dart:async';

import 'package:caesar_puzzle/infrastructure/auth/account_session_monitor.dart';
import 'package:caesar_puzzle/infrastructure/auth/auth_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late _Auth auth;
  late AccountSessionMonitor monitor;
  late List<SessionCheck> endings;

  setUp(() {
    auth = _Auth()..user = _User('u1');
    monitor = AccountSessionMonitor.withTimings(
      auth,
      freshFor: const Duration(minutes: 1),
      timeout: const Duration(milliseconds: 100),
    );
    endings = [];
    // Delivered in a later microtask, so checks pump the event queue first.
    monitor.endings.listen(endings.add);
  });

  tearDown(() => monitor.dispose());

  test('an existing account is valid and not checked again while fresh', () async {
    expect(await monitor.verify(), isA<SessionValid>());
    expect(await monitor.verify(), isA<SessionValid>());

    expect(auth.reloads, 1);
  });

  test('a forced check asks the server again, e.g. when the app returns', () async {
    await monitor.verify();
    await monitor.verify(force: true);

    expect(auth.reloads, 2);
  });

  test('a finished check releases its slot, so the next one asks the server again', () async {
    await monitor.verify(force: true).timeout(const Duration(seconds: 1));
    await monitor.verify(force: true).timeout(const Duration(seconds: 1));

    expect(auth.reloads, 2);
  });

  test('concurrent checks share one server request', () async {
    final gate = Completer<void>();
    auth.reloadGate = gate.future;

    final checks = [monitor.verify(), monitor.verify(), monitor.verify()];
    gate.complete();

    expect(await Future.wait(checks), everyElement(isA<SessionValid>()));
    expect(auth.reloads, 1);
  });

  test("Firebase's user-not-found confirms the deletion", () async {
    auth.reloadError = FirebaseAuthException(code: 'user-not-found');

    final check = await monitor.verify();

    expect(check, isA<SessionAccountDeleted>().having((final c) => c.uid, 'uid', 'u1'));
    await pumpEventQueue();
    expect(endings, [check]);
    expect(auth.recordChecks, 0);
  });

  for (final code in ['user-disabled', 'user-token-expired', 'invalid-user-token']) {
    test('$code without a deletion record only ends the session', () async {
      auth.reloadError = FirebaseAuthException(code: code);

      expect(await monitor.verify(), isA<SessionEnded>());
      expect(auth.recordChecks, 1);
    });
  }

  test('an expired token with a deletion record is a deletion', () async {
    auth
      ..reloadError = FirebaseAuthException(code: 'user-token-expired')
      ..deletionRecord = true;

    expect(await monitor.verify(), isA<SessionAccountDeleted>());
  });

  for (final error in <Object>[
    FirebaseAuthException(code: 'network-request-failed'),
    FirebaseAuthException(code: 'too-many-requests'),
    StateError('offline'),
  ]) {
    test('$error leaves the session unverified and reports nothing', () async {
      auth.reloadError = error;

      expect(await monitor.verify(), isA<SessionUnverified>());
      await pumpEventQueue();
      expect(endings, isEmpty);
      expect(auth.user, isNotNull);
    });
  }

  test('a reload that never answers is unverified, not a deletion', () async {
    auth.reloadGate = Completer<void>().future;

    expect(await monitor.verify(), isA<SessionUnverified>());
  });

  test('the SDK dropping the user before the check is explained by the deletion record', () async {
    auth
      ..user = null
      ..deletionRecord = true;

    expect(await monitor.verify(expectedUid: 'u1'), isA<SessionAccountDeleted>());
    expect(auth.reloads, 0);
  });

  test('the SDK dropping the user during the reload is explained too', () async {
    auth
      ..dropUserOnReload = true
      ..deletionRecord = false;

    expect(await monitor.verify(), isA<SessionEnded>());
  });

  test('an unanswered record check after a lost session keeps it a plain sign-out', () async {
    auth
      ..user = null
      ..recordError = StateError('offline');

    expect(await monitor.explainLostSession('u1'), isA<SessionEnded>());
    await pumpEventQueue();
    expect(endings.single, isA<SessionEnded>());
  });

  test('a switch to another account during the check is not reported as an ending', () async {
    final gate = Completer<void>();
    auth.reloadGate = gate.future;

    final check = monitor.verify();
    auth.user = _User('u2');
    gate.complete();

    expect(await check, isA<SessionAbsent>());
    await pumpEventQueue();
    expect(endings, isEmpty);
  });

  test('a caller working for another account gets no check of the current one', () async {
    expect(await monitor.verify(expectedUid: 'u0'), isA<SessionAbsent>());
    expect(auth.reloads, 0);
  });

  test('without any account there is nothing to check', () async {
    auth.user = null;

    expect(await monitor.verify(), isA<SessionAbsent>());
  });
}

class _Auth implements AuthService {
  User? user;
  int reloads = 0;
  int recordChecks = 0;
  Object? reloadError;
  Future<void>? reloadGate;
  bool dropUserOnReload = false;
  bool deletionRecord = false;
  Object? recordError;

  @override
  User? get currentUser => user;

  @override
  Future<void> reloadCurrentUser() async {
    reloads++;
    if (reloadGate case final gate?) await gate;
    if (dropUserOnReload) user = null;
    if (reloadError case final error?) throw error;
  }

  @override
  Future<bool> hasAccountDeletionRecord(final String uid) async {
    recordChecks++;
    if (recordError case final error?) throw error;
    return deletionRecord;
  }

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}

class _User implements User {
  _User(this.uid);

  @override
  final String uid;

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}
