import 'dart:convert';

import 'package:caesar_puzzle/infrastructure/auth/local_profile_store.dart';
import 'package:injectable/injectable.dart';

enum LocalHistoryDecision { keep, delete }

final class DeletedAccountNotice {
  const DeletedAccountNotice({required this.uid, this.decision, this.postponedAt});

  final String uid;

  /// Set when answered; cleared with the notice once the decision is applied.
  final LocalHistoryDecision? decision;

  /// Dismissed without an answer: tabs opened before this time do not ask again, the next launch does.
  final DateTime? postponedAt;
}

/// The question about the local history of an account deleted on another device.
///
/// Browser tabs of one profile share the local database, so they share one notice. Only the tab holding the
/// `NoticeLeadership` turn asks and decides. A decision stays stored until it is applied, so the next turn or launch
/// finishes it after a closed tab.
@lazySingleton
final class DeletedAccountNotices {
  const DeletedAccountNotices(this._store);

  static const _key = 'deleted_account_notice';

  final SharedValueStore _store;

  Future<DeletedAccountNotice?> current() async {
    final raw = await _store.read(_key);
    if (raw == null) return null;
    try {
      if (jsonDecode(raw) case {'uid': final String uid} && final Map<String, Object?> data) {
        return DeletedAccountNotice(
          uid: uid,
          decision: LocalHistoryDecision.values.asNameMap()[data['decision']],
          postponedAt: switch (data['postponedAt']) {
            final int us => DateTime.fromMicrosecondsSinceEpoch(us),
            _ => null,
          },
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
    await _write(DeletedAccountNotice(uid: uid));
  }

  /// The decision to apply: an earlier stored one wins. Null when the notice for [uid] is gone.
  Future<LocalHistoryDecision?> decide(final String uid, final LocalHistoryDecision decision) async {
    final notice = await current();
    if (notice?.uid != uid) return null;
    if (notice!.decision case final decided?) return decided;
    await _write(DeletedAccountNotice(uid: uid, decision: decision));
    return decision;
  }

  Future<void> postpone(final String uid, final DateTime at) async {
    final notice = await current();
    if (notice?.uid != uid || notice!.decision != null) return;
    await _write(DeletedAccountNotice(uid: uid, postponedAt: at));
  }

  Future<void> close(final String uid) async {
    if ((await current())?.uid == uid) await _store.remove(_key);
  }

  Future<void> _write(final DeletedAccountNotice notice) => _store.write(
    _key,
    jsonEncode({
      'uid': notice.uid,
      if (notice.decision case final decision?) 'decision': decision.name,
      if (notice.postponedAt case final at?) 'postponedAt': at.microsecondsSinceEpoch,
    }),
  );
}
