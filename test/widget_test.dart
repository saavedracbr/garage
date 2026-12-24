import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:garage/config/app_constants.dart';
import 'package:garage/config/firebase_config.dart';
import 'package:garage/firebase_options.dart';
import 'package:garage/main.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('GarageApp boots cleanly into Spanish Preview Mode', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const GarageApp());
    await tester.pumpAndSettle();

    expect(find.text(AppConstants.appShortTitle), findsOneWidget);
    expect(find.byKey(const Key('preview_banner')), findsOneWidget);
    expect(find.byKey(const Key('btn_google_signin')), findsOneWidget);
    expect(find.byKey(const Key('nav_tab_status')), findsOneWidget);
    expect(find.byKey(const Key('nav_tab_history')), findsOneWidget);
    expect(find.byKey(const Key('nav_tab_plan')), findsOneWidget);
    expect(find.byKey(const Key('nav_tab_costs')), findsOneWidget);
    expect(find.byKey(const Key('btn_update_odometer')), findsOneWidget);
    expect(find.byKey(const Key('btn_add_record')), findsOneWidget);
    expect(find.text('116,000 km'), findsOneWidget);
  });

  group('AppConstants contract', () {
    test('exposes expected identifiers, palette, and currency defaults', () {
      expect(AppConstants.appName, 'Garage');
      expect(AppConstants.appShortTitle, 'Mi Garage');
      expect(AppConstants.appTitle, 'Mi Garage — Kia Rio 2012');
      expect(AppConstants.firestoreDatabaseId, 'garage-db');
      expect(AppConstants.rojoSenalLightHex, 0xFFC62828);
      expect(AppConstants.rojoSenalDarkHex, 0xFFEF5350);
      expect(AppConstants.defaultCurrency, 'PEN');
      expect(AppConstants.defaultCurrencySymbol, 'S/');
      expect(AppConstants.currencySymbolFor('PEN'), 'S/');
      expect(AppConstants.currencySymbolFor('USD'), r'$');
      expect(AppConstants.currencySymbolFor('EUR'), 'EUR');
    });
  });

  group('DefaultFirebaseOptions & FirebaseConfig contract', () {
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      FirebaseConfig.resetForTesting();
    });

    test('binds to named garage-db database', () {
      expect(DefaultFirebaseOptions.firestoreDatabaseId, 'garage-db');
      expect(FirebaseConfig.firestoreDatabaseId, 'garage-db');
    });

    test('throws UnsupportedError on Linux and iOS platforms', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      expect(
        () => DefaultFirebaseOptions.currentPlatform,
        throwsUnsupportedError,
      );
      expect(DefaultFirebaseOptions.isCurrentPlatformConfigured, isFalse);

      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(
        () => DefaultFirebaseOptions.currentPlatform,
        throwsUnsupportedError,
      );
      expect(DefaultFirebaseOptions.isCurrentPlatformConfigured, isFalse);
    });

    test(
      'exposes live provisioned Web and Android options with matching projectId',
      () {
        expect(DefaultFirebaseOptions.isWebConfigured, isTrue);
        expect(DefaultFirebaseOptions.isAndroidConfigured, isTrue);
        expect(FirebaseConfig.isWebConfigured, isTrue);
        expect(FirebaseConfig.isAndroidConfigured, isTrue);

        expect(DefaultFirebaseOptions.web.projectId, 'northern-provider-jdrm3');
        expect(
          DefaultFirebaseOptions.android.projectId,
          DefaultFirebaseOptions.web.projectId,
        );
        expect(
          DefaultFirebaseOptions.web.messagingSenderId,
          DefaultFirebaseOptions.android.messagingSenderId,
        );
        expect(
          DefaultFirebaseOptions.web.authDomain,
          'northern-provider-jdrm3.firebaseapp.com',
        );
        expect(
          DefaultFirebaseOptions.androidServerClientId,
          isNotNull,
        );
        expect(
          FirebaseConfig.androidServerClientId,
          DefaultFirebaseOptions.androidServerClientId,
        );

        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        expect(DefaultFirebaseOptions.isCurrentPlatformConfigured, isTrue);
        expect(FirebaseConfig.isConfigured, isTrue);
        expect(
          DefaultFirebaseOptions.currentPlatform,
          DefaultFirebaseOptions.android,
        );
        expect(
          FirebaseConfig.currentOptionsOrNull,
          DefaultFirebaseOptions.android,
        );
        expect(FirebaseConfig.projectId, 'northern-provider-jdrm3');
      },
    );

    test(
      'initializeIfConfigured returns false safely on unsupported Linux host',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.linux;
        expect(DefaultFirebaseOptions.isCurrentPlatformConfigured, isFalse);
        expect(FirebaseConfig.isConfigured, isFalse);
        expect(FirebaseConfig.currentOptionsOrNull, isNull);
        expect(FirebaseConfig.projectId, isNull);

        final bool initialized = await FirebaseConfig.initializeIfConfigured();
        expect(initialized, isFalse);
      },
    );
  });
}
