import 'package:caesar_puzzle/infrastructure/auth/account_deletion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'pending_account_deletion_uid';

void main() {
  late _Preferences preferences;
  late SharedPreferencesAccountDeletionMarker marker;

  setUp(() {
    preferences = _Preferences();
    marker = SharedPreferencesAccountDeletionMarker.withPreferences(() async => preferences);
  });

  test('round-trips both stages', () async {
    await marker.start('u1', deleteLocalHistory: false);
    expect(
      await marker.read(),
      isA<AccountDeletionProgress>().having((final p) => p.authDeleted, 'authDeleted', isFalse),
    );

    await marker.markAuthDeleted('u1');
    final progress = await marker.read();

    expect(progress?.uid, 'u1');
    expect(progress?.authDeleted, isTrue);
  });

  test('keeps the history choice through the Auth-deleted stage', () async {
    await marker.start('u1', deleteLocalHistory: true);
    await marker.markAuthDeleted('u1');

    final progress = await marker.read();

    expect(progress?.authDeleted, isTrue);
    expect(progress?.deleteLocalHistory, isTrue);
  });

  test('a marker of build 58 has no choice, which keeps the history', () async {
    preferences.values[_key] = '{"uid":"u1","authDeleted":true}';

    expect((await marker.read())?.deleteLocalHistory, isNull);
  });

  test('reads what another browser tab wrote', () async {
    await marker.read();

    expect(preferences.reloads, 1);
  });

  test('reads a bare UID from earlier builds as not yet deleted', () async {
    preferences.values[_key] = 'u1';

    final progress = await marker.read();

    expect(progress?.uid, 'u1');
    expect(progress?.authDeleted, isFalse);
  });

  test('reads unexpected JSON as a bare value instead of failing', () async {
    preferences.values[_key] = '{"uid": 1}';

    expect((await marker.read())?.authDeleted, isFalse);
  });

  test('clear removes the stored stage', () async {
    await marker.markAuthDeleted('u1');

    await marker.clear();

    expect(await marker.read(), isNull);
  });

  test('throws when the stage is not saved', () async {
    preferences.setResult = false;

    await expectLater(marker.start('u1', deleteLocalHistory: false), throwsStateError);
    await expectLater(marker.markAuthDeleted('u1'), throwsStateError);
  });

  test('throws when the stage is not removed', () async {
    await marker.markAuthDeleted('u1');
    preferences.removeResult = false;

    await expectLater(marker.clear(), throwsStateError);
  });
}

class _Preferences implements SharedPreferences {
  final values = <String, String>{};
  bool setResult = true;
  bool removeResult = true;
  int reloads = 0;

  @override
  Future<void> reload() async {
    reloads++;
  }

  @override
  String? getString(final String key) => values[key];

  @override
  Future<bool> setString(final String key, final String value) async {
    if (setResult) values[key] = value;
    return setResult;
  }

  @override
  Future<bool> remove(final String key) async {
    if (removeResult) values.remove(key);
    return removeResult;
  }

  @override
  dynamic noSuchMethod(final Invocation invocation) => super.noSuchMethod(invocation);
}
