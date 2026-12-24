import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:garage/config/app_constants.dart';

/// Platform-specific Firebase client options for Android and Web.
///
/// Populated from `gcloud alpha firebase apps sdk-config` outputs for the
/// provisioned Google Cloud Starter Tier project (`northern-provider-jdrm3`)
/// using public client identifiers only — NEVER secrets or user PII.
abstract final class DefaultFirebaseOptions {
  /// Named Firestore Enterprise database ID bound to this application.
  static const String firestoreDatabaseId = AppConstants.firestoreDatabaseId;

  static const String _androidServerClientId =
      '866091227704-7r1n4ma4eef8bjb2ufp0s78b3nsecv4m.apps.googleusercontent.com';

  /// Web OAuth 2.0 client ID (`client_type: 3`) parsed from
  /// `android/app/google-services.json` -> `client[].oauth_client[]`.
  ///
  /// Passed to `GoogleSignIn.instance.initialize(serverClientId: ...)` on
  /// Android; when unavailable or if Credential Manager fails, Android auth
  /// falls back cleanly to `FirebaseAuth.instance.signInWithProvider`.
  static String? get androidServerClientId => _androidServerClientId;

  /// Firebase Web App configuration (`gcloud alpha firebase apps sdk-config`).
  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyB8F-NVY-mb4IaWJJfMNVvIemLfD2yYJqY',
    appId: '1:866091227704:web:ea2e32e4b521602b3c64cd',
    messagingSenderId: '866091227704',
    projectId: 'northern-provider-jdrm3',
    authDomain: 'northern-provider-jdrm3.firebaseapp.com',
    storageBucket: 'northern-provider-jdrm3.firebasestorage.app',
  );

  /// Firebase Android App configuration (`com.saavedracbr.garage`, parsed from
  /// `gcloud alpha firebase apps sdk-config --format="value(configFileContents)"`).
  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyDbKl1iQ5JnwcYn0d2Mkrs-XUpVHzXpaZw',
    appId: '1:866091227704:android:aeb8552e04c9448f3c64cd',
    messagingSenderId: '866091227704',
    projectId: 'northern-provider-jdrm3',
    storageBucket: 'northern-provider-jdrm3.firebasestorage.app',
  );

  static bool _hasValidValues(FirebaseOptions options) {
    return options.apiKey.isNotEmpty &&
        options.appId.isNotEmpty &&
        options.messagingSenderId.isNotEmpty &&
        options.projectId.isNotEmpty &&
        !options.apiKey.startsWith('REPLACE_') &&
        !options.projectId.startsWith('REPLACE_');
  }

  /// Whether live Firebase Web SDK options have been populated.
  static bool get isWebConfigured => _hasValidValues(web);

  /// Whether live Firebase Android SDK options have been populated.
  static bool get isAndroidConfigured => _hasValidValues(android);

  /// Safe check for the current platform that NEVER throws on unsupported
  /// platforms (e.g., Linux unit-test runners, macOS, Windows, iOS, Fuchsia).
  static bool get isCurrentPlatformConfigured {
    if (kIsWeb) {
      return isWebConfigured;
    }
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => isAndroidConfigured,
      TargetPlatform.iOS ||
      TargetPlatform.macOS ||
      TargetPlatform.windows ||
      TargetPlatform.linux ||
      TargetPlatform.fuchsia =>
        false,
    };
  }

  /// Returns the [FirebaseOptions] for the current supported platform (`web` or
  /// `android`), throwing an [UnsupportedError] on all other platforms.
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => android,
      TargetPlatform.iOS => throw UnsupportedError(
        'DefaultFirebaseOptions have not been configured for iOS.',
      ),
      TargetPlatform.macOS => throw UnsupportedError(
        'DefaultFirebaseOptions have not been configured for macOS.',
      ),
      TargetPlatform.windows => throw UnsupportedError(
        'DefaultFirebaseOptions have not been configured for Windows.',
      ),
      TargetPlatform.linux => throw UnsupportedError(
        'DefaultFirebaseOptions have not been configured for Linux.',
      ),
      TargetPlatform.fuchsia => throw UnsupportedError(
        'DefaultFirebaseOptions have not been configured for Fuchsia.',
      ),
    };
  }
}
