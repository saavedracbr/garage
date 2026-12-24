import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:garage/data/data.dart';
import 'package:garage/domain/domain.dart';

void main() {
  final DateTime localNow = DateTime(2026, 6, 15, 10, 30, 45);
  final DateTime utcNow = localNow.toUtc();
  final DateTime utcLater = utcNow.add(const Duration(hours: 2));

  group('FirestoreMappers', () {
    test(
      'UserPreferences round-trips with exact 12 keys and UTC Timestamps',
      () {
        final UserPreferences prefs = UserPreferences(
          uid: 'demo-user-1',
          currency: 'PEN',
          distanceUnit: 'km',
          kmThreshold: 1200,
          daysThreshold: 45,
          odometerReminderDays: 14,
          defaultKmPerDay: 42.5,
          themeMode: AppThemePreference.dark,
          notificationsEnabled: false,
          onboardingCompleted: true,
          createdAt: localNow,
          updatedAt: utcLater,
        );

        final Map<String, dynamic> encoded =
            FirestoreMappers.userPreferencesToFirestore(prefs);
        expect(encoded.keys.toSet(), UserPreferences.firestoreFields);
        expect(encoded['createdAt'], isA<Timestamp>());
        expect(encoded['updatedAt'], isA<Timestamp>());

        // Simulate WASM/JS whole-number double arriving as int.
        final Map<String, dynamic> wasmShaped = Map<String, dynamic>.of(encoded)
          ..['defaultKmPerDay'] = 35;
        final UserPreferences decoded =
            FirestoreMappers.userPreferencesFromFirestore(wasmShaped);
        expect(decoded.defaultKmPerDay, 35.0);
        expect(decoded.createdAt.isUtc, isTrue);
        expect(decoded.updatedAt.isUtc, isTrue);
        expect(decoded.createdAt, utcNow);
        expect(decoded.updatedAt, utcLater);

        final UserPreferences exactDecoded =
            FirestoreMappers.userPreferencesFromFirestore(encoded);
        expect(exactDecoded, prefs);
      },
    );

    test('Vehicle round-trips with exact 18 keys and excludes id', () {
      final Vehicle vehicle = Vehicle(
        id: 'primary',
        make: 'Kia',
        model: 'Rio Hatchback',
        trim: '1.4 HB AT (UB)',
        yearFabrication: 2011,
        yearModel: 2012,
        color: 'Rojo Señal',
        fuelType: 'Bi-combustible GLP',
        engineCode: 'Gamma 1.4L MPI G4FA',
        transmission: 'Automática 4AT (A4CF1)',
        plate: 'TEST-123',
        vin: 'TESTVIN0000000001',
        engineSerial: 'TESTENG0001',
        currentOdometerKm: 116000,
        lastOdometerDate: localNow,
        avgKmPerDay: 40.0,
        baselineCompleted: true,
        createdAt: localNow,
        updatedAt: utcLater,
      );

      final Map<String, dynamic> encoded = FirestoreMappers.vehicleToFirestore(
        vehicle,
      );
      expect(encoded.containsKey('id'), isFalse);
      expect(encoded.keys.toSet(), Vehicle.firestoreFields);
      expect(encoded['lastOdometerDate'], isA<Timestamp>());
      expect(encoded['createdAt'], isA<Timestamp>());
      expect(encoded['updatedAt'], isA<Timestamp>());

      final Vehicle decoded = FirestoreMappers.vehicleFromFirestore(
        'primary',
        encoded,
      );
      expect(decoded, vehicle);
      expect(decoded.lastOdometerDate.isUtc, isTrue);
      expect(decoded.createdAt.isUtc, isTrue);
      expect(decoded.updatedAt.isUtc, isTrue);
    });

    test(
      'MaintenancePlanItem emits explicit nulls for nullable fields and round-trips both null and populated forms',
      () {
        final MaintenancePlanItem timeOnly = MaintenancePlanItem(
          id: 'soat_item',
          templateKey: null,
          name: 'SOAT',
          category: MaintenanceCategory.legal,
          actionType: MaintenanceActionType.legal,
          intervalKm: null,
          intervalMonths: 12,
          specNote: 'Renovación anual obligatoria.',
          criticality: Criticality.high,
          lastDoneKm: null,
          lastDoneDate: null,
          active: true,
          sortOrder: 17,
          createdAt: localNow,
          updatedAt: utcLater,
        );

        final Map<String, dynamic> encodedNulls =
            FirestoreMappers.planItemToFirestore(timeOnly);
        expect(encodedNulls.containsKey('id'), isFalse);
        expect(encodedNulls.keys.toSet(), MaintenancePlanItem.firestoreFields);
        expect(encodedNulls['templateKey'], isNull);
        expect(encodedNulls['intervalKm'], isNull);
        expect(encodedNulls['lastDoneKm'], isNull);
        expect(encodedNulls['lastDoneDate'], isNull);
        expect(
          FirestoreMappers.planItemFromFirestore('soat_item', encodedNulls),
          timeOnly,
        );

        final MaintenancePlanItem full = timeOnly.copyWith(
          id: 'oil_item',
          templateKey: 'engine_oil',
          intervalKm: 7000,
          intervalMonths: 6,
          lastDoneKm: 112000,
          lastDoneDate: localNow,
        );
        final Map<String, dynamic> encodedFull =
            FirestoreMappers.planItemToFirestore(full);
        expect(encodedFull['lastDoneDate'], isA<Timestamp>());
        final MaintenancePlanItem decodedFull =
            FirestoreMappers.planItemFromFirestore('oil_item', encodedFull);
        expect(decodedFull, full);
        expect(decodedFull.lastDoneDate!.isUtc, isTrue);
      },
    );

    test(
      'MaintenanceRecord & MaintenancePart round-trip cleanly and preserve tampered costs verbatim',
      () {
        final MaintenanceRecord record = MaintenanceRecord.create(
          id: 'rec_001',
          date: localNow,
          odometerKm: 116000,
          type: MaintenanceRecordType.preventive,
          category: MaintenanceCategory.engine,
          title: 'Cambio de aceite y filtro',
          workshop: 'Taller Demo',
          laborCost: 50.0,
          parts: <MaintenancePart>[
            MaintenancePart.create(
              name: 'Aceite 5W-30',
              brand: 'Marca Demo',
              partNumber: 'OIL-5W30',
              quantity: 3.6,
              unitCost: 42.5,
            ),
          ],
          linkedPlanItemIds: <String>['plan_engine_oil'],
          notes: 'Sin novedades.',
          createdAt: localNow,
          updatedAt: utcLater,
        );

        final Map<String, dynamic> encoded = FirestoreMappers.recordToFirestore(
          record,
        );
        expect(encoded.containsKey('id'), isFalse);
        expect(encoded.keys.toSet(), MaintenanceRecord.firestoreFields);
        final List<dynamic> encodedParts = encoded['parts'] as List<dynamic>;
        expect(
          (encodedParts.first as Map<String, dynamic>).keys.toSet(),
          MaintenancePart.wireFields,
        );

        // Simulate loose dynamic types from FakeFirebaseFirestore / WASM codecs.
        final Map<String, dynamic> dynamicShaped = Map<String, dynamic>.of(
          encoded,
        );
        dynamicShaped['parts'] = <dynamic>[
          <dynamic, dynamic>{
            'name': 'Aceite 5W-30',
            'brand': 'Marca Demo',
            'partNumber': 'OIL-5W30',
            'quantity': 3.6,
            'unitCost': 42.5,
            'subtotal': 999.99, // Tampered subtotal must stay verbatim!
          },
        ];
        dynamicShaped['laborCost'] = 50; // integer representing double
        dynamicShaped['partsCost'] = 153;
        dynamicShaped['totalCost'] = 777; // Tampered totalCost must stay verbatim!

        final MaintenanceRecord tampered = FirestoreMappers.recordFromFirestore(
          'rec_001',
          dynamicShaped,
        );
        expect(tampered.parts.first.subtotal, 999.99);
        expect(tampered.totalCost, 777.0);
        expect(tampered.date.isUtc, isTrue);

        // DomainValidators must detect both tampered values.
        final ValidationResult validation = DomainValidators.validateRecord(
          tampered,
        );
        expect(validation.hasErrors, isTrue);
        expect(validation.errorForField('parts[0].subtotal'), isNotNull);
        expect(validation.errorForField('totalCost'), isNotNull);

        // Valid round-trip equality.
        final MaintenanceRecord exact = FirestoreMappers.recordFromFirestore(
          'rec_001',
          encoded,
        );
        expect(exact, record);
      },
    );

    test('OdometerLog round-trips with exact 4 keys and excludes id', () {
      final OdometerLog log = OdometerLog(
        id: 'odo_1',
        date: localNow,
        odometerKm: 116000,
        source: OdometerLogSource.onboarding,
        createdAt: localNow,
      );
      final Map<String, dynamic> encoded =
          FirestoreMappers.odometerLogToFirestore(log);
      expect(encoded.containsKey('id'), isFalse);
      expect(encoded.keys.toSet(), OdometerLog.firestoreFields);
      expect(encoded['date'], isA<Timestamp>());
      expect(encoded['createdAt'], isA<Timestamp>());

      final OdometerLog decoded = FirestoreMappers.odometerLogFromFirestore(
        'odo_1',
        encoded,
      );
      expect(decoded, log);
      expect(decoded.date.isUtc, isTrue);
      expect(decoded.createdAt.isUtc, isTrue);
    });

    test('throws FormatException on corrupt field types', () {
      expect(
        () => FirestoreMappers.odometerLogFromFirestore(
          'odo_bad',
          <String, dynamic>{
            'date': 'not-a-timestamp',
            'odometerKm': 1000,
            'source': 'manual',
            'createdAt': Timestamp.fromDate(utcNow),
          },
        ),
        throwsFormatException,
      );
      expect(
        () => FirestoreMappers.odometerLogFromFirestore(
          'odo_bad2',
          <String, dynamic>{
            'date': Timestamp.fromDate(utcNow),
            'odometerKm': 12.5,
            'source': 'manual',
            'createdAt': Timestamp.fromDate(utcNow),
          },
        ),
        throwsFormatException,
      );
      for (final double outOfRangeDouble in <double>[
        1e30,
        -1e30,
        9007199254740994.0,
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        expect(
          () => FirestoreMappers.odometerLogFromFirestore(
            'odo_huge',
            <String, dynamic>{
              'date': Timestamp.fromDate(utcNow),
              'odometerKm': outOfRangeDouble,
              'source': 'manual',
              'createdAt': Timestamp.fromDate(utcNow),
            },
          ),
          throwsFormatException,
          reason: 'Expected FormatException for odometerKm=$outOfRangeDouble',
        );
      }
      // Safe exact whole doubles (as emitted by JS/WASM codecs) decode cleanly.
      final OdometerLog decodedWholeDouble =
          FirestoreMappers.odometerLogFromFirestore(
            'odo_whole_double',
            <String, dynamic>{
              'date': Timestamp.fromDate(utcNow),
              'odometerKm': 116000.0,
              'source': 'manual',
              'createdAt': Timestamp.fromDate(utcNow),
            },
          );
      expect(decodedWholeDouble.odometerKm, 116000);
    });

    test(
      'normalizes sub-millisecond microsecond DateTimes (.123456Z) and Timestamps to millisecond UTC (.123000Z) for Android/Web parity',
      () {
        final DateTime microUtc = DateTime.utc(2026, 6, 15, 10, 30, 45, 123, 456);
        final DateTime expectedMillisUtc = DateTime.utc(
          2026,
          6,
          15,
          10,
          30,
          45,
          123,
          0,
        );
        final DateTime microLocal = microUtc.toLocal();

        // Direct helpers normalize both UTC and local microsecond DateTimes.
        final Timestamp encodedUtc = FirestoreMappers.toTimestamp(microUtc);
        final Timestamp encodedLocal = FirestoreMappers.toTimestamp(microLocal);
        expect(encodedUtc, encodedLocal);
        expect(encodedUtc.nanoseconds, 123000000);
        expect(encodedUtc.nanoseconds % 1000000, 0);
        expect(
          encodedUtc.millisecondsSinceEpoch,
          expectedMillisUtc.millisecondsSinceEpoch,
        );
        expect(FirestoreMappers.toNullableTimestamp(microUtc), encodedUtc);
        expect(FirestoreMappers.toNullableTimestamp(null), isNull);

        // Decoded UTC DateTime is exact .123000Z (microsecond == 0).
        final DateTime decoded = FirestoreMappers.fromTimestamp(
          encodedUtc,
          'createdAt',
        );
        expect(decoded.isUtc, isTrue);
        expect(decoded, expectedMillisUtc);
        expect(decoded.microsecond, 0);
        expect(
          FirestoreMappers.fromTimestamp(microUtc, 'createdAt'),
          expectedMillisUtc,
        );

        // Legacy Android-written Timestamp with sub-millisecond nanoseconds
        // decodes to .123000Z and re-encodes with identical millisecondsSinceEpoch.
        final Timestamp legacyAndroidTs = Timestamp(
          encodedUtc.seconds,
          123456789,
        );
        final DateTime decodedLegacy = FirestoreMappers.fromTimestamp(
          legacyAndroidTs,
          'createdAt',
        );
        expect(decodedLegacy, expectedMillisUtc);
        final Timestamp reEncoded = FirestoreMappers.toTimestamp(decodedLegacy);
        expect(reEncoded.nanoseconds, 123000000);
        expect(
          reEncoded.millisecondsSinceEpoch,
          legacyAndroidTs.millisecondsSinceEpoch,
        );

        // Entity mappers apply the same millisecond UTC normalization.
        final UserPreferences prefs = UserPreferences.defaults(
          uid: 'demo-user-micro',
          now: microUtc,
        );
        final Map<String, dynamic> encodedPrefs =
            FirestoreMappers.userPreferencesToFirestore(prefs);
        expect((encodedPrefs['createdAt'] as Timestamp).nanoseconds, 123000000);
        expect((encodedPrefs['updatedAt'] as Timestamp).nanoseconds, 123000000);

        final MaintenancePlanItem planItem = MaintenancePlanItem(
          id: 'plan_micro',
          name: 'Cambio aceite',
          category: MaintenanceCategory.engine,
          actionType: MaintenanceActionType.replace,
          intervalKm: 7000,
          lastDoneDate: microUtc,
          sortOrder: 1,
          createdAt: microUtc,
          updatedAt: microUtc,
        );
        final Map<String, dynamic> encodedPlan =
            FirestoreMappers.planItemToFirestore(planItem);
        expect((encodedPlan['lastDoneDate'] as Timestamp).nanoseconds, 123000000);
        expect((encodedPlan['createdAt'] as Timestamp).nanoseconds, 123000000);
      },
    );
  });

  group('FirestoreErrorInfo & Exceptions', () {
    test('FirestoreAuthInfo omits email and PII completely from JSON output', () {
      final MockUser mockUser = MockUser(
        uid: 'demo-user-42',
        email: 'synthetic-private@example.invalid',
        displayName: 'Nombre Privado',
        isEmailVerified: true,
        isAnonymous: false,
      );

      final FirestoreAuthInfo authInfo = FirestoreAuthInfo.fromFirebaseUser(
        mockUser,
      );
      final Map<String, dynamic> json = authInfo.toJson();

      expect(authInfo.userId, 'demo-user-42');
      expect(authInfo.isSignedIn, isTrue);
      expect(authInfo.emailVerified, isTrue);
      expect(authInfo.isAnonymous, isFalse);
      expect(json.containsKey('email'), isFalse);
      expect(json.containsKey('displayName'), isFalse);
      expect(jsonEncode(json), isNot(contains('synthetic-private')));
      expect(jsonEncode(json), isNot(contains('example.invalid')));
      expect(jsonEncode(json), isNot(contains('Nombre Privado')));
    });

    test(
      'handleFirestoreError emits structured JSON, marks permission-denied, and returns clean Spanish UX copy',
      () {
        final List<FirestoreErrorInfo> logged = <FirestoreErrorInfo>[];
        final FirebaseException cause = FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Missing or insufficient permissions.',
        );

        expect(
          () => handleFirestoreError(
            error: cause,
            operationType: FirestoreOperationType.write,
            path: 'users/demo-user-1/vehicles/primary',
            authInfo: FirestoreAuthInfo(
              userId: 'demo-user-1',
              isSignedIn: true,
              emailVerified: true,
              isAnonymous: false,
              tenantId: null,
              providerIds: const <String>['google.com'],
            ),
            onErrorLog: logged.add,
          ),
          throwsA(
            isA<GarageFirestoreException>()
                .having((GarageFirestoreException e) => e.isPermissionDenied, 'isPermissionDenied', isTrue)
                .having(
                  (GarageFirestoreException e) => e.info.operationType,
                  'operationType',
                  FirestoreOperationType.write,
                )
                .having(
                  (GarageFirestoreException e) => e.info.path,
                  'path',
                  'users/demo-user-1/vehicles/primary',
                )
                .having(
                  (GarageFirestoreException e) => e.userMessageEs.toLowerCase(),
                  'no tech jargon',
                  allOf(
                    isNot(contains('firestore')),
                    isNot(contains('firebase')),
                    isNot(contains('cloud')),
                  ),
                ),
          ),
        );

        expect(logged, hasLength(1));
        final Map<String, dynamic> decoded =
            jsonDecode(logged.first.toJsonString()) as Map<String, dynamic>;
        expect(decoded['code'], 'permission-denied');
        expect(decoded['operationType'], 'write');
        expect(decoded['path'], 'users/demo-user-1/vehicles/primary');
        expect(
          (decoded['authInfo'] as Map<String, dynamic>)['providerIds'],
          <String>['google.com'],
        );
      },
    );

    test('GarageFirestoreException provides Spanish messages for all common codes', () {
      const List<String> codes = <String>[
        'permission-denied',
        'unauthenticated',
        'unavailable',
        'not-found',
        'invalid-argument',
        'resource-exhausted',
        'unknown',
      ];
      for (final String code in codes) {
        final GarageFirestoreException ex = GarageFirestoreException(
          info: FirestoreErrorInfo(
            error: 'err',
            code: code,
            operationType: FirestoreOperationType.get,
            path: 'users/demo',
            authInfo: const FirestoreAuthInfo.unauthenticated(),
          ),
          cause: StateError('cause'),
        );
        expect(ex.userMessageEs.trim(), isNotEmpty);
        expect(ex.userMessageEs.toLowerCase(), isNot(contains('firebase')));
        expect(ex.userMessageEs.toLowerCase(), isNot(contains('firestore')));
      }
    });
  });
}
