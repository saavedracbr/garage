import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:garage/config/app_constants.dart';
import 'package:garage/firebase_options.dart';

/// Runtime Firebase and named Firestore (`garage-db`) configuration facade.
///
/// Consumed by `lib/main.dart` (M1/M4) and `lib/data/` (M3). Must NEVER be
/// imported by `lib/domain/`.
abstract final class FirebaseConfig {
  /// Named Cloud Firestore Enterprise database ID (`'garage-db'`).
  static const String firestoreDatabaseId = AppConstants.firestoreDatabaseId;

  /// Optional Web OAuth client ID (`client_type: 3` from `google-services.json`)
  /// used by `google_sign_in` on Android when available.
  static String? get androidServerClientId =>
      DefaultFirebaseOptions.androidServerClientId;

  /// Whether live Firebase config is populated for Web.
  static bool get isWebConfigured => DefaultFirebaseOptions.isWebConfigured;

  /// Whether live Firebase config is populated for Android.
  static bool get isAndroidConfigured =>
      DefaultFirebaseOptions.isAndroidConfigured;

  /// Whether live Firebase config is populated for the active platform.
  ///
  /// Returns `false` safely in pre-provisioning / ToS-paused state and on
  /// unsupported desktop platforms (e.g., Linux `flutter test` host).
  static bool get isConfigured =>
      DefaultFirebaseOptions.isCurrentPlatformConfigured;

  /// Whether at least one [FirebaseApp] has been initialized.
  static bool get isInitialized => Firebase.apps.isNotEmpty;

  /// Active platform [FirebaseOptions], or `null` when unconfigured/unsupported.
  static FirebaseOptions? get currentOptionsOrNull =>
      isConfigured ? DefaultFirebaseOptions.currentPlatform : null;

  /// Active Firebase `projectId`, or `null` when unconfigured/unsupported.
  static String? get projectId => currentOptionsOrNull?.projectId;

  static final Set<String> _configuredFirestoreKeys = <String>{};

  /// Initializes Firebase and configures offline-first Firestore persistence on
  /// the named `garage-db` database if and only if [isConfigured] is `true`.
  ///
  /// Returns `true` when Firebase is ready for cloud auth/sync, or `false`
  /// when running unconfigured (Preview Mode / ToS-paused bootstrap).
  static Future<bool> initializeIfConfigured() async {
    if (!isConfigured) {
      return false;
    }

    FirebaseApp app;
    if (Firebase.apps.isEmpty) {
      try {
        app = await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      } on FirebaseException catch (e) {
        if (e.code == 'duplicate-app') {
          app = Firebase.app();
        } else {
          rethrow;
        }
      }
    } else {
      app = Firebase.app();
    }

    configureFirestore(app: app);
    return true;
  }

  /// Returns the [FirebaseFirestore] instance strictly bound to the named
  /// `garage-db` Enterprise database (NEVER `(default)`).
  static FirebaseFirestore createFirestoreInstance({FirebaseApp? app}) {
    final FirebaseApp resolvedApp = app ?? Firebase.app();
    return FirebaseFirestore.instanceFor(
      app: resolvedApp,
      databaseId: firestoreDatabaseId,
    );
  }

  /// Applies unified offline-first persistence settings once per app/database
  /// pair (SQLite on Android; multi-tab IndexedDB on Web).
  static FirebaseFirestore configureFirestore({FirebaseApp? app}) {
    final FirebaseApp resolvedApp = app ?? Firebase.app();
    final FirebaseFirestore firestore = createFirestoreInstance(
      app: resolvedApp,
    );
    final String cacheKey = '${resolvedApp.name}|$firestoreDatabaseId';
    if (_configuredFirestoreKeys.add(cacheKey)) {
      firestore.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
        webPersistentTabManager: WebPersistentMultipleTabManager(),
      );
    }
    return firestore;
  }

  /// Clears internal configuration cache for isolated unit tests.
  @visibleForTesting
  static void resetForTesting() {
    _configuredFirestoreKeys.clear();
  }
}
