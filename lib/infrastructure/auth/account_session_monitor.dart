import 'dart:async';

import 'package:caesar_puzzle/infrastructure/auth/auth_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

sealed class SessionCheck {
  const SessionCheck();
}

final class SessionValid extends SessionCheck {
  const SessionValid();
}

final class SessionAbsent extends SessionCheck {
  const SessionAbsent();
}

/// The server could not be asked; offline play continues and cloud writes wait.
final class SessionUnverified extends SessionCheck {
  const SessionUnverified();
}

/// Firebase reported the user as gone, or the session vanished while a deletion record exists.
final class SessionAccountDeleted extends SessionCheck {
  const SessionAccountDeleted(this.uid);

  final String uid;
}

/// The session ended without proof of deletion: disabled, expired or revoked token, or a sign-out elsewhere.
final class SessionEnded extends SessionCheck {
  const SessionEnded(this.uid);

  final String uid;
}

/// Checks that the signed-in session still belongs to an existing account.
///
/// A missing `users` document, a null user, permission-denied, an expired token, a disabled account, a sign-out or a
/// network error alone never count as deletion: only Firebase's user-not-found, or a lost session together with the
/// deletion record written by the deleting device.
@lazySingleton
class AccountSessionMonitor {
  AccountSessionMonitor(this._auth) : _freshFor = const Duration(minutes: 1), _timeout = const Duration(seconds: 15);

  @visibleForTesting
  AccountSessionMonitor.withTimings(this._auth, {required this._freshFor, required this._timeout});

  final AuthService _auth;
  final Duration _freshFor;
  final Duration _timeout;
  final _endings = StreamController<SessionCheck>.broadcast();
  final _inFlight = <String, Future<SessionCheck>>{};
  String? _validUid;
  DateTime? _validAt;

  /// [SessionAccountDeleted] and [SessionEnded] results, for the auth state to end the session.
  Stream<SessionCheck> get endings => _endings.stream;

  /// Concurrent calls for one UID share one check. [expectedUid] is the account the caller works for: if the SDK
  /// already dropped it, the check explains why.
  Future<SessionCheck> verify({final String? expectedUid, final bool force = false}) {
    final uid = _auth.currentUser?.uid ?? expectedUid;
    if (uid == null) return Future.value(const SessionAbsent());
    if (expectedUid != null && uid != expectedUid) return Future.value(const SessionAbsent());
    if (!force && _validUid == uid && _auth.currentUser?.uid == uid) {
      final at = _validAt;
      if (at != null && DateTime.now().difference(at) < _freshFor) return Future.value(const SessionValid());
    }
    return _inFlight[uid] ??= _check(uid).whenComplete(() {
      _inFlight.remove(uid);
    });
  }

  /// For a session that disappeared without a local sign-out.
  Future<SessionCheck> explainLostSession(final String uid) =>
      _inFlight['lost:$uid'] ??= _explain(uid).then(_report).whenComplete(() {
        _inFlight.remove('lost:$uid');
      });

  void forget() {
    _validUid = null;
    _validAt = null;
  }

  Future<SessionCheck> _check(final String uid) async {
    if (_auth.currentUser?.uid != uid) return _report(await _explain(uid));
    try {
      await _auth.reloadCurrentUser().timeout(_timeout);
    } on FirebaseAuthException catch (e) {
      return _report(await _fromAuthError(uid, e));
    } catch (e) {
      debugPrint('Session check failed: $e');
      return const SessionUnverified();
    }
    // The SDK may drop the user while reloading, or another account may be signed in meanwhile.
    final current = _auth.currentUser?.uid;
    if (current == null) return _report(await _explain(uid));
    if (current != uid) return const SessionAbsent();
    _validUid = uid;
    _validAt = DateTime.now();
    return const SessionValid();
  }

  Future<SessionCheck> _fromAuthError(final String uid, final FirebaseAuthException e) async {
    switch (_code(e)) {
      case 'user-not-found':
        return SessionAccountDeleted(uid);
      case 'user-disabled' || 'user-token-expired' || 'invalid-user-token':
        return _explain(uid);
      default:
        debugPrint('Session check failed: ${e.code}');
        return const SessionUnverified();
    }
  }

  /// Unanswered or no record: the session ended for a reason this device cannot confirm.
  Future<SessionCheck> _explain(final String uid) async {
    try {
      if (await _auth.hasAccountDeletionRecord(uid).timeout(_timeout)) return SessionAccountDeleted(uid);
    } catch (e) {
      debugPrint('Deletion record check failed: $e');
    }
    return SessionEnded(uid);
  }

  SessionCheck _report(final SessionCheck check) {
    if (check is SessionAccountDeleted || check is SessionEnded) {
      forget();
      _endings.add(check);
    }
    return check;
  }

  static String _code(final FirebaseAuthException e) =>
      e.code.startsWith('auth/') ? e.code.substring('auth/'.length) : e.code;

  @disposeMethod
  Future<void> dispose() => _endings.close();
}
