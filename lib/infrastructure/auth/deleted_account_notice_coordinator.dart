import 'dart:async';

import 'package:caesar_puzzle/infrastructure/auth/deleted_account_notice.dart';
import 'package:caesar_puzzle/infrastructure/auth/local_history_coordinator.dart';
import 'package:caesar_puzzle/infrastructure/auth/notice_leadership.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_runner.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

/// Asks this tab's player about the history of an account deleted on another device, when it is this tab's turn.
///
/// One instance per app instance: it holds this tab's turn, its launch time and the polling of the open question.
@injectable
class DeletedAccountNoticeCoordinator {
  DeletedAccountNoticeCoordinator(this._notices, this._leadership, this._history, this._sync)
    : _pollInterval = const Duration(seconds: 1);

  @visibleForTesting
  DeletedAccountNoticeCoordinator.withPollInterval(
    this._notices,
    this._leadership,
    this._history,
    this._sync,
    this._pollInterval,
  );

  final DeletedAccountNotices _notices;
  final NoticeLeadership _leadership;
  final LocalHistoryCoordinator _history;
  final SyncRunner _sync;

  /// How often the open question checks whether it was settled elsewhere, e.g. by a sign-in in another tab.
  final Duration _pollInterval;

  final DateTime _launchedAt = DateTime.now();

  // Synchronous, so the auth state follows within the call that changes the question.
  final _asked = StreamController<String?>.broadcast(sync: true);
  String? _waitingFor;
  String? _current;
  Timer? _poll;

  /// This tab's turn; completing it lets the next waiting tab ask.
  Completer<void>? _turn;
  bool _disposed = false;

  /// The account asked about in this tab, or null when no question is shown.
  Stream<String?> get asked => _asked.stream;

  bool isHandling(final String uid) => _current == uid || _waitingFor == uid;

  Future<void> open(final String uid) => _notices.open(uid);

  /// A question left open, or a decision that a closed tab or a killed app did not apply.
  Future<void> resume() async {
    if ((await _notices.current())?.uid case final uid?) ask(uid);
  }

  /// Waits for this tab's turn, so that one tab of the browser asks at a time.
  void ask(final String uid) {
    if (_waitingFor == uid) return;
    _waitingFor = uid;
    unawaited(
      _leadership
          .runExclusive(() => _askDuringTurn(uid))
          .catchError((final Object e) => debugPrint('Deleted account question failed: $e'))
          .whenComplete(() {
            if (_waitingFor == uid) _waitingFor = null;
          }),
    );
  }

  /// Throws when the decision cannot be stored or applied; the turn ends either way.
  Future<void> answer(final LocalHistoryDecision decision) async {
    final uid = _current;
    if (uid == null) return;
    _show(null);
    try {
      final decided = await _notices.decide(uid, decision);
      if (decided != null) await _whileSyncPaused(() => _history.applyDecision(uid, decided));
    } finally {
      _endTurn();
    }
  }

  /// Nothing is deleted; tabs opened before now do not ask again, the next launch does.
  Future<void> postpone() async {
    final uid = _current;
    _show(null);
    try {
      if (uid != null) await _notices.postpone(uid, DateTime.now());
    } catch (e) {
      debugPrint('Deleted account notice not postponed: $e');
    } finally {
      _endTurn();
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _show(null);
    _endTurn();
    await _asked.close();
  }

  /// Holds the turn until the question is answered, postponed or settled elsewhere.
  Future<void> _askDuringTurn(final String uid) async {
    if (_disposed) return;
    final notice = await _notices.current();
    if (notice == null || notice.uid != uid) return;
    if (notice.decision case final decision?) {
      await _whileSyncPaused(() => _history.applyDecision(uid, decision));
      return;
    }
    if (notice.postponedAt case final at? when !at.isBefore(_launchedAt)) return;
    if (await _history.retainedFrom() != uid) {
      await _notices.close(uid);
      return;
    }
    if (_disposed) return;
    final turn = _turn = Completer<void>();
    _show(uid);
    _poll = Timer.periodic(_pollInterval, (_) => unawaited(_checkSettled(uid)));
    await turn.future;
  }

  /// Signing in with upload or deletion of the kept history closes the notice, also in another tab.
  Future<void> _checkSettled(final String uid) async {
    if (_current != uid) return;
    try {
      if ((await _notices.current())?.uid == uid) return;
      _show(null);
      _endTurn();
    } catch (e) {
      debugPrint('Deleted account notice check failed: $e');
    }
  }

  void _show(final String? uid) {
    if (uid == null) {
      _poll?.cancel();
      _poll = null;
    }
    if (_current == uid) return;
    _current = uid;
    if (!_asked.isClosed) _asked.add(uid);
  }

  void _endTurn() {
    final turn = _turn;
    _turn = null;
    if (turn != null && !turn.isCompleted) turn.complete();
  }

  Future<void> _whileSyncPaused(final Future<void> Function() action) async {
    await _sync.pause();
    try {
      await action();
    } finally {
      // Sync itself stays off for history that belongs to no account, so resuming here is safe.
      _sync.resume(requestImmediateSync: false);
    }
  }
}
