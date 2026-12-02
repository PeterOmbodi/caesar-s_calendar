import 'package:caesar_puzzle/infrastructure/auth/account_deletion.dart';
import 'package:caesar_puzzle/infrastructure/auth/auth_failure.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late _Steps steps;
  late _Marker marker;

  AccountDeletionFlow flow() => AccountDeletionFlow(steps: steps, marker: marker);

  setUp(() {
    steps = _Steps();
    marker = _Marker();
  });

  group('Apple account', () {
    setUp(() => steps.providers = {appleProviderId});

    test('deletes cloud data, revokes Apple with the fresh code, then deletes the Auth user', () async {
      await flow().run();

      expect(steps.calls, ['reauthenticate', 'deleteCloudData:u1', 'revoke:code-1', 'deleteAuthUser', 'signOut']);
      expect(marker.uid, 'u1');
    });

    test('canceled identity check changes nothing', () async {
      steps.reauthError = const AuthCanceledFailure();

      await expectLater(flow().run(), throwsA(isA<AuthCanceledFailure>()));

      expect(steps.calls, ['reauthenticate']);
      expect(marker.uid, isNull);
    });

    test('a different confirmed account changes nothing', () async {
      steps.reauthUid = 'other';

      await expectLater(flow().run(), throwsA(isA<AccountDeletionWrongUserFailure>()));

      expect(steps.calls, ['reauthenticate']);
      expect(marker.uid, isNull);
    });

    test('a user-mismatch from the provider changes nothing', () async {
      steps.reauthError = const AccountDeletionWrongUserFailure();

      await expectLater(flow().run(), throwsA(isA<AccountDeletionWrongUserFailure>()));

      expect(steps.calls, ['reauthenticate']);
    });

    test('a missing Apple authorization code stops before any data is deleted', () async {
      steps.appleCodes = [null];

      await expectLater(flow().run(), throwsA(_stage(AccountDeletionStage.reauthentication)));

      expect(steps.calls, ['reauthenticate']);
      expect(marker.uid, isNull);
    });

    test('a failed cloud cleanup keeps the account and a retry finishes the deletion', () async {
      steps.cloudErrors = 1;

      await expectLater(flow().run(), throwsA(_stage(AccountDeletionStage.cloudCleanup)));
      expect(steps.calls, ['reauthenticate', 'deleteCloudData:u1']);
      expect(marker.uid, 'u1', reason: 'sync must stay blocked for partially deleted data');

      steps.calls.clear();
      await flow().run();

      expect(steps.calls, ['reauthenticate', 'deleteCloudData:u1', 'revoke:code-2', 'deleteAuthUser', 'signOut']);
    });

    test('a failed Apple revoke keeps the Auth user and a retry uses a new code', () async {
      steps.revokeErrors = 1;

      await expectLater(flow().run(), throwsA(_stage(AccountDeletionStage.appleRevoke)));
      expect(steps.calls, ['reauthenticate', 'deleteCloudData:u1', 'revoke:code-1']);

      steps.calls.clear();
      await flow().run();

      expect(steps.calls, ['reauthenticate', 'deleteCloudData:u1', 'revoke:code-2', 'deleteAuthUser', 'signOut']);
    });

    test('a failed Auth deletion is reported and can be retried', () async {
      steps.deleteUserErrors = 1;

      await expectLater(flow().run(), throwsA(_stage(AccountDeletionStage.authDeletion)));
      expect(steps.calls.last, 'deleteAuthUser');
      expect(steps.calls, isNot(contains('signOut')));

      steps.calls.clear();
      await flow().run();

      expect(steps.calls, ['reauthenticate', 'deleteCloudData:u1', 'revoke:code-2', 'deleteAuthUser', 'signOut']);
    });

    test('is refused before reauthentication where Apple access cannot be revoked', () async {
      steps.canRevoke = false;

      await expectLater(flow().run(), throwsA(isA<AccountDeletionUnsupportedFailure>()));

      expect(steps.calls, isEmpty);
      expect(marker.uid, isNull);
    });

    test('a failed marker write stops before cloud data is deleted', () async {
      marker.writeError = StateError('disk full');

      await expectLater(flow().run(), throwsA(_stage(AccountDeletionStage.preparation)));

      expect(steps.calls, ['reauthenticate']);
    });
  });

  group('Google account', () {
    setUp(() => steps.providers = {googleProviderId});

    test('never revokes Apple access', () async {
      await flow().run();

      expect(steps.calls, ['reauthenticate', 'deleteCloudData:u1', 'deleteAuthUser', 'signOut']);
    });

    test('is not blocked where Apple access cannot be revoked', () async {
      steps.canRevoke = false;

      await flow().run();

      expect(steps.calls, contains('deleteAuthUser'));
    });

    test('a provider sign-out failure after deletion is not a failure', () async {
      steps.signOutError = StateError('google offline');

      await flow().run();

      expect(steps.calls.last, 'signOut');
    });
  });

  test('without a signed-in user nothing runs', () async {
    steps.uid = null;

    await expectLater(flow().run(), throwsA(isA<AuthUnavailableFailure>()));

    expect(steps.calls, isEmpty);
  });
}

Matcher _stage(final AccountDeletionStage stage) =>
    isA<AccountDeletionFailure>().having((final f) => f.stage, 'stage', stage);

class _Steps implements AccountDeletionSteps {
  String? uid = 'u1';
  String reauthUid = 'u1';
  Set<String> providers = {};
  bool canRevoke = true;
  Object? reauthError;
  List<String?>? appleCodes;
  int cloudErrors = 0;
  int revokeErrors = 0;
  int deleteUserErrors = 0;
  Object? signOutError;
  int _reauthCount = 0;
  final calls = <String>[];

  @override
  String? get currentUid => uid;

  @override
  Set<String> get providerIds => providers;

  @override
  bool get canRevokeAppleAccess => canRevoke;

  @override
  Future<AccountReauthentication> reauthenticate() async {
    calls.add('reauthenticate');
    if (reauthError case final error?) throw error;
    final index = _reauthCount++;
    final codes = appleCodes;
    final code = codes != null ? codes[index] : 'code-${index + 1}';
    return AccountReauthentication(uid: reauthUid, appleAuthorizationCode: code);
  }

  @override
  Future<void> deleteCloudData(final String uid) async {
    calls.add('deleteCloudData:$uid');
    if (cloudErrors > 0) {
      cloudErrors--;
      throw StateError('offline');
    }
  }

  @override
  Future<void> revokeAppleAccess(final String authorizationCode) async {
    calls.add('revoke:$authorizationCode');
    if (revokeErrors > 0) {
      revokeErrors--;
      throw StateError('invalid_grant');
    }
  }

  @override
  Future<void> deleteAuthUser() async {
    calls.add('deleteAuthUser');
    if (deleteUserErrors > 0) {
      deleteUserErrors--;
      throw StateError('network-request-failed');
    }
  }

  @override
  Future<void> signOutProviderSessions() async {
    calls.add('signOut');
    if (signOutError case final error?) throw error;
  }
}

class _Marker implements AccountDeletionMarker {
  String? uid;
  Object? writeError;

  @override
  Future<String?> read() async => uid;

  @override
  Future<void> write(final String uid) async {
    if (writeError case final error?) throw error;
    this.uid = uid;
  }

  @override
  Future<void> clear() async {
    uid = null;
  }
}
