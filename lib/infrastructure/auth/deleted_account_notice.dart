import 'dart:convert';
import 'dart:math' as math;

import 'package:caesar_puzzle/infrastructure/auth/local_profile_store.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

enum LocalHistoryDecision { keep, delete }

final class DeletedAccountNotice {
  const DeletedAccountNotice({required this.uid, this.decision});

  final String uid;

  /// Set once any tab has decided; cleared with the notice after the decision is applied.
  final LocalHistoryDecision? decision;
}

/// The question about the local history of an account deleted on another device.
///
/// Browser tabs of one profile share the local database, so they share one notice and agree on one decision: a tab
/// claims the decision, waits for concurrent claims to settle and then follows whichever claim was stored last.
/// A decision stays stored until it is applied, so another tab or the next launch finishes it after a closed tab.
@lazySingleton
final class DeletedAccountNotices {
  DeletedAccountNotices(this._store) : _settle = const Duration(milliseconds: 400);

  @visibleForTesting
  DeletedAccountNotices.withSettle(this._store, this._settle);

  static const _key = 'deleted_account_notice';

  final SharedValueStore _store;
  final Duration _settle;
  final _random = math.Random();

  Future<DeletedAccountNotice?> current() async {
    final raw = await _store.read(_key);
    if (raw == null) return null;
    try {
      if (jsonDecode(raw) case {'uid': final String uid} && final Map<String, Object?> data) {
        return DeletedAccountNotice(
          uid: uid,
          decision: LocalHistoryDecision.values.asNameMap()[data['decision']],
        );
      }
    } on FormatException {
      // Unreadable: treated as no notice, so nothing is deleted.
    }
    return null;
  }

  /// Keeps a notice that already exists for [uid], including its decision.
  Future<void> open(final String uid) async {
    if ((await current())?.uid == uid) return;
    await _store.write(_key, jsonEncode({'uid': uid}));
  }

  /// The decision every tab follows, or null when the notice for [uid] is gone (answered and applied, or replaced).
  Future<LocalHistoryDecision?> decide(final String uid, final LocalHistoryDecision decision) async {
    final notice = await current();
    if (notice?.uid != uid) return null;
    if (notice!.decision case final decided?) return decided;
    await _store.write(
      _key,
      jsonEncode({'uid': uid, 'decision': decision.name, 'claim': _random.nextInt(1 << 30)}),
    );
    await Future<void>.delayed(_settle);
    final settled = await current();
    return settled?.uid == uid ? settled!.decision : null;
  }

  Future<void> close(final String uid) async {
    if ((await current())?.uid == uid) await _store.remove(_key);
  }
}
