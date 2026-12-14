import 'dart:async';

import 'package:caesar_puzzle/application/contracts/leaderboard_repository.dart';
import 'package:caesar_puzzle/infrastructure/auth/account_deletion.dart';
import 'package:caesar_puzzle/infrastructure/auth/auth_failure.dart';
import 'package:caesar_puzzle/infrastructure/firebase/firebase_bootstrap.dart';
import 'package:caesar_puzzle/infrastructure/firebase/firestore_paths.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:injectable/injectable.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

@lazySingleton
class AuthService {
  AuthService({
    required final FirebaseAuth firebaseAuth,
    required this._firestore,
    required final GoogleSignIn googleSignIn,
    required this._leaderboards,
    required final AccountDeletionMarker deletionMarker,
  }) : _auth = firebaseAuth,
       _google = googleSignIn,
       _deletionMarker = deletionMarker,
       _deletionRecovery = AccountDeletionRecovery(deletionMarker);

  static const _googleWebClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  /// Passed explicitly on Android: release builds may strip the generated `default_web_client_id`.
  static const _googleServerClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '991187302399-n05fk79nvobtk8benjskjrlkrbrvdeol.apps.googleusercontent.com',
  );
  static const _webPopupSignInTimeout = Duration(minutes: 2);

  /// Offline Firestore writes otherwise wait for the server indefinitely.
  static const _cloudStepTimeout = Duration(seconds: 30);
  static const _cloudCleanupTimeout = Duration(minutes: 2);

  /// Security rules refuse writes under a UID while its deletion record is fresh. Covers the rest of the deletion
  /// and the hour an already issued ID token stays valid; a retry renews it, an abandoned deletion stops blocking.
  static const _deletionRecordLifetime = Duration(days: 1);

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final GoogleSignIn _google;
  final LeaderboardRepository _leaderboards;
  final AccountDeletionMarker _deletionMarker;
  final AccountDeletionRecovery _deletionRecovery;

  bool get isAvailable => FirebaseBootstrap.result?.enabled ?? false;

  Stream<User?> authStateChanges() {
    if (!isAvailable) return const Stream<User?>.empty();
    return _auth.authStateChanges();
  }

  Stream<User?> userChanges() {
    if (!isAvailable) return const Stream<User?>.empty();
    return _auth.userChanges();
  }

  User? get currentUser => isAvailable ? _auth.currentUser : null;
  String? get currentDisplayName => _bestDisplayName(_auth.currentUser);
  String? get currentPhotoUrl => _bestPhotoUrl(_auth.currentUser);

  Future<void> _initializeGoogle() => _google.initialize(
    clientId: _googleWebClientId.isNotEmpty ? _googleWebClientId : null,
    serverClientId: defaultTargetPlatform == TargetPlatform.android ? _googleServerClientId : null,
  );

  Future<Either<AuthFailure, UserCredential>> signInWithGoogle() async {
    if (!isAvailable) return Left(const AuthUnavailableFailure());
    if (kIsWeb) {
      return _signInWithGoogleOnWeb();
    }
    if (defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux) {
      return Left(const AuthUnavailableFailure('Google sign-in is not supported on this platform'));
    }
    try {
      await _initializeGoogle();
      if (!_google.supportsAuthenticate()) {
        return Left(const AuthUnavailableFailure('Google sign-in is not supported on this platform'));
      }
      final account = await _google.authenticate(scopeHint: const ['email']);
      final auth = account.authentication;
      final credential = GoogleAuthProvider.credential(idToken: auth.idToken);
      final result = await _auth.signInWithCredential(credential);
      await _ensureUserDoc();
      return Right(result);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return Left(const AuthCanceledFailure());
      debugPrint('Google sign-in failed: $e');
      return Left(AuthFailure.from(e));
    } catch (e) {
      debugPrint('Google sign-in failed: $e');
      return Left(AuthFailure.from(e));
    }
  }

  Future<Either<AuthFailure, UserCredential>> _signInWithGoogleOnWeb() async {
    try {
      final provider = GoogleAuthProvider()..setCustomParameters({'prompt': 'select_account'});
      final result = await _auth.signInWithPopup(provider).timeout(_webPopupSignInTimeout);
      await _ensureUserDoc();
      return Right(result);
    } on FirebaseAuthException catch (e) {
      debugPrint('Google sign-in failed: $e');
      return Left(authFailureFromWebPopupError(e));
    } catch (e) {
      debugPrint('Google sign-in failed: $e');
      return Left(authFailureFromWebPopupError(e));
    }
  }

  Future<Either<AuthFailure, UserCredential>> signInWithApple() async {
    if (!isAvailable) return Left(const AuthUnavailableFailure());
    if (kIsWeb) {
      return _signInWithAppleOnWeb();
    }
    if (defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux) {
      return Left(const AuthUnavailableFailure('Apple sign-in is not supported on this platform'));
    }
    try {
      final appleCredential = await SignInWithApple.getAppleIDCredential(
        scopes: [AppleIDAuthorizationScopes.email, AppleIDAuthorizationScopes.fullName],
      );

      final oauthCredential = OAuthProvider(
        'apple.com',
      ).credential(idToken: appleCredential.identityToken, accessToken: appleCredential.authorizationCode);
      final result = await _auth.signInWithCredential(oauthCredential);
      await _saveAppleName(result.user, appleCredential);
      await _ensureUserDoc();
      return Right(result);
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) {
        return Left(const AuthCanceledFailure());
      }
      debugPrint('Apple sign-in failed: $e');
      return Left(AuthFailure.from(e));
    } catch (e) {
      debugPrint('Apple sign-in failed: $e');
      return Left(AuthFailure.from(e));
    }
  }

  /// Apple shares the name only on the first authorization and never puts it in the token.
  Future<void> _saveAppleName(final User? user, final AuthorizationCredentialAppleID credential) async {
    if (user == null || (user.displayName?.trim().isNotEmpty ?? false)) return;
    final name = [
      credential.givenName,
      credential.familyName,
    ].map((final part) => part?.trim() ?? '').where((final part) => part.isNotEmpty).join(' ');
    if (name.isEmpty) return;
    try {
      await user.updateDisplayName(name);
    } catch (e) {
      debugPrint('Apple name not saved: $e');
    }
  }

  /// Without these scopes Apple creates an authorization that never shares the email or name, also for a later
  /// sign-in that asks for them.
  static AppleAuthProvider _appleProvider() => AppleAuthProvider()
    ..addScope('email')
    ..addScope('name');

  Future<Either<AuthFailure, UserCredential>> _signInWithAppleOnWeb() async {
    try {
      final result = await _auth.signInWithPopup(_appleProvider()).timeout(_webPopupSignInTimeout);
      await _ensureUserDoc();
      return Right(result);
    } on FirebaseAuthException catch (e) {
      debugPrint('Apple sign-in failed: $e');
      return Left(authFailureFromWebPopupError(e));
    } catch (e) {
      debugPrint('Apple sign-in failed: $e');
      return Left(authFailureFromWebPopupError(e));
    }
  }

  Future<void> signOut() async {
    if (!isAvailable) return;
    await _auth.signOut();
    if (kIsWeb || defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux) {
      return;
    }
    try {
      await _google.signOut();
    } catch (_) {
      // Firebase auth state is already cleared; provider sign-out should not block local logout.
    }
  }

  /// Throws [AuthCanceledFailure] when the player cancels; see [AccountDeletionFlow].
  Future<void> deleteCurrentAccount({final bool deleteLocalHistory = false, final String? expectedUid}) async {
    if (!isAvailable) {
      throw const AuthUnavailableFailure();
    }
    await AccountDeletionFlow(
      steps: _FirebaseAccountDeletionSteps(this, _auth.currentUser),
      marker: _deletionMarker,
    ).run(deleteLocalHistory: deleteLocalHistory, expectedUid: expectedUid);
  }

  /// FlutterFire revokes Apple tokens only on Apple platforms.
  bool get canRevokeAppleAccess =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS);

  /// Throws [FirebaseAuthException] `user-not-found` when the account was deleted.
  Future<void> reloadCurrentUser() async {
    await _auth.currentUser?.reload();
  }

  /// Only that a deletion of [uid] was started; it may have failed and left the account in place.
  Future<bool> hasAccountDeletionRecord(final String uid) async =>
      (await _firestore.doc(FirestorePaths.accountDeletionDoc(uid)).get(const GetOptions(source: Source.server)))
          .exists;

  Future<InterruptedAccountDeletion> interruptedAccountDeletion() => _deletionRecovery.onLaunch(currentUser?.uid);

  /// Call after [deleteCurrentAccount]; see [AccountDeletionRecovery.finishLocally].
  Future<void> finishAccountDeletionLocally(
    final String uid,
    final Future<void> Function({required bool deleteHistory}) resetLocalProfile,
  ) => _deletionRecovery.finishLocally(uid, resetLocalProfile);

  Future<bool> isAccountDeletionPendingFor(final String uid) => _deletionRecovery.isPendingFor(uid);

  Future<bool> isSyncBlockedByAccountDeletion() async {
    final uid = currentUser?.uid;
    return uid != null && await _deletionRecovery.isPendingFor(uid);
  }

  Future<void> _ensureUserDoc() async {
    final user = _auth.currentUser;
    if (user == null) return;
    final now = FieldValue.serverTimestamp();
    try {
      await _firestore.collection('users').doc(user.uid).set({
        'uid': user.uid,
        'createdAt': now,
        'updatedAt': now,
        'isAnonymous': user.isAnonymous,
      }, SetOptions(merge: true));
    } on FirebaseException catch (e) {
      // Refused while a deletion of this account is in progress; the session check decides what follows.
      if (e.code != 'permission-denied') rethrow;
      debugPrint('User document not written: $e');
    }
  }

  String? _bestDisplayName(final User? user) {
    final direct = user?.displayName?.trim();
    if (direct != null && direct.isNotEmpty) return direct;
    for (final profile in user?.providerData ?? const <UserInfo>[]) {
      final candidate = profile.displayName?.trim();
      if (candidate != null && candidate.isNotEmpty) return candidate;
    }
    return null;
  }

  String? _bestPhotoUrl(final User? user) {
    final direct = user?.photoURL?.trim();
    if (direct != null && direct.isNotEmpty) return direct;
    for (final profile in user?.providerData ?? const <UserInfo>[]) {
      final candidate = profile.photoURL?.trim();
      if (candidate != null && candidate.isNotEmpty) return candidate;
    }
    return null;
  }

  Future<AccountReauthentication> _reauthenticateForDeletion(final User user) async {
    final providerIds = {for (final profile in user.providerData) profile.providerId};
    try {
      if (providerIds.contains(appleProviderId)) {
        if (kIsWeb) throw const AccountDeletionUnsupportedFailure();
        // Returns the fresh authorization code required for revoke.
        final result = await user.reauthenticateWithProvider(_appleProvider());
        return AccountReauthentication(
          uid: result.user?.uid ?? user.uid,
          appleAuthorizationCode: result.additionalUserInfo?.authorizationCode,
        );
      }
      if (providerIds.contains(googleProviderId)) {
        final UserCredential result;
        if (kIsWeb) {
          final provider = GoogleAuthProvider()..setCustomParameters({'prompt': 'select_account'});
          result = await user.reauthenticateWithPopup(provider).timeout(_webPopupSignInTimeout);
        } else {
          result = await user.reauthenticateWithCredential(await _reauthenticateWithGoogle());
        }
        return AccountReauthentication(uid: result.user?.uid ?? user.uid);
      }
      return AccountReauthentication(uid: user.uid);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) throw const AuthCanceledFailure();
      rethrow;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-mismatch' || e.code == 'auth/user-mismatch') throw const AccountDeletionWrongUserFailure();
      if (_isCanceledReauthentication(e)) throw const AuthCanceledFailure();
      rethrow;
    }
  }

  static bool _isCanceledReauthentication(final FirebaseAuthException e) => switch (e.code) {
    'canceled' || 'cancelled' || 'web-context-canceled' || 'web-context-cancelled' => true,
    'popup-closed-by-user' || 'auth/popup-closed-by-user' => true,
    'cancelled-popup-request' || 'auth/cancelled-popup-request' => true,
    _ => e.message?.toLowerCase().contains('canceled the authorization') ?? false,
  };

  Future<AuthCredential> _reauthenticateWithGoogle() async {
    await _initializeGoogle();
    if (!_google.supportsAuthenticate()) {
      throw const AuthUnavailableFailure('Google re-authentication is not supported on this platform');
    }

    final account = await _google.authenticate(scopeHint: const ['email']);
    final auth = account.authentication;
    return GoogleAuthProvider.credential(idToken: auth.idToken);
  }

  /// Server reads: a cached snapshot could miss documents.
  Future<void> _deleteCloudData(final String uid) async {
    // First, so that other devices of this account cannot write the data back while it is being deleted.
    await _firestore
        .doc(FirestorePaths.accountDeletionDoc(uid))
        .set({'expireAt': Timestamp.fromDate(DateTime.now().add(_deletionRecordLifetime))})
        .timeout(_cloudStepTimeout);
    await _deleteCollection(FirestorePaths.userSessions(uid));
    await _deleteCollection(FirestorePaths.userConfigs(uid));
    await _deleteCollection(FirestorePaths.userSolvedSolutions(uid));
    await _deleteCollection('${FirestorePaths.userDoc(uid)}/solutionCounts');
    await _deleteCollection(FirestorePaths.userAssists(uid));
    await _leaderboards.deleteAll(uid).timeout(_cloudCleanupTimeout);
    await _firestore.doc(FirestorePaths.userDoc(uid)).delete().timeout(_cloudStepTimeout);
  }

  Future<void> _deleteCollection(final String path) async {
    while (true) {
      final snapshot = await _firestore
          .collection(path)
          .limit(200)
          .get(const GetOptions(source: Source.server))
          .timeout(_cloudStepTimeout);
      if (snapshot.docs.isEmpty) return;

      final batch = _firestore.batch();
      for (final doc in snapshot.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit().timeout(_cloudStepTimeout);
    }
  }

  Future<void> _signOutProviderSessions() async {
    if (kIsWeb || defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux) {
      return;
    }
    try {
      await _google.signOut();
    } catch (_) {
      // Provider session cleanup should not hide account deletion success.
    }
  }
}

/// Works on the user signed in when the deletion started, never on whoever is signed in later.
final class _FirebaseAccountDeletionSteps implements AccountDeletionSteps {
  _FirebaseAccountDeletionSteps(this._service, this._startUser);

  final AuthService _service;
  final User? _startUser;

  User get _user => _startUser ?? (throw const AuthUnavailableFailure('No signed-in user to delete'));

  @override
  String? get currentUid => _service._auth.currentUser?.uid;

  @override
  Set<String> get providerIds => {
    for (final profile in _startUser?.providerData ?? const <UserInfo>[]) profile.providerId,
  };

  @override
  bool get canRevokeAppleAccess => _service.canRevokeAppleAccess;

  @override
  Future<AccountReauthentication> reauthenticate() => _service._reauthenticateForDeletion(_user);

  @override
  Future<void> deleteCloudData(final String uid) => _service._deleteCloudData(uid);

  @override
  Future<void> revokeAppleAccess(final String authorizationCode) =>
      _service._auth.revokeTokenWithAuthorizationCode(authorizationCode);

  @override
  Future<void> deleteAuthUser() => _user.delete();

  @override
  Future<void> signOutProviderSessions() => _service._signOutProviderSessions();
}

// Minimal Either to avoid extra dependency.
sealed class Either<L, R> {
  const Either();
  T fold<T>(final T Function(L) left, final T Function(R) right);
}

final class Left<L, R> extends Either<L, R> {
  const Left(this.value);
  final L value;
  @override
  T fold<T>(final T Function(L) left, final T Function(R) right) => left(value);
}

final class Right<L, R> extends Either<L, R> {
  const Right(this.value);
  final R value;
  @override
  T fold<T>(final T Function(L) left, final T Function(R) right) => right(value);
}
