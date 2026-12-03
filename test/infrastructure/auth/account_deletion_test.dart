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
      expect(marker.progress?.uid, 'u1');
      expect(marker.progress?.authDeleted, isTrue);
    });

    test('canceled identity check changes nothing', () async {
      steps.reauthError = const AuthCanceledFailure();

      await expectLater(flow().run(), throwsA(isA<AuthCanceledFailure>()));

      expect(steps.calls, ['reauthenticate']);
      expect(marker.progress, isNull);
    });

    test('a different confirmed account changes nothing', () async {
      steps.reauthUid = 'other';

      await expectLater(flow().run(), throwsA(isA<AccountDeletionWrongUserFailure>()));

      expect(steps.calls, ['reauthenticate']);
      expect(marker.progress, isNull);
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
      expect(marker.progress, isNull);
    });

    test('a failed cloud cleanup keeps the account and a retry finishes the deletion', () async {
      steps.cloudErrors = 1;

      await expectLater(flow().run(), throwsA(_stage(AccountDeletionStage.cloudCleanup)));
      expect(steps.calls, ['reauthenticate', 'deleteCloudData:u1']);
      expect(marker.progress?.uid, 'u1', reason: 'sync must stay blocked for partially deleted data');
      expect(marker.progress?.authDeleted, isFalse);

      steps.calls.clear();
      await flow().run();

      expect(steps.calls, ['reauthenticate', 'deleteCloudData:u1', 'revoke:code-2', 'deleteAuthUser', 'signOut']);
    });

    test('a failed Apple revoke keeps the Auth user and a retry uses a new code', () async {
      steps.revokeErrors = 1;

      await expectLater(flow().run(), throwsA(_stage(AccountDeletionStage.appleRevoke)));
      expect(steps.calls, ['reauthenticate', 'deleteCloudData:u1', 'revoke:code-1']);
      expect(marker.progress?.authDeleted, isFalse);

      steps.calls.clear();
      await flow().run();

      expect(steps.calls, ['reauthenticate', 'deleteCloudData:u1', 'revoke:code-2', 'deleteAuthUser', 'signOut']);
    });

    test('a failed Auth deletion is reported and can be retried', () async {
      steps.deleteUserErrors = 1;

      await expectLater(flow().run(), throwsA(_stage(AccountDeletionStage.authDeletion)));
      expect(steps.calls.last, 'deleteAuthUser');
      expect(steps.calls, isNot(contains('signOut')));
      expect(marker.progress?.authDeleted, isFalse);

      steps.calls.clear();
      await flow().run();

      expect(steps.calls, ['reauthenticate', 'deleteCloudData:u1', 'revoke:code-2', 'deleteAuthUser', 'signOut']);
    });

    test('is refused before reauthentication where Apple access cannot be revoked', () async {
      steps.canRevoke = false;

      await expectLater(flow().run(), throwsA(isA<AccountDeletionUnsupportedFailure>()));

      expect(steps.calls, isEmpty);
      expect(marker.progress, isNull);
    });

    test('a failed marker write stops before cloud data is deleted', () async {
      marker.startError = StateError('disk full');

      await expectLater(flow().run(), throwsA(_stage(AccountDeletionStage.preparation)));

      expect(steps.calls, ['reauthenticate']);
    });
  });

  test('a marker update failure after the Auth user is gone does not fail the deletion', () async {
    marker.markError = StateError('disk full');

    await flow().run();

    expect(steps.calls, ['reauthenticate', 'deleteCloudData:u1', 'deleteAuthUser', 'signOut']);
    expect(marker.progress?.authDeleted, isFalse);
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

  group('AccountDeletionRecovery', () {
    late AccountDeletionRecovery recovery;
    var resets = 0;

    Future<void> reset() async {
      resets++;
    }

    setUp(() {
      recovery = AccountDeletionRecovery(marker);
      resets = 0;
    });

    test('nothing to do without a marker', () async {
      expect(await recovery.onLaunch(null), isA<NoInterruptedAccountDeletion>());
    });

    test('a deleted Auth user without a session needs local cleanup', () async {
      marker.progress = const AccountDeletionProgress(uid: 'u1', authDeleted: true);

      expect(
        await recovery.onLaunch(null),
        isA<AccountDeletionLocalCleanupPending>().having((final p) => p.uid, 'uid', 'u1'),
      );
    });

    test('another signed-in account clears a finished marker', () async {
      marker.progress = const AccountDeletionProgress(uid: 'u1', authDeleted: true);

      expect(await recovery.onLaunch('u2'), isA<NoInterruptedAccountDeletion>());
      expect(marker.progress, isNull);
    });

    test('an account that may still exist keeps its marker when signed out or replaced', () async {
      marker.progress = const AccountDeletionProgress(uid: 'u1');

      expect(await recovery.onLaunch(null), isA<NoInterruptedAccountDeletion>());
      expect(await recovery.onLaunch('u2'), isA<NoInterruptedAccountDeletion>());
      expect(marker.progress?.uid, 'u1');
    });

    test('the same account signed in again is unfinished', () async {
      marker.progress = const AccountDeletionProgress(uid: 'u1');

      expect(await recovery.onLaunch('u1'), isA<AccountDeletionUnfinished>());
    });

    test('finishing locally resets the profile, then clears the marker', () async {
      marker.progress = const AccountDeletionProgress(uid: 'u1', authDeleted: true);

      await recovery.finishLocally('u1', reset);

      expect(resets, 1);
      expect(marker.progress, isNull);
    });

    test('a failed reset records the Auth-deleted stage so the next launch retries', () async {
      marker.progress = const AccountDeletionProgress(uid: 'u1');

      await expectLater(
        recovery.finishLocally('u1', () async => throw StateError('locked')),
        throwsA(isA<AccountDeletionFailure>().having((final f) => f.retriedOnLaunch, 'retriedOnLaunch', isTrue)),
      );
      expect(marker.progress?.authDeleted, isTrue);
    });

    test('a failed reset with an unsaved stage promises no relaunch cleanup', () async {
      marker
        ..progress = const AccountDeletionProgress(uid: 'u1')
        ..markError = StateError('disk full');

      await expectLater(
        recovery.finishLocally('u1', () async => throw StateError('locked')),
        throwsA(isA<AccountDeletionFailure>().having((final f) => f.retriedOnLaunch, 'retriedOnLaunch', isFalse)),
      );
    });

    test('a marker that cannot be removed is a failure, not a silent success', () async {
      marker
        ..progress = const AccountDeletionProgress(uid: 'u1', authDeleted: true)
        ..clearError = StateError('not removed');

      await expectLater(
        recovery.finishLocally('u1', reset),
        throwsA(isA<AccountDeletionFailure>().having((final f) => f.retriedOnLaunch, 'retriedOnLaunch', isTrue)),
      );
      expect(marker.progress?.authDeleted, isTrue);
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
  AccountDeletionProgress? progress;
  Object? startError;
  Object? markError;

  @override
  Future<AccountDeletionProgress?> read() async => progress;

  @override
  Future<void> start(final String uid) async {
    if (startError case final error?) throw error;
    progress = AccountDeletionProgress(uid: uid);
  }

  @override
  Future<void> markAuthDeleted(final String uid) async {
    if (markError case final error?) throw error;
    progress = AccountDeletionProgress(uid: uid, authDeleted: true);
  }

  Object? clearError;

  @override
  Future<void> clear() async {
    if (clearError case final error?) throw error;
    progress = null;
  }
}
