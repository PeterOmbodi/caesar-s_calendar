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
  }) : _auth = firebaseAuth,
       _google = googleSignIn;

  static const _googleWebClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  /// Passed explicitly on Android: release builds may strip the generated `default_web_client_id`.
  static const _googleServerClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '991187302399-n05fk79nvobtk8benjskjrlkrbrvdeol.apps.googleusercontent.com',
  );
  static const _webPopupSignInTimeout = Duration(minutes: 2);

  /// Offline Firestore writes wait for the server indefinitely; deletion reports a failure instead.
  static const _cloudStepTimeout = Duration(seconds: 30);
  static const _cloudCleanupTimeout = Duration(minutes: 2);

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final GoogleSignIn _google;
  final LeaderboardRepository _leaderboards;
  final AccountDeletionMarker _deletionMarker = const SharedPreferencesAccountDeletionMarker();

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

  Future<Either<AuthFailure, UserCredential>> _signInWithAppleOnWeb() async {
    try {
      final provider = AppleAuthProvider();
      final result = await _auth.signInWithPopup(provider).timeout(_webPopupSignInTimeout);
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

  /// Deletes the signed-in account and its cloud data; see [AccountDeletionFlow] for the order and failure handling.
  ///
  /// Throws [AuthCanceledFailure] when the player cancels the identity check, other [AuthFailure]s otherwise.
  Future<void> deleteCurrentAccount() async {
    if (!isAvailable) {
      throw const AuthUnavailableFailure();
    }
    await AccountDeletionFlow(steps: _FirebaseAccountDeletionSteps(this), marker: _deletionMarker).run();
  }

  /// UID whose deletion started but has not been completed locally.
  Future<String?> pendingAccountDeletionUid() => _deletionMarker.read();

  Future<void> clearPendingAccountDeletion() => _deletionMarker.clear();

  /// Sync must not run for an account whose cloud data is being deleted, or it would upload the data again.
  Future<bool> isSyncBlockedByAccountDeletion() async {
    final uid = currentUser?.uid;
    if (uid == null) return false;
    return await _deletionMarker.read() == uid;
  }

  Future<void> _ensureUserDoc() async {
    final user = _auth.currentUser;
    if (user == null) return;
    final now = FieldValue.serverTimestamp();
    await _firestore.collection('users').doc(user.uid).set({
      'uid': user.uid,
      'createdAt': now,
      'updatedAt': now,
      'isAnonymous': user.isAnonymous,
    }, SetOptions(merge: true));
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
        // Native Apple flow: the result carries a fresh authorization code needed to revoke the Apple token.
        final result = await user.reauthenticateWithProvider(AppleAuthProvider());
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

  /// Reads go to the server: a cached snapshot could miss documents and report a partial cleanup as complete.
  Future<void> _deleteCloudData(final String uid) async {
    await _deleteCollection(FirestorePaths.userSessions(uid));
    await _deleteCollection(FirestorePaths.userConfigs(uid));
    await _deleteCollection(FirestorePaths.userSolvedSolutions(uid));
    await _deleteCollection('${FirestorePaths.userDoc(uid)}/solutionCounts');
    await _deleteCollection(FirestorePaths.userAssists(uid));
    await _leaderboards.deleteAll(uid).timeout(_cloudCleanupTimeout);
    // Deleting a missing document succeeds, so a retry after a partial cleanup is safe.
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

final class _FirebaseAccountDeletionSteps implements AccountDeletionSteps {
  _FirebaseAccountDeletionSteps(this._service);

  final AuthService _service;

  User get _user => _service._auth.currentUser ?? (throw const AuthUnavailableFailure('No signed-in user to delete'));

  @override
  String? get currentUid => _service._auth.currentUser?.uid;

  @override
  Set<String> get providerIds => {
    for (final profile in _service._auth.currentUser?.providerData ?? const <UserInfo>[]) profile.providerId,
  };

  /// FlutterFire revokes Apple tokens only on Apple platforms; Web needs a server-side revoke (not implemented yet).
  @override
  bool get canRevokeAppleAccess =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS);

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
