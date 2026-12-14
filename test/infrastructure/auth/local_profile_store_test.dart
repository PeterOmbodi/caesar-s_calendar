import 'package:caesar_puzzle/infrastructure/auth/local_profile_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/memory_value_store.dart';

void main() {
  late MemoryValueStore store;
  late LocalProfileStore profile;

  setUp(() {
    store = MemoryValueStore();
    profile = LocalProfileStore(store);
  });

  test('keeps the binding of earlier builds', () async {
    store.values['last_cloud_uid'] = 'u1';

    expect(await profile.boundUid(), 'u1');
  });

  test('unbinding an old account leaves a newer binding alone', () async {
    await profile.bind('u2');

    await profile.unbind('u1');

    expect(await profile.boundUid(), 'u2');
  });

  test('retained history survives a relaunch until cleared', () async {
    await profile.retain('u1');

    expect(await LocalProfileStore(store).retainedFrom(), 'u1');

    await profile.clearRetained();

    expect(await profile.retainedFrom(), isNull);
  });

  test('SharedPreferences values are read fresh, as written by another tab', () async {
    SharedPreferences.setMockInitialValues({'last_cloud_uid': 'u1'});
    final preferences = SharedPreferencesValueStore();
    expect(await preferences.read('last_cloud_uid'), 'u1');

    SharedPreferences.setMockInitialValues({'last_cloud_uid': 'u2'});

    expect(await preferences.read('last_cloud_uid'), 'u2');
  });
}
