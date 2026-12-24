import 'package:flutter_test/flutter_test.dart';
import 'package:garage/config/app_constants.dart';
import 'package:garage/domain/domain.dart';

void main() {
  final DateTime fixedNow = DateTime.utc(2026, 5, 30, 15, 30);
  final DateTime localNow = DateTime(2026, 5, 30, 10, 30);

  UserPreferences validPrefs({String uid = 'test-uid-001'}) =>
      UserPreferences.defaults(uid: uid, now: fixedNow);

  Vehicle validVehicle() => KiaRio2012GlpTemplate.defaultVehicle(
    now: fixedNow,
    currentOdometerKm: 116000,
    baselineCompleted: true,
  );

  MaintenancePlanItem validPlanItem({
    String id = 'engine_oil',
    int? intervalKm = 7000,
    int? intervalMonths = 6,
  }) => MaintenancePlanItem(
    id: id,
    templateKey: 'engine_oil',
    name: 'Aceite de motor y filtro',
    category: MaintenanceCategory.engine,
    actionType: MaintenanceActionType.replace,
    intervalKm: intervalKm,
    intervalMonths: intervalMonths,
    specNote: '3.6 L 5W-30 API SP',
    criticality: Criticality.high,
    lastDoneKm: 109600,
    lastDoneDate: DateTime.utc(2026, 1, 30),
    active: true,
    sortOrder: 1,
    createdAt: fixedNow,
    updatedAt: fixedNow,
  );

  MaintenanceRecord validRecord({
    String id = 'rec_1',
    List<MaintenancePart>? parts,
    double laborCost = 50.0,
    List<String> linkedPlanItemIds = const <String>['engine_oil'],
  }) => MaintenanceRecord.create(
    id: id,
    date: DateTime.utc(2026, 5, 30),
    odometerKm: 116000,
    type: MaintenanceRecordType.preventive,
    category: MaintenanceCategory.engine,
    title: 'Cambio de aceite y filtro',
    workshop: 'Taller Demo Lima',
    laborCost: laborCost,
    parts:
        parts ??
        <MaintenancePart>[
          MaintenancePart.create(
            name: 'Aceite 5W-30',
            brand: 'Liqui Moly',
            partNumber: 'LM-5W30',
            quantity: 3.6,
            unitCost: 45.0,
          ),
        ],
    linkedPlanItemIds: linkedPlanItemIds,
    notes: 'Servicio completo',
    createdAt: fixedNow,
    updatedAt: fixedNow,
  );

  OdometerLog validLog({String id = 'odo_1'}) => OdometerLog(
    id: id,
    date: DateTime.utc(2026, 5, 30),
    odometerKm: 116000,
    source: OdometerLogSource.manual,
    createdAt: fixedNow,
  );

  group('Domain Enums', () {
    test('wire values match AppConstants 1:1 and round-trip cleanly', () {
      expect(
        MaintenanceCategory.values.map((e) => e.toWire()).toList(),
        AppConstants.maintenanceCategories,
      );
      expect(
        MaintenanceActionType.values.map((e) => e.toWire()).toList(),
        AppConstants.maintenanceActionTypes,
      );
      expect(
        Criticality.values.map((e) => e.toWire()).toList(),
        AppConstants.criticalities,
      );
      expect(
        MaintenanceRecordType.values.map((e) => e.toWire()).toList(),
        AppConstants.maintenanceRecordTypes,
      );
      expect(
        OdometerLogSource.values.map((e) => e.toWire()).toList(),
        AppConstants.odometerLogSources,
      );
      expect(
        AppThemePreference.values.map((e) => e.toWire()).toList(),
        AppConstants.supportedThemeModes,
      );

      for (final MaintenanceCategory value in MaintenanceCategory.values) {
        expect(MaintenanceCategory.fromWire(value.wireValue), value);
        expect(MaintenanceCategory.tryFromWire(value.wireValue), value);
        expect(value.labelEs, isNotEmpty);
      }
      for (final MaintenanceActionType value in MaintenanceActionType.values) {
        expect(MaintenanceActionType.fromWire(value.wireValue), value);
        expect(MaintenanceActionType.tryFromWire(value.wireValue), value);
      }
      for (final Criticality value in Criticality.values) {
        expect(Criticality.fromWire(value.wireValue), value);
      }
      for (final MaintenanceRecordType value in MaintenanceRecordType.values) {
        expect(MaintenanceRecordType.fromWire(value.wireValue), value);
      }
      for (final OdometerLogSource value in OdometerLogSource.values) {
        expect(OdometerLogSource.fromWire(value.wireValue), value);
      }
      for (final MaintenanceStatus value in MaintenanceStatus.values) {
        expect(MaintenanceStatus.fromWire(value.wireValue), value);
      }
      for (final DominantTrigger value in DominantTrigger.values) {
        expect(DominantTrigger.fromWire(value.wireValue), value);
      }
      for (final AppThemePreference value in AppThemePreference.values) {
        expect(AppThemePreference.fromWire(value.wireValue), value);
      }

      expect(
        () => MaintenanceCategory.fromWire('invalid'),
        throwsFormatException,
      );
      expect(MaintenanceCategory.tryFromWire('invalid'), isNull);
      expect(MaintenanceCategory.tryFromWire(null), isNull);
      expect(() => DominantTrigger.fromWire('unknown'), throwsFormatException);
      expect(DominantTrigger.tryFromWire(null), isNull);
      expect(
        MaintenanceStatus.overdue.severityRank,
        greaterThan(MaintenanceStatus.dueSoon.severityRank),
      );
      expect(
        MaintenanceStatus.overdue.sortRank,
        lessThan(MaintenanceStatus.dueSoon.sortRank),
      );
      expect(Criticality.high.sortRank, lessThan(Criticality.medium.sortRank));
    });
  });

  group('Domain Models — Immutability, copyWith, Equality & JSON Round-Trip', () {
    test('UserPreferences defaults, copyWith, UTC equality, and JSON round-trip', () {
      final UserPreferences prefs = UserPreferences.defaults(
        uid: 'test-uid-1',
        now: localNow,
      );
      expect(prefs.currency, 'PEN');
      expect(prefs.currencySymbol, 'S/');
      expect(prefs.distanceUnit, 'km');
      expect(prefs.kmThreshold, 1000);
      expect(prefs.daysThreshold, 30);
      expect(prefs.odometerReminderDays, 14);
      expect(prefs.defaultKmPerDay, 35.0);
      expect(prefs.themeMode, AppThemePreference.system);

      final UserPreferences roundTripped = UserPreferences.fromJson(
        prefs.toJson(),
      );
      expect(roundTripped, equals(prefs));
      expect(roundTripped.hashCode, equals(prefs.hashCode));
      expect(prefs.toJson().keys.toSet(), UserPreferences.firestoreFields);

      final UserPreferences usd = prefs.copyWith(
        currency: 'USD',
        themeMode: AppThemePreference.dark,
        onboardingCompleted: true,
      );
      expect(usd.currencySymbol, r'$');
      expect(usd.themeMode, AppThemePreference.dark);
      expect(usd.onboardingCompleted, isTrue);
    });

    test('Vehicle copyWith, displayName, hasPlate, and JSON round-trip with idOverride', () {
      final Vehicle v = validVehicle();
      expect(v.hasPlate, isFalse);
      expect(v.displayName, 'Kia Rio Hatchback 1.4 HB AT (UB) (2012)');
      final Vehicle withPlate = v.copyWith(
        plate: 'TST-007',
        vin: 'TESTVIN0000000001',
        engineSerial: 'TESTENG0000001',
      );
      expect(withPlate.hasPlate, isTrue);
      final Map<String, dynamic> json = withPlate.toJson();
      expect(json.keys.toSet(), <String>{'id', ...Vehicle.firestoreFields});
      expect(Vehicle.fromJson(json), equals(withPlate));
      expect(
        Vehicle.fromJson(json, idOverride: 'alt_id').id,
        equals('alt_id'),
      );
    });

    test('MaintenancePlanItem copyWith clears nullable fields explicitly and round-trips JSON', () {
      final MaintenancePlanItem item = validPlanItem();
      expect(item.hasValidInterval, isTrue);
      expect(item.hasKmTrigger, isTrue);
      expect(item.hasTimeTrigger, isTrue);
      expect(item.isLegal, isFalse);

      final MaintenancePlanItem cleared = item.copyWith(
        clearTemplateKey: true,
        clearIntervalKm: true,
        clearLastDoneKm: true,
        clearLastDoneDate: true,
      );
      expect(cleared.templateKey, isNull);
      expect(cleared.intervalKm, isNull);
      expect(cleared.lastDoneKm, isNull);
      expect(cleared.lastDoneDate, isNull);
      expect(cleared.intervalMonths, 6);

      final Map<String, dynamic> json = cleared.toJson();
      expect(json.containsKey('templateKey'), isTrue);
      expect(json['templateKey'], isNull);
      expect(json.containsKey('lastDoneKm'), isTrue);
      expect(json['lastDoneKm'], isNull);
      expect(MaintenancePlanItem.fromJson(json), equals(cleared));
      expect(MaintenancePlanItem.fromJson(json).hashCode, cleared.hashCode);
    });

    test('MaintenancePart fractional auto-calc, copyWith recompute vs override, verbatim fromJson', () {
      final MaintenancePart oil = MaintenancePart.create(
        name: 'Aceite 5W-30',
        brand: 'Liqui Moly',
        partNumber: 'LM-5W30',
        quantity: 3.6,
        unitCost: 45.0,
      );
      expect(oil.subtotal, 162.0);

      final MaintenancePart updatedQty = oil.copyWith(quantity: 4.0);
      expect(updatedQty.subtotal, 180.0);

      final MaintenancePart updatedPrice = oil.copyWith(unitCost: 33.33);
      expect(updatedPrice.subtotal, 119.99);

      final MaintenancePart tampered = oil.copyWith(subtotal: 999.0);
      expect(tampered.subtotal, 999.0);

      final MaintenancePart parsedTampered = MaintenancePart.fromJson(
        tampered.toJson(),
      );
      expect(parsedTampered.subtotal, 999.0);
      expect(parsedTampered, equals(tampered));
    });

    test('MaintenanceRecord create/copyWith auto-calc, unmodifiable lists, verbatim fromJson', () {
      final MaintenanceRecord rec = validRecord();
      expect(rec.partsCost, 162.0);
      expect(rec.laborCost, 50.0);
      expect(rec.totalCost, 212.0);
      expect(() => rec.parts.add(rec.parts.first), throwsUnsupportedError);
      expect(() => rec.linkedPlanItemIds.add('soat'), throwsUnsupportedError);

      // Labor-only record
      final MaintenanceRecord laborOnly = MaintenanceRecord.create(
        id: 'rec_legal',
        date: DateTime.utc(2026, 5, 30),
        odometerKm: 116000,
        type: MaintenanceRecordType.legal,
        category: MaintenanceCategory.legal,
        title: 'Renovación SOAT',
        laborCost: 62.0,
        createdAt: fixedNow,
      );
      expect(laborOnly.partsCost, 0.0);
      expect(laborOnly.totalCost, 62.0);

      // Parts-only record
      final MaintenanceRecord partsOnly = MaintenanceRecord.create(
        id: 'rec_parts',
        date: DateTime.utc(2026, 5, 30),
        odometerKm: 116000,
        title: 'Filtro de cabina',
        parts: <MaintenancePart>[
          MaintenancePart.create(name: 'Filtro', quantity: 1, unitCost: 37.5),
        ],
        createdAt: fixedNow,
      );
      expect(partsOnly.laborCost, 0.0);
      expect(partsOnly.partsCost, 37.5);
      expect(partsOnly.totalCost, 37.5);

      // copyWith auto-recomputes totalCost when laborCost changes
      final MaintenanceRecord updatedLabor = rec.copyWith(laborCost: 100.0);
      expect(updatedLabor.totalCost, 262.0);

      // Tampered total preserved verbatim through fromJson
      final MaintenanceRecord tampered = rec.copyWith(totalCost: 9999.0);
      final MaintenanceRecord parsedTampered = MaintenanceRecord.fromJson(
        tampered.toJson(),
      );
      expect(parsedTampered.totalCost, 9999.0);
      expect(parsedTampered, equals(tampered));
    });

    test('OdometerLog, AppUser, GarageSnapshot, and BackupBundle round-trip & equality', () {
      final OdometerLog log = validLog();
      expect(OdometerLog.fromJson(log.toJson()), equals(log));
      expect(OdometerLog.fromJson(log.toJson()).hashCode, equals(log.hashCode));

      const AppUser user = AppUser(
        uid: 'u1',
        displayName: 'Test User',
        email: 'testuser@example.com',
      );
      final AppUser clearedUser = user.copyWith(
        clearDisplayName: true,
        clearEmail: true,
      );
      expect(clearedUser.displayName, isNull);
      expect(clearedUser.email, isNull);

      final GarageSnapshot emptySnap = GarageSnapshot.empty(
        uid: 'u1',
        now: fixedNow,
      );
      expect(emptySnap.hasVehicle, isFalse);
      final GarageSnapshot withVeh = emptySnap.copyWith(
        vehicle: validVehicle(),
      );
      expect(withVeh.hasVehicle, isTrue);
      expect(withVeh.copyWith(clearVehicle: true).hasVehicle, isFalse);

      final BackupBundle bundle = BackupBundle.create(
        exportedAt: fixedNow,
        preferences: validPrefs(),
        vehicle: validVehicle(),
        maintenancePlan: <MaintenancePlanItem>[validPlanItem()],
        maintenanceRecords: <MaintenanceRecord>[validRecord()],
        odometerLogs: <OdometerLog>[log],
      );
      final BackupBundle parsed = BackupBundle.fromJson(bundle.toJson());
      expect(parsed, equals(bundle));
      expect(parsed.hashCode, equals(bundle.hashCode));
    });
  });

  group('DomainValidators — BVA & Firestore Rules Parity', () {
    test('docId, uid, and validateMapKeys', () {
      expect(DomainValidators.isValidDocId(''), isFalse);
      expect(DomainValidators.isValidDocId('a'), isTrue);
      expect(DomainValidators.isValidDocId('a' * 64), isTrue);
      expect(DomainValidators.isValidDocId('a' * 65), isFalse);
      expect(DomainValidators.isValidDocId('bad/id'), isFalse);
      expect(DomainValidators.isValidDocId('ok_id-123'), isTrue);
      expect(DomainValidators.isValidDocId('__name__'), isFalse);
      expect(DomainValidators.isValidDocId('__reserved__'), isFalse);
      expect(DomainValidators.isValidDocId('____'), isFalse);
      expect(DomainValidators.isValidDocId('__'), isFalse);
      expect(DomainValidators.isValidDocId('__prefix'), isTrue);
      expect(DomainValidators.isValidDocId('suffix__'), isTrue);
      expect(DomainValidators.isValidDocId('_single_'), isTrue);

      for (final String reservedId in const <String>[
        '__name__',
        '__reserved__',
        '____',
        '__',
      ]) {
        expect(
          DomainValidators.validateVehicle(
            validVehicle().copyWith(id: reservedId),
          ).isValid,
          isFalse,
        );
        expect(
          DomainValidators.validatePlanItem(
            validPlanItem(id: reservedId),
          ).isValid,
          isFalse,
        );
        expect(
          DomainValidators.validateRecord(
            validRecord(id: reservedId),
          ).isValid,
          isFalse,
        );
        expect(
          DomainValidators.validateOdometerLog(
            validLog(id: reservedId),
          ).isValid,
          isFalse,
        );
      }

      expect(DomainValidators.isValidUid(''), isFalse);
      expect(DomainValidators.isValidUid('   '), isFalse);
      expect(DomainValidators.isValidUid('u/1'), isFalse);
      expect(DomainValidators.isValidUid('.'), isFalse);
      expect(DomainValidators.isValidUid('..'), isFalse);
      expect(DomainValidators.isValidUid('__'), isFalse);
      expect(DomainValidators.isValidUid('__reserved__'), isFalse);
      expect(DomainValidators.isValidUid(' user '), isFalse);
      expect(DomainValidators.isValidUid('a b'), isFalse);
      expect(DomainValidators.isValidUid('a\tb'), isFalse);
      expect(DomainValidators.isValidUid('a\nb'), isFalse);
      expect(DomainValidators.isValidUid('\x00'), isFalse);
      expect(DomainValidators.isValidUid('\x07'), isFalse);
      expect(DomainValidators.isValidUid('\x1F'), isFalse);
      expect(DomainValidators.isValidUid('\x7F'), isFalse);
      expect(DomainValidators.isValidUid('u\x00id'), isFalse);
      expect(DomainValidators.isValidUid('u\x07id'), isFalse);
      expect(DomainValidators.isValidUid('u\x1Fid'), isFalse);
      expect(DomainValidators.isValidUid('u\x7Fid'), isFalse);
      expect(DomainValidators.isValidUid('u' * 128), isTrue);
      expect(DomainValidators.isValidUid('u' * 129), isFalse);
      expect(
        DomainValidators.validateUserPreferences(
          validPrefs(uid: '..'),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateUserPreferences(
          validPrefs(uid: '__reserved__'),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateUserPreferences(
          validPrefs(uid: 'uid\x00bad'),
        ).isValid,
        isFalse,
      );

      final ValidationResult mapCheck = DomainValidators.validateMapKeys(
        <String, dynamic>{'a': 1, 'extra': 2},
        requiredKeys: const <String>{'a', 'b'},
        allowedKeys: const <String>{'a', 'b'},
      );
      expect(mapCheck.isValid, isFalse);
      expect(mapCheck.errors.map((e) => e.code), containsAll(<String>[
        'missing_field',
        'unknown_field',
      ]));
    });

    test('UserPreferences exact boundary values', () {
      final UserPreferences base = validPrefs();
      expect(DomainValidators.validateUserPreferences(base).isValid, isTrue);
      expect(
        DomainValidators.validateUserPreferences(
          base,
          expectedUid: 'other',
        ).isValid,
        isFalse,
      );

      // kmThreshold 100..20000
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(kmThreshold: 99),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(kmThreshold: 100),
        ).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(kmThreshold: 20000),
        ).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(kmThreshold: 20001),
        ).isValid,
        isFalse,
      );

      // daysThreshold 1..365
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(daysThreshold: 0),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(daysThreshold: 1),
        ).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(daysThreshold: 365),
        ).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(daysThreshold: 366),
        ).isValid,
        isFalse,
      );

      // odometerReminderDays 0..90
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(odometerReminderDays: -1),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(odometerReminderDays: 0),
        ).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(odometerReminderDays: 90),
        ).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(odometerReminderDays: 91),
        ).isValid,
        isFalse,
      );

      // defaultKmPerDay 1.0..500.0 & non-finite
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(defaultKmPerDay: 0.99),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(defaultKmPerDay: 1.0),
        ).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(defaultKmPerDay: 500.0),
        ).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(defaultKmPerDay: 500.01),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(defaultKmPerDay: double.nan),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(currency: 'EUR'),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateUserPreferences(
          base.copyWith(distanceUnit: 'yd'),
        ).isValid,
        isFalse,
      );
    });

    test('Vehicle exact boundary values', () {
      final Vehicle v = validVehicle();
      expect(DomainValidators.validateVehicle(v).isValid, isTrue);

      expect(
        DomainValidators.validateVehicle(v.copyWith(make: '   ')).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateVehicle(v.copyWith(make: 'x' * 61)).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateVehicle(v.copyWith(yearFabrication: 1949)).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateVehicle(v.copyWith(yearFabrication: 1950)).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validateVehicle(v.copyWith(yearModel: 2100)).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validateVehicle(v.copyWith(yearModel: 2101)).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateVehicle(v.copyWith(plate: 'A' * 20)).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validateVehicle(v.copyWith(plate: 'A' * 21)).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateVehicle(v.copyWith(vin: 'V' * 31)).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateVehicle(
          v.copyWith(engineSerial: 'S' * 41),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateVehicle(
          v.copyWith(currentOdometerKm: -1),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateVehicle(
          v.copyWith(currentOdometerKm: 0),
        ).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validateVehicle(
          v.copyWith(currentOdometerKm: 2000000),
        ).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validateVehicle(
          v.copyWith(currentOdometerKm: 2000001),
        ).isValid,
        isFalse,
      );
    });

    test('MaintenancePlanItem exact boundaries & both-null interval invariant', () {
      final MaintenancePlanItem item = validPlanItem();
      expect(DomainValidators.validatePlanItem(item).isValid, isTrue);

      final MaintenancePlanItem bothNull = item.copyWith(
        clearIntervalKm: true,
        clearIntervalMonths: true,
      );
      final ValidationResult bothNullRes = DomainValidators.validatePlanItem(
        bothNull,
      );
      expect(bothNullRes.isValid, isFalse);
      expect(bothNullRes.errors.first.code, 'invariant_violation');

      expect(
        DomainValidators.validatePlanItem(
          item.copyWith(intervalKm: 499),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validatePlanItem(
          item.copyWith(intervalKm: 500),
        ).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validatePlanItem(
          item.copyWith(intervalKm: 500000),
        ).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validatePlanItem(
          item.copyWith(intervalKm: 500001),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validatePlanItem(
          item.copyWith(intervalMonths: 0),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validatePlanItem(
          item.copyWith(intervalMonths: 1),
        ).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validatePlanItem(
          item.copyWith(intervalMonths: 240),
        ).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validatePlanItem(
          item.copyWith(intervalMonths: 241),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validatePlanItem(
          item.copyWith(specNote: 'n' * 601),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validatePlanItem(
          item.copyWith(sortOrder: -1),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validatePlanItem(
          item.copyWith(sortOrder: 1001),
        ).isValid,
        isFalse,
      );
    });

    test('MaintenancePart & MaintenanceRecord exact boundaries, caps, and cost integrity', () {
      final MaintenancePart part = MaintenancePart.create(
        name: 'Aceite',
        quantity: 0.01,
        unitCost: 100.0,
      );
      expect(DomainValidators.validatePart(part).isValid, isTrue);
      expect(
        DomainValidators.validatePart(part.copyWith(quantity: 0.009)).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validatePart(part.copyWith(quantity: 1000.0)).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validatePart(part.copyWith(quantity: 1000.01)).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validatePart(part.copyWith(subtotal: 99.0)).isValid,
        isFalse,
      );

      final MaintenanceRecord rec = validRecord();
      expect(DomainValidators.validateRecord(rec, now: fixedNow).isValid, isTrue);

      // +1 day allowed, +2 days rejected
      expect(
        DomainValidators.validateRecord(
          rec.copyWith(date: DateTime.utc(2026, 5, 31)),
          now: fixedNow,
        ).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validateRecord(
          rec.copyWith(date: DateTime.utc(2026, 6, 1)),
          now: fixedNow,
        ).isValid,
        isFalse,
      );

      // Parts cap 50 vs 51
      final List<MaintenancePart> fiftyParts = List<MaintenancePart>.generate(
        50,
        (int i) => MaintenancePart.create(
          name: 'Parte $i',
          quantity: 1,
          unitCost: 10,
        ),
      );
      expect(
        DomainValidators.validateRecord(
          validRecord(parts: fiftyParts),
        ).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validateRecord(
          validRecord(parts: <MaintenancePart>[...fiftyParts, part]),
        ).isValid,
        isFalse,
      );

      // Linked plan item IDs cap 30 vs 31 & uniqueness
      final List<String> thirtyIds = List<String>.generate(
        30,
        (int i) => 'plan_$i',
      );
      expect(
        DomainValidators.validateRecord(
          validRecord(linkedPlanItemIds: thirtyIds),
        ).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validateRecord(
          validRecord(linkedPlanItemIds: <String>[...thirtyIds, 'plan_30']),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateRecord(
          validRecord(linkedPlanItemIds: const <String>['p1', 'p1']),
        ).isValid,
        isFalse,
      );

      // Mismatched totalCost & partsCost
      expect(
        DomainValidators.validateRecord(
          rec.copyWith(totalCost: rec.totalCost + 1.0),
        ).errorForField('totalCost'),
        isNotNull,
      );
      expect(
        DomainValidators.validateRecord(
          rec.copyWith(partsCost: rec.partsCost + 1.0, totalCost: rec.totalCost + 1.0),
        ).errorForField('partsCost'),
        isNotNull,
      );
    });

    test('OdometerLog and BackupBundle duplicate IDs & caps validation', () {
      final OdometerLog log = validLog();
      expect(
        DomainValidators.validateOdometerLog(log, now: fixedNow).isValid,
        isTrue,
      );
      expect(
        DomainValidators.validateOdometerLog(
          log.copyWith(odometerKm: -1),
        ).isValid,
        isFalse,
      );
      expect(
        DomainValidators.validateOdometerLog(
          log.copyWith(date: DateTime.utc(2026, 6, 2)),
          now: fixedNow,
        ).isValid,
        isFalse,
      );

      final BackupBundle dupBundle = BackupBundle.create(
        exportedAt: fixedNow,
        preferences: validPrefs(),
        vehicle: validVehicle(),
        maintenancePlan: <MaintenancePlanItem>[
          validPlanItem(id: 'dup_plan'),
          validPlanItem(id: 'dup_plan'),
        ],
        maintenanceRecords: <MaintenanceRecord>[
          validRecord(id: 'dup_rec'),
          validRecord(id: 'dup_rec'),
        ],
        odometerLogs: <OdometerLog>[
          validLog(id: 'dup_log'),
          validLog(id: 'dup_log'),
        ],
      );
      final ValidationResult res = DomainValidators.validateBackupBundle(
        dupBundle,
      );
      expect(res.isValid, isFalse);
      expect(
        res.errors.where((e) => e.code == 'duplicate_id').length,
        equals(3),
      );

      // Direct collection cap enforcement (> 200 plan, > 5000 records, > 10000 logs)
      final BackupBundle tooManyPlanBundle = BackupBundle.create(
        exportedAt: fixedNow,
        preferences: validPrefs(),
        vehicle: validVehicle(),
        maintenancePlan: List<MaintenancePlanItem>.generate(
          DomainValidators.maxBackupPlanItems + 1,
          (int i) => validPlanItem(id: 'plan_$i'),
        ),
        maintenanceRecords: const <MaintenanceRecord>[],
        odometerLogs: const <OdometerLog>[],
      );
      final ValidationResult planCapRes = DomainValidators.validateBackupBundle(
        tooManyPlanBundle,
      );
      expect(planCapRes.isValid, isFalse);
      expect(
        planCapRes.errors.any(
          (e) => e.field == 'maintenancePlan' && e.code == 'max_items_exceeded',
        ),
        isTrue,
      );

      final BackupBundle tooManyRecordsBundle = BackupBundle.create(
        exportedAt: fixedNow,
        preferences: validPrefs(),
        vehicle: validVehicle(),
        maintenancePlan: const <MaintenancePlanItem>[],
        maintenanceRecords: List<MaintenanceRecord>.generate(
          DomainValidators.maxBackupRecords + 1,
          (int i) => validRecord(id: 'rec_$i'),
        ),
        odometerLogs: const <OdometerLog>[],
      );
      final ValidationResult recCapRes = DomainValidators.validateBackupBundle(
        tooManyRecordsBundle,
      );
      expect(recCapRes.isValid, isFalse);
      expect(
        recCapRes.errors.any(
          (e) =>
              e.field == 'maintenanceRecords' && e.code == 'max_items_exceeded',
        ),
        isTrue,
      );

      final BackupBundle tooManyLogsBundle = BackupBundle.create(
        exportedAt: fixedNow,
        preferences: validPrefs(),
        vehicle: validVehicle(),
        maintenancePlan: const <MaintenancePlanItem>[],
        maintenanceRecords: const <MaintenanceRecord>[],
        odometerLogs: List<OdometerLog>.generate(
          DomainValidators.maxBackupOdometerLogs + 1,
          (int i) => validLog(id: 'log_$i'),
        ),
      );
      final ValidationResult logCapRes = DomainValidators.validateBackupBundle(
        tooManyLogsBundle,
      );
      expect(logCapRes.isValid, isFalse);
      expect(
        logCapRes.errors.any(
          (e) => e.field == 'odometerLogs' && e.code == 'max_items_exceeded',
        ),
        isTrue,
      );
    });

    test('Strict ISO-8601 UTC date parser and all 6 model fromJson factories reject malformed/rolled-over/out-of-range dates', () {
      // Valid ISO-8601 formats
      expect(
        tryParseStrictIso8601Utc('2024-02-29T00:00:00Z'),
        DateTime.utc(2024, 2, 29),
      );
      expect(
        tryParseStrictIso8601Utc('2026-05-30T14:30:00z'),
        DateTime.utc(2026, 5, 30, 14, 30),
      );
      expect(
        tryParseStrictIso8601Utc('2026-05-30T09:30:00-05:00'),
        DateTime.utc(2026, 5, 30, 14, 30),
      );
      expect(
        tryParseStrictIso8601Utc('2026-05-30T09:30:00-0500'),
        DateTime.utc(2026, 5, 30, 14, 30),
      );
      expect(
        tryParseStrictIso8601Utc('2026-05-30T14:30:15.123456789Z'),
        DateTime.utc(2026, 5, 30, 14, 30, 15, 123, 456),
      );
      expect(
        tryParseStrictIso8601Utc('2026-05-30'),
        DateTime.utc(2026, 5, 30),
      );
      expect(
        tryParseStrictIso8601Utc('0001-01-01T00:00:00Z'),
        DateTime.utc(1, 1, 1),
      );
      expect(
        tryParseStrictIso8601Utc('9999-12-31T23:59:59Z'),
        DateTime.utc(9999, 12, 31, 23, 59, 59),
      );

      // Invalid / rolled-over / non-ISO / out-of-range dates
      const List<String> invalidDates = <String>[
        '',
        '   ',
        '12345678',
        '00000000',
        '0000-01-01T00:00:00Z',
        '-271821-04-20T00:00:00Z',
        '+275760-09-13T00:00:00Z',
        '99999-01-01T00:00:00Z',
        '2026-02-29T00:00:00Z',
        '2026-02-31T00:00:00Z',
        '2026-99-99T00:00:00Z',
        '2026-13-45T99:99:99Z',
        '2026-05-30T24:00:00Z',
        '2026-05-30T12:60:00Z',
        '2026-05-30T12:00:60Z',
        '2026-05-30T12:00:00+24:00',
        '2026-05-30T12:00:00+05:60',
        '0001-01-01T00:00:00+05:00',
        '9999-12-31T23:00:00-05:00',
        '2026-05-30T14:00:00Z trailing',
        '2026-05-30T00:00:00Z\n',
        ' 2026-05-30T00:00:00Z ',
        '2026-05-30T00:00:00Z ',
        ' 2026-05-30T00:00:00Z',
        '\t2026-05-30\r\n',
        '\uFEFF2026-05-30\u00A0',
      ];
      for (final String bad in invalidDates) {
        expect(
          tryParseStrictIso8601Utc(bad),
          isNull,
          reason: 'Expected null for invalid ISO date "$bad"',
        );
        expect(
          () => parseStrictIso8601Utc(bad),
          throwsFormatException,
          reason: 'Expected FormatException for invalid ISO date "$bad"',
        );
      }

      // Verify all 6 model fromJson factories reject invalid ISO dates
      const List<String> sampleAttacks = <String>[
        '2026-02-31T00:00:00Z',
        '12345678',
        '00000000',
        '-271821-04-20T00:00:00Z',
        '99999-01-01T00:00:00Z',
        '2026-05-30T00:00:00Z\n',
        ' 2026-05-30T00:00:00Z ',
        '\t2026-05-30\r\n',
        '\uFEFF2026-05-30\u00A0',
      ];
      final BackupBundle validBundle = BackupBundle.create(
        exportedAt: fixedNow,
        preferences: validPrefs(),
        vehicle: validVehicle(),
        maintenancePlan: <MaintenancePlanItem>[validPlanItem()],
        maintenanceRecords: <MaintenanceRecord>[validRecord()],
        odometerLogs: <OdometerLog>[validLog()],
      );

      for (final String badDate in sampleAttacks) {
        final Map<String, dynamic> prefsJson = validPrefs().toJson()
          ..['createdAt'] = badDate;
        expect(
          () => UserPreferences.fromJson(prefsJson),
          throwsFormatException,
        );

        final Map<String, dynamic> vehicleJson = validVehicle().toJson()
          ..['lastOdometerDate'] = badDate;
        expect(() => Vehicle.fromJson(vehicleJson), throwsFormatException);

        final Map<String, dynamic> planJson = validPlanItem().toJson()
          ..['lastDoneDate'] = badDate;
        expect(
          () => MaintenancePlanItem.fromJson(planJson),
          throwsFormatException,
        );

        final Map<String, dynamic> recordJson = validRecord().toJson()
          ..['date'] = badDate;
        expect(
          () => MaintenanceRecord.fromJson(recordJson),
          throwsFormatException,
        );

        final Map<String, dynamic> logJson = validLog().toJson()
          ..['date'] = badDate;
        expect(() => OdometerLog.fromJson(logJson), throwsFormatException);

        final Map<String, dynamic> bundleJson = validBundle.toJson()
          ..['exportedAt'] = badDate;
        expect(() => BackupBundle.fromJson(bundleJson), throwsFormatException);
      }
    });
  });
}
