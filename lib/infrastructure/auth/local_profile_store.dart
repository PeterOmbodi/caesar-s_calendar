import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// String values shared by every browser tab of one profile; reads always see the latest write of another tab.
abstract interface class SharedValueStore {
  Future<String?> read(final String key);

  Future<void> write(final String key, final String value);

  Future<void> remove(final String key);
}

@LazySingleton(as: SharedValueStore)
final class SharedPreferencesValueStore implements SharedValueStore {
  SharedPreferencesValueStore() : _preferences = SharedPreferences.getInstance;

  @visibleForTesting
  SharedPreferencesValueStore.withPreferences(this._preferences);

  final Future<SharedPreferences> Function() _preferences;

  @override
  Future<String?> read(final String key) async {
    final preferences = await _preferences();
    // The cache of this tab misses writes of other tabs.
    await preferences.reload();
    return preferences.getString(key);
  }

  @override
  Future<void> write(final String key, final String value) async {
    if (!await (await _preferences()).setString(key, value)) throw StateError('$key was not saved');
  }

  @override
  Future<void> remove(final String key) async {
    if (!await (await _preferences()).remove(key)) throw StateError('$key was not removed');
  }
}

/// Which account the local game history belongs to.
///
/// Sync runs only for the bound UID. History kept after its account was deleted stays retained until the player
/// uploads it to another account or deletes it, so it is never imported or wiped on its own.
@lazySingleton
final class LocalProfileStore {
  const LocalProfileStore(this._store);

  /// Same key as earlier builds, so their binding carries over.
  static const _boundKey = 'last_cloud_uid';
  static const _retainedKey = 'retained_history_uid';

  final SharedValueStore _store;

  Future<String?> boundUid() => _store.read(_boundKey);

  Future<void> bind(final String uid) => _store.write(_boundKey, uid);

  /// Leaves a newer binding of another account alone.
  Future<void> unbind(final String uid) async {
    if (await boundUid() == uid) await _store.remove(_boundKey);
  }

  /// The deleted account whose history is still on this device.
  Future<String?> retainedFrom() => _store.read(_retainedKey);

  Future<void> retain(final String uid) => _store.write(_retainedKey, uid);

  Future<void> clearRetained() async {
    if (await retainedFrom() != null) await _store.remove(_retainedKey);
  }
}
