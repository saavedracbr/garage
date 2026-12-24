import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;
import 'package:garage/config/firebase_config.dart';
import 'package:garage/data/auth/web_origin_guard.dart';
import 'package:garage/domain/repositories/auth_repository.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Injectable provider returning a Google OIDC `idToken` on native Android.
typedef NativeGoogleIdTokenProvider =
    Future<String?> Function(String serverClientId);

/// Injectable callback signing out the native Google Sign-In session.
typedef NativeGoogleSignOutCallback = Future<void> Function();

/// Injectable loopback-origin redirect guard invoked before Web popup sign-in.
typedef WebLoopbackRedirectGuard = bool Function();

/// Firebase Auth implementation of [AuthRepository] supporting both Flutter Web
/// and native Android.
///
/// - **Web**: guards `127.0.0.1`/`::1` -> `localhost` and authenticates strictly
///   via `signInWithPopup(GoogleAuthProvider())` (never `signInWithRedirect`).
/// - **Android**: attempts `google_sign_in ^7.2.0` (`GoogleSignIn.instance.initialize`
///   at most once + `authenticate()` -> `idToken` -> `signInWithCredential`) when
///   `androidServerClientId` is configured, falling back automatically to
///   `FirebaseAuth.signInWithProvider(GoogleAuthProvider())` on configuration/reauth
///   errors, missing `idToken`, or missing `serverClientId`.
/// - **Sign-out**: invokes native `GoogleSignIn.instance.signOut()` ONLY on
///   non-Web platforms when native sign-in was initialized (avoiding the Web
///   uninitialized-Completer hang), always completing `FirebaseAuth.signOut()`.
class FirebaseAuthRepository implements AuthRepository {
  static Future<void>? _googleSignInInitFuture;
  static bool _googleSignInInitialized = false;

  final FirebaseAuth? _firebaseAuth;
  final String? _androidServerClientId;
  final bool _isWeb;
  final NativeGoogleIdTokenProvider? _customNativeIdTokenProvider;
  final NativeGoogleSignOutCallback? _customNativeSignOut;
  final WebLoopbackRedirectGuard _redirectIfLoopbackIp;

  bool _usedNativeSignIn = false;

  /// Creates a [FirebaseAuthRepository] with optional test-friendly overrides.
  ///
  /// Pass `androidServerClientId: ''` to explicitly skip native `google_sign_in`
  /// and exercise the `signInWithProvider` fallback path on Android.
  FirebaseAuthRepository({
    this._firebaseAuth,
    String? androidServerClientId,
    bool? isWebOverride,
    NativeGoogleIdTokenProvider? nativeGoogleIdTokenProvider,
    NativeGoogleSignOutCallback? nativeGoogleSignOut,
    WebLoopbackRedirectGuard? redirectIfLoopbackIp,
  }) : _androidServerClientId =
           androidServerClientId ?? FirebaseConfig.androidServerClientId,
       _isWeb = isWebOverride ?? kIsWeb,
       _customNativeIdTokenProvider = nativeGoogleIdTokenProvider,
       _customNativeSignOut = nativeGoogleSignOut,
       _redirectIfLoopbackIp =
           redirectIfLoopbackIp ?? redirectLoopbackIpToLocalhost;

  FirebaseAuth get _auth => _firebaseAuth ?? FirebaseAuth.instance;

  @override
  AppUser? get currentUser => _mapUser(_auth.currentUser);

  @override
  Stream<AppUser?> authStateChanges() => _auth.authStateChanges().map(_mapUser);

  @override
  Future<AppUser?> signInWithGoogle() async {
    if (_isWeb) {
      return _signInOnWeb();
    }
    return _signInOnAndroid();
  }

  @override
  Future<void> signOut() async {
    if (!_isWeb) {
      final bool shouldSignOutNative =
          _usedNativeSignIn ||
          (_customNativeSignOut == null && _googleSignInInitialized);
      if (shouldSignOutNative) {
        try {
          if (_customNativeSignOut != null) {
            await _customNativeSignOut();
          } else if (_googleSignInInitialized) {
            await GoogleSignIn.instance.signOut();
          }
        } catch (_) {
          // Never block Firebase Auth sign-out if native sign-out fails.
        } finally {
          _usedNativeSignIn = false;
        }
      }
    }
    await _auth.signOut();
  }

  /// Resets static `GoogleSignIn.instance` initialization tracking for tests.
  @visibleForTesting
  static void resetNativeInitStateForTesting() {
    _googleSignInInitFuture = null;
    _googleSignInInitialized = false;
  }

  Future<AppUser?> _signInOnWeb() async {
    if (_redirectIfLoopbackIp()) {
      return null;
    }
    try {
      final UserCredential credential = await _auth.signInWithPopup(
        _createGoogleProvider(),
      );
      return _mapUser(credential.user);
    } on FirebaseAuthException catch (e) {
      if (_isWebPopupCancellation(e.code)) {
        return null;
      }
      rethrow;
    }
  }

  Future<AppUser?> _signInOnAndroid() async {
    final String serverClientId = _androidServerClientId?.trim() ?? '';
    if (serverClientId.isNotEmpty) {
      String? idToken;
      try {
        if (_customNativeIdTokenProvider != null) {
          _usedNativeSignIn = true;
          idToken = await _customNativeIdTokenProvider(serverClientId);
        } else {
          idToken = await _authenticateWithNativeGoogleSignIn(serverClientId);
        }
      } on GoogleSignInException catch (e) {
        if (_isExplicitNativeUserCancellation(e)) {
          return null;
        }
        // Non-canceled or Credential Manager config/reauth error -> fallback.
      } on UnsupportedError {
        // Fallback to provider flow on platforms without native authenticate().
      } on PlatformException {
        // Fallback to provider flow on Pigeon/Play Services channel failures.
      } on MissingPluginException {
        // Fallback to provider flow when native google_sign_in plugin is absent.
      }

      if (idToken != null && idToken.isNotEmpty) {
        final OAuthCredential credential = GoogleAuthProvider.credential(
          idToken: idToken,
        );
        final UserCredential userCredential = await _auth.signInWithCredential(
          credential,
        );
        return _mapUser(userCredential.user);
      }
    }

    try {
      final UserCredential credential = await _auth.signInWithProvider(
        _createGoogleProvider(),
      );
      return _mapUser(credential.user);
    } on FirebaseAuthException catch (e) {
      if (_isNativeProviderCancellation(e.code)) {
        return null;
      }
      rethrow;
    }
  }

  Future<String?> _authenticateWithNativeGoogleSignIn(
    String serverClientId,
  ) async {
    Future<void>? initFuture = _googleSignInInitFuture;
    if (initFuture == null) {
      initFuture = GoogleSignIn.instance.initialize(
        serverClientId: serverClientId,
      );
      _googleSignInInitFuture = initFuture;
    }
    try {
      await initFuture;
      _googleSignInInitialized = true;
    } catch (_) {
      _googleSignInInitFuture = null;
      _googleSignInInitialized = false;
      rethrow;
    }

    _usedNativeSignIn = true;
    final GoogleSignInAccount account = await GoogleSignIn.instance
        .authenticate();
    return account.authentication.idToken;
  }

  GoogleAuthProvider _createGoogleProvider() {
    final GoogleAuthProvider provider = GoogleAuthProvider();
    provider.setCustomParameters(const <String, String>{
      'prompt': 'select_account',
    });
    return provider;
  }

  AppUser? _mapUser(User? user) {
    if (user == null) return null;
    return AppUser(
      uid: user.uid,
      displayName: user.displayName,
      email: user.email,
      photoUrl: user.photoURL,
    );
  }

  static bool _isWebPopupCancellation(String code) {
    final String normalized = code.toLowerCase();
    return normalized == 'popup-closed-by-user' ||
        normalized == 'cancelled-popup-request';
  }

  static bool _isNativeProviderCancellation(String code) {
    final String normalized = code.toLowerCase();
    return normalized == 'web-context-canceled' ||
        normalized == 'canceled' ||
        normalized == 'cancelled' ||
        normalized == 'user-cancelled';
  }

  static bool _isExplicitNativeUserCancellation(GoogleSignInException error) {
    if (error.code != GoogleSignInExceptionCode.canceled) {
      return false;
    }
    final String diagnosticText =
        '${error.description ?? ''} ${error.details ?? ''}'.toLowerCase();
    final bool looksLikeConfigOrReauthFailure =
        diagnosticText.contains('[16]') ||
        diagnosticText.contains('reauth failed') ||
        diagnosticText.contains('developer error') ||
        diagnosticText.contains('configuration');
    return !looksLikeConfigOrReauthFailure;
  }
}
