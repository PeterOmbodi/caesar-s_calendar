import 'dart:async';
import 'dart:math' as math;

import 'package:caesar_puzzle/infrastructure/achievements/public_profile_service.dart';
import 'package:caesar_puzzle/infrastructure/auth/account_session_monitor.dart';
import 'package:caesar_puzzle/infrastructure/auth/auth_service.dart';
import 'package:caesar_puzzle/infrastructure/auth/local_profile_store.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_service.dart';
import 'package:caesar_puzzle/infrastructure/sync/sync_status_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:injectable/injectable.dart';

@lazySingleton
class SyncRunner {
  SyncRunner(this._auth, this._sync, this._publicProfile, this._status, this._profile, this._session);

  final AuthService _auth;
  final SyncService _sync;
  final PublicProfileService _publicProfile;
  final SyncStatusService _status;
  final LocalProfileStore _profile;
  final AccountSessionMonitor _session;

  AppLifecycleListener? _lifecycleListener;
  bool _running = false;
  bool _suspended = false;
  bool _pendingSync = false;
  bool _pendingProfilePublish = false;
  Timer? _retryTimer;
  int _failures = 0;
  bool _recheckSession = false;

  @visibleForTesting
  static List<Duration> retryDelays = const [
    Duration(seconds: 10),
    Duration(seconds: 30),
    Duration(minutes: 1),
    Duration(minutes: 5),
  ];

  void start({final bool requestImmediateSync = true}) {
    _lifecycleListener ??= AppLifecycleListener(onStateChange: _onLifecycleChanged);
    if (requestImmediateSync) {
      requestSync();
    }
  }

  void stop() {
    _lifecycleListener?.dispose();
    _lifecycleListener = null;
    _cancelRetry();
  }

  void requestSync() {
    if (_suspended || !_auth.isAvailable || _auth.currentUser == null) return;
    _pendingSync = true;
    unawaited(_drainQueue());
  }

  void publishProfileNow() {
    if (_suspended || !_auth.isAvailable || _auth.currentUser == null) return;
    _pendingProfilePublish = true;
    unawaited(_drainQueue());
  }

  Future<void> pause() async {
    _suspended = true;
    _cancelRetry();
    _pendingSync = false;
    _pendingProfilePublish = false;
    while (_running) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  void resume({final bool requestImmediateSync = true}) {
    _suspended = false;
    if (requestImmediateSync) {
      requestSync();
    }
  }

  Future<void> runExclusiveSync() async {
    if (!_suspended || _running) {
      throw StateError('Exclusive sync requires a paused, idle SyncRunner.');
    }
    final uid = _auth.currentUser?.uid;
    if (uid == null || await _isBlocked(uid) || !await _sessionAllowsWrites(uid)) return;

    _status.setSyncing();
    try {
      await _sync.syncOnce();
      await _publicProfile.publishNow();
      _status.setSuccess();
    } catch (e) {
      _status.setError(e);
      _scheduleRetry();
    }
  }

  Future<void> _drainQueue() async {
    if (_running || _suspended) return;
    _running = true;
    try {
      final uid = _auth.currentUser?.uid;
      if (uid == null || await _isBlocked(uid)) {
        _pendingSync = false;
        _pendingProfilePublish = false;
        return;
      }
      if (!await _sessionAllowsWrites(uid)) return;
      // Writes of a previous account must not continue under the next one.
      while (!_suspended && _auth.currentUser?.uid == uid && (_pendingSync || _pendingProfilePublish)) {
        final shouldSync = _pendingSync;
        final shouldPublishProfile = _pendingProfilePublish;
        _pendingSync = false;
        _pendingProfilePublish = false;

        _status.setSyncing();
        if (shouldSync) {
          await _sync.syncOnce();
        }
        // Synced sessions from other devices can change leaderboard results.
        if (shouldSync || shouldPublishProfile) {
          await _publicProfile.publishNow();
        }
        _status.setSuccess();
        _cancelRetry();
      }
    } catch (e) {
      debugPrint('Sync failed: $e');
      // Refused writes can mean a deletion of this account on another device.
      if (e is FirebaseException && e.code == 'permission-denied') _recheckSession = true;
      _status.setError(e);
      _scheduleRetry();
    } finally {
      _running = false;
    }
  }

  /// An interrupted deletion of [uid], local history that belongs to no account or another one, or history kept
  /// from a deleted account that the player has not yet decided about.
  Future<bool> _isBlocked(final String uid) async =>
      await _auth.isSyncBlockedByAccountDeletion() ||
      await _profile.boundUid() != uid ||
      await _profile.retainedFrom() != null;

  /// Offline, the queued work waits for the next retry; for an ended session it is dropped.
  Future<bool> _sessionAllowsWrites(final String uid) async {
    final force = _recheckSession;
    _recheckSession = false;
    switch (await _session.verify(expectedUid: uid, force: force)) {
      case SessionValid():
        return true;
      case SessionUnverified():
        _scheduleRetry();
        return false;
      case SessionAbsent() || SessionAccountDeleted() || SessionEnded():
        _pendingSync = false;
        _pendingProfilePublish = false;
        _cancelRetry();
        return false;
    }
  }

  void _scheduleRetry() {
    _retryTimer?.cancel();
    _retryTimer = Timer(retryDelays[math.min(_failures, retryDelays.length - 1)], requestSync);
    _failures++;
  }

  void _cancelRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _failures = 0;
  }

  void _onLifecycleChanged(final AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // The account may have been deleted on another device meanwhile.
      _recheckSession = true;
      requestSync();
    }
  }

  Future<void> dispose() async {
    stop();
  }
}
