import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:garage/data/data.dart';
import 'package:garage/domain/domain.dart';
import 'package:google_sign_in/google_sign_in.dart';

void main() {
  final MockUser syntheticMockUser = MockUser(
    uid: 'demo-auth-uid-1',
    displayName: 'Usuario Demo',
    email: 'user@example.invalid',
    photoURL: 'https://example.invalid/avatar.png',
    isEmailVerified: true,
  );

  group('web_origin_guard', () {
    test(
      'rewriteLoopbackIpToLocalhost rewrites 127.0.0.1 and ::1 preserving scheme/port/path/query/fragment',
      () {
        expect(
          rewriteLoopbackIpToLocalhost(
            Uri.parse('http://127.0.0.1:8080/status?tab=plan#top'),
          ),
          'http://localhost:8080/status?tab=plan#top',
        );
        expect(
          rewriteLoopbackIpToLocalhost(
            Uri.parse('https://[::1]:5000/historial?year=2026'),
          ),
          'https://localhost:5000/historial?year=2026',
        );
        expect(
          rewriteLoopbackIpToLocalhost(Uri.parse('http://localhost:8080/')),
          isNull,
        );
        expect(
          rewriteLoopbackIpToLocalhost(
            Uri.parse('https://garage.saavedracbr.com/'),
          ),
          isNull,
        );
        expect(redirectLoopbackIpToLocalhost(), isFalse);
      },
    );
  });

  group('FirebaseAuthRepository — Web flow', () {
    test(
      'redirects on loopback IP without calling signInWithPopup',
      () async {
        final _RecordingMockFirebaseAuth mockAuth = _RecordingMockFirebaseAuth(
          mockUser: syntheticMockUser,
        );
        final FirebaseAuthRepository repo = FirebaseAuthRepository(
          firebaseAuth: mockAuth,
          isWebOverride: true,
          redirectIfLoopbackIp: () => true,
        );

        final AppUser? user = await repo.signInWithGoogle();
        expect(user, isNull);
        expect(mockAuth.popupCalls, 0);
        expect(mockAuth.providerCalls, 0);
      },
    );

    test(
      'signs in via signInWithPopup, maps only credential.user, and never calls native signOut on Web',
      () async {
        final _RecordingMockFirebaseAuth mockAuth = _RecordingMockFirebaseAuth(
          mockUser: syntheticMockUser,
        );
        bool nativeSignOutCalled = false;
        final FirebaseAuthRepository repo = FirebaseAuthRepository(
          firebaseAuth: mockAuth,
          isWebOverride: true,
          redirectIfLoopbackIp: () => false,
          nativeGoogleSignOut: () async {
            nativeSignOutCalled = true;
          },
        );

        final List<AppUser?> emitted = <AppUser?>[];
        final sub = repo.authStateChanges().listen(emitted.add);
        addTearDown(sub.cancel);

        final AppUser? signedIn = await repo.signInWithGoogle();
        expect(mockAuth.popupCalls, 1);
        expect(mockAuth.providerCalls, 0);
        expect(mockAuth.credentialCalls, 0);
        expect(signedIn, isNotNull);
        expect(signedIn!.uid, 'demo-auth-uid-1');
        expect(signedIn.displayName, 'Usuario Demo');
        expect(signedIn.photoUrl, 'https://example.invalid/avatar.png');
        expect(repo.currentUser, signedIn);

        await repo.signOut();
        expect(nativeSignOutCalled, isFalse);
        expect(repo.currentUser, isNull);

        await Future<void>.delayed(Duration.zero);
        expect(emitted.where((AppUser? u) => u?.uid == 'demo-auth-uid-1'), isNotEmpty);
        expect(emitted.last, isNull);
      },
    );

    test('returns null on popup cancellation and rethrows non-cancel errors', () async {
      final _RecordingMockFirebaseAuth mockAuth = _RecordingMockFirebaseAuth(
        mockUser: syntheticMockUser,
      );
      final FirebaseAuthRepository repo = FirebaseAuthRepository(
        firebaseAuth: mockAuth,
        isWebOverride: true,
        redirectIfLoopbackIp: () => false,
      );

      mockAuth.popupError = FirebaseAuthException(code: 'popup-closed-by-user');
      expect(await repo.signInWithGoogle(), isNull);

      mockAuth.popupError = FirebaseAuthException(
        code: 'cancelled-popup-request',
      );
      expect(await repo.signInWithGoogle(), isNull);

      mockAuth.popupError = FirebaseAuthException(code: 'unauthorized-domain');
      await expectLater(
        repo.signInWithGoogle(),
        throwsA(
          isA<FirebaseAuthException>().having(
            (FirebaseAuthException e) => e.code,
            'code',
            'unauthorized-domain',
          ),
        ),
      );
    });
  });

  group('FirebaseAuthRepository — Android flow', () {
    test(
      'uses native google_sign_in idToken -> signInWithCredential and calls native signOut safely',
      () async {
        final _RecordingMockFirebaseAuth mockAuth = _RecordingMockFirebaseAuth(
          mockUser: syntheticMockUser,
        );
        String? receivedServerClientId;
        int nativeSignOutCalls = 0;

        final FirebaseAuthRepository repo = FirebaseAuthRepository(
          firebaseAuth: mockAuth,
          androidServerClientId: 'test-server-client-id.apps.googleusercontent.com',
          isWebOverride: false,
          nativeGoogleIdTokenProvider: (String serverClientId) async {
            receivedServerClientId = serverClientId;
            return 'synthetic-oidc-id-token';
          },
          nativeGoogleSignOut: () async {
            nativeSignOutCalls++;
            throw StateError('Simulated native sign-out failure');
          },
        );

        final AppUser? user = await repo.signInWithGoogle();
        expect(
          receivedServerClientId,
          'test-server-client-id.apps.googleusercontent.com',
        );
        expect(mockAuth.credentialCalls, 1);
        expect(mockAuth.providerCalls, 0);
        expect(user!.uid, 'demo-auth-uid-1');

        // Even if native signOut throws, FirebaseAuth.signOut still succeeds.
        await repo.signOut();
        expect(nativeSignOutCalls, 1);
        expect(repo.currentUser, isNull);
      },
    );

    test(
      'returns null on genuine native user cancellation without falling back to signInWithProvider',
      () async {
        final _RecordingMockFirebaseAuth mockAuth = _RecordingMockFirebaseAuth(
          mockUser: syntheticMockUser,
        );
        final FirebaseAuthRepository repo = FirebaseAuthRepository(
          firebaseAuth: mockAuth,
          androidServerClientId: 'test-client-id',
          isWebOverride: false,
          nativeGoogleIdTokenProvider: (_) async {
            throw const GoogleSignInException(
              code: GoogleSignInExceptionCode.canceled,
              description: 'User closed account picker',
            );
          },
        );

        expect(await repo.signInWithGoogle(), isNull);
        expect(mockAuth.credentialCalls, 0);
        expect(mockAuth.providerCalls, 0);
      },
    );

    test(
      'falls back to signInWithProvider on Credential Manager [16]/reauth error, non-canceled error, null idToken, or empty serverClientId',
      () async {
        // Case 1: Credential Manager reauth [16] error disguised as canceled.
        final _RecordingMockFirebaseAuth auth1 = _RecordingMockFirebaseAuth(
          mockUser: syntheticMockUser,
        );
        final FirebaseAuthRepository repo1 = FirebaseAuthRepository(
          firebaseAuth: auth1,
          androidServerClientId: 'test-client-id',
          isWebOverride: false,
          nativeGoogleIdTokenProvider: (_) async {
            throw const GoogleSignInException(
              code: GoogleSignInExceptionCode.canceled,
              description: '[16] Account reauth failed.',
            );
          },
        );
        expect((await repo1.signInWithGoogle())?.uid, 'demo-auth-uid-1');
        expect(auth1.providerCalls, 1);

        // Case 2: Non-canceled providerConfigurationError.
        final _RecordingMockFirebaseAuth auth2 = _RecordingMockFirebaseAuth(
          mockUser: syntheticMockUser,
        );
        final FirebaseAuthRepository repo2 = FirebaseAuthRepository(
          firebaseAuth: auth2,
          androidServerClientId: 'test-client-id',
          isWebOverride: false,
          nativeGoogleIdTokenProvider: (_) async {
            throw const GoogleSignInException(
              code: GoogleSignInExceptionCode.providerConfigurationError,
              description: 'Missing Credential Manager provider',
            );
          },
        );
        expect((await repo2.signInWithGoogle())?.uid, 'demo-auth-uid-1');
        expect(auth2.providerCalls, 1);

        // Case 3: Native provider returns null idToken.
        final _RecordingMockFirebaseAuth auth3 = _RecordingMockFirebaseAuth(
          mockUser: syntheticMockUser,
        );
        final FirebaseAuthRepository repo3 = FirebaseAuthRepository(
          firebaseAuth: auth3,
          androidServerClientId: 'test-client-id',
          isWebOverride: false,
          nativeGoogleIdTokenProvider: (_) async => null,
        );
        expect((await repo3.signInWithGoogle())?.uid, 'demo-auth-uid-1');
        expect(auth3.providerCalls, 1);

        // Case 4: Empty serverClientId skips native Google Sign-In directly.
        bool nativeCalled = false;
        final _RecordingMockFirebaseAuth auth4 = _RecordingMockFirebaseAuth(
          mockUser: syntheticMockUser,
        );
        final FirebaseAuthRepository repo4 = FirebaseAuthRepository(
          firebaseAuth: auth4,
          androidServerClientId: '',
          isWebOverride: false,
          nativeGoogleIdTokenProvider: (_) async {
            nativeCalled = true;
            return 'unused';
          },
        );
        expect((await repo4.signInWithGoogle())?.uid, 'demo-auth-uid-1');
        expect(nativeCalled, isFalse);
        expect(auth4.providerCalls, 1);
      },
    );

    test(
      'fallback signInWithProvider returns null on web-context-canceled and rethrows other errors',
      () async {
        final _RecordingMockFirebaseAuth mockAuth = _RecordingMockFirebaseAuth(
          mockUser: syntheticMockUser,
        );
        final FirebaseAuthRepository repo = FirebaseAuthRepository(
          firebaseAuth: mockAuth,
          androidServerClientId: '',
          isWebOverride: false,
        );

        mockAuth.providerError = FirebaseAuthException(
          code: 'web-context-canceled',
        );
        expect(await repo.signInWithGoogle(), isNull);

        mockAuth.providerError = FirebaseAuthException(
          code: 'network-request-failed',
        );
        await expectLater(
          repo.signInWithGoogle(),
          throwsA(
            isA<FirebaseAuthException>().having(
              (FirebaseAuthException e) => e.code,
              'code',
              'network-request-failed',
            ),
          ),
        );
      },
    );

    test(
      'falls back to signInWithProvider on PlatformException, MissingPluginException, and details-only [16]/reauth errors without swallowing signInWithCredential errors',
      () async {
        // Case 1: Native Pigeon PlatformException -> falls back to signInWithProvider.
        final _RecordingMockFirebaseAuth authPlatform =
            _RecordingMockFirebaseAuth(mockUser: syntheticMockUser);
        final FirebaseAuthRepository repoPlatform = FirebaseAuthRepository(
          firebaseAuth: authPlatform,
          androidServerClientId: 'test-client-id',
          isWebOverride: false,
          nativeGoogleIdTokenProvider: (_) async {
            throw PlatformException(
              code: 'channel-error',
              message: 'Unable to establish connection on channel.',
            );
          },
        );
        expect((await repoPlatform.signInWithGoogle())?.uid, 'demo-auth-uid-1');
        expect(authPlatform.providerCalls, 1);
        expect(authPlatform.credentialCalls, 0);

        // Case 2: MissingPluginException -> falls back to signInWithProvider.
        final _RecordingMockFirebaseAuth authMissing =
            _RecordingMockFirebaseAuth(mockUser: syntheticMockUser);
        final FirebaseAuthRepository repoMissing = FirebaseAuthRepository(
          firebaseAuth: authMissing,
          androidServerClientId: 'test-client-id',
          isWebOverride: false,
          nativeGoogleIdTokenProvider: (_) async {
            throw MissingPluginException(
              'No implementation found for method init',
            );
          },
        );
        expect((await repoMissing.signInWithGoogle())?.uid, 'demo-auth-uid-1');
        expect(authMissing.providerCalls, 1);
        expect(authMissing.credentialCalls, 0);

        // Case 3: Canceled with generic description but [16]/reauth indicator in `details` -> falls back!
        final _RecordingMockFirebaseAuth authDetails =
            _RecordingMockFirebaseAuth(mockUser: syntheticMockUser);
        final FirebaseAuthRepository repoDetails = FirebaseAuthRepository(
          firebaseAuth: authDetails,
          androidServerClientId: 'test-client-id',
          isWebOverride: false,
          nativeGoogleIdTokenProvider: (_) async {
            throw const GoogleSignInException(
              code: GoogleSignInExceptionCode.canceled,
              description: 'Credential Manager canceled',
              details: '[16] Account reauth failed',
            );
          },
        );
        expect((await repoDetails.signInWithGoogle())?.uid, 'demo-auth-uid-1');
        expect(authDetails.providerCalls, 1);
        expect(authDetails.credentialCalls, 0);

        // Case 4: FirebaseAuthException from signInWithCredential must NOT be swallowed or trigger fallback!
        final _RecordingMockFirebaseAuth authCredFail =
            _RecordingMockFirebaseAuth(mockUser: syntheticMockUser)
              ..credentialError = FirebaseAuthException(
                code: 'account-exists-with-different-credential',
                message: 'Account exists with another provider.',
              );
        final FirebaseAuthRepository repoCredFail = FirebaseAuthRepository(
          firebaseAuth: authCredFail,
          androidServerClientId: 'test-client-id',
          isWebOverride: false,
          nativeGoogleIdTokenProvider: (_) async => 'synthetic-oidc-id-token',
        );
        await expectLater(
          repoCredFail.signInWithGoogle(),
          throwsA(
            isA<FirebaseAuthException>().having(
              (FirebaseAuthException e) => e.code,
              'code',
              'account-exists-with-different-credential',
            ),
          ),
        );
        expect(authCredFail.credentialCalls, 1);
        expect(authCredFail.providerCalls, 0);
      },
    );
  });
}

class _RecordingMockFirebaseAuth extends MockFirebaseAuth {
  int popupCalls = 0;
  int providerCalls = 0;
  int credentialCalls = 0;
  FirebaseAuthException? popupError;
  FirebaseAuthException? providerError;
  FirebaseAuthException? credentialError;

  _RecordingMockFirebaseAuth({super.mockUser});

  @override
  Future<UserCredential> signInWithPopup(AuthProvider provider) async {
    popupCalls++;
    if (popupError != null) {
      final FirebaseAuthException err = popupError!;
      popupError = null;
      throw err;
    }
    return super.signInWithPopup(provider);
  }

  @override
  Future<UserCredential> signInWithProvider(AuthProvider provider) async {
    providerCalls++;
    if (providerError != null) {
      final FirebaseAuthException err = providerError!;
      providerError = null;
      throw err;
    }
    return super.signInWithProvider(provider);
  }

  @override
  Future<UserCredential> signInWithCredential(AuthCredential? credential) async {
    credentialCalls++;
    if (credentialError != null) {
      final FirebaseAuthException err = credentialError!;
      credentialError = null;
      throw err;
    }
    return super.signInWithCredential(credential);
  }
}
