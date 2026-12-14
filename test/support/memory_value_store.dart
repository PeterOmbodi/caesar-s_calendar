import 'package:caesar_puzzle/infrastructure/auth/local_profile_store.dart';

/// One map stands for the storage shared by all browser tabs of a profile; give each tab its own instance over it.
class MemoryValueStore implements SharedValueStore {
  MemoryValueStore([final Map<String, String>? shared]) : values = shared ?? {};

  final Map<String, String> values;

  @override
  Future<String?> read(final String key) async => values[key];

  @override
  Future<void> write(final String key, final String value) async => values[key] = value;

  @override
  Future<void> remove(final String key) async => values.remove(key);
}
