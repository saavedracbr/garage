import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:garage/domain/domain.dart';
import 'package:garage/services/export_service.dart';

/// Inflates every stream object in a generated PDF in document order.
List<String> extractInflatedPdfStreams(Uint8List pdfBytes) {
  final String raw = latin1.decode(pdfBytes);
  final List<String> streams = <String>[];
  int searchPos = 0;
  while (true) {
    final int streamIdx = raw.indexOf('stream\n', searchPos);
    if (streamIdx < 0) break;
    final int dataStart = streamIdx + 'stream\n'.length;
    final int endStreamIdx = raw.indexOf('\nendstream', dataStart);
    if (endStreamIdx < 0) break;
    final Uint8List chunk = Uint8List.sublistView(
      pdfBytes,
      dataStart,
      endStreamIdx,
    );
    try {
      streams.add(latin1.decode(zlib.decode(chunk)));
    } catch (_) {
      streams.add(latin1.decode(chunk));
    }
    searchPos = endStreamIdx + '\nendstream'.length;
  }
  return streams;
}

/// Extracts visible text tokens from a generated PDF by inflating FlateDecode
/// streams and parsing `[(...)]TJ` text operators, enabling non-tautological
/// assertions on rendered PDF text.
String extractPdfRenderedText(Uint8List pdfBytes) {
  final List<String> tokens = <String>[];
  final RegExp tjPattern = RegExp(r'\[\(((?:\\.|[^()\\])*)\)\]TJ');
  for (final String streamText in extractInflatedPdfStreams(pdfBytes)) {
    for (final RegExpMatch m in tjPattern.allMatches(streamText)) {
      final String escaped = m.group(1)!;
      final String unescaped = escaped
          .replaceAll(r'\(', '(')
          .replaceAll(r'\)', ')')
          .replaceAll(r'\\', r'\');
      tokens.add(unescaped);
    }
  }
  return tokens.join(' ');
}

/// Extracts all `Td` horizontal text-positioning X coordinates from a PDF
/// content stream (both raw operand X and accumulated X within each `BT..ET`
/// text object).
List<double> extractPdfStreamTdXCoordinates(String streamText) {
  final List<double> xs = <double>[];
  final RegExp btEtPattern = RegExp(r'\bBT\b(.*?)\bET\b', dotAll: true);
  final RegExp tdPattern = RegExp(r'(-?\d+(?:\.\d+)?)\s+(-?\d+(?:\.\d+)?)\s+Td\b');
  for (final RegExpMatch block in btEtPattern.allMatches(streamText)) {
    double curX = 0.0;
    for (final RegExpMatch td in tdPattern.allMatches(block.group(1)!)) {
      final double dx = double.parse(td.group(1)!);
      curX += dx;
      xs.add(dx);
      xs.add(curX);
    }
  }
  return xs;
}

/// Independent RFC 4180 CSV parser (does NOT invoke `package:csv`) used as a
/// non-tautological test oracle.
List<List<String>> parseRfc4180CsvIndependent(String raw) {
  final String content = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;
  final List<List<String>> rows = <List<String>>[];
  List<String> currentRow = <String>[];
  final StringBuffer field = StringBuffer();
  bool inQuotes = false;
  int i = 0;

  while (i < content.length) {
    final String ch = content[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < content.length && content[i + 1] == '"') {
          field.write('"');
          i += 2;
        } else {
          inQuotes = false;
          i++;
        }
      } else {
        field.write(ch);
        i++;
      }
    } else {
      if (ch == '"' && field.isEmpty) {
        inQuotes = true;
        i++;
      } else if (ch == ',') {
        currentRow.add(field.toString());
        field.clear();
        i++;
      } else if (ch == '\r' && i + 1 < content.length && content[i + 1] == '\n') {
        currentRow.add(field.toString());
        field.clear();
        rows.add(currentRow);
        currentRow = <String>[];
        i += 2;
      } else {
        field.write(ch);
        i++;
      }
    }
  }
  if (field.isNotEmpty || currentRow.isNotEmpty) {
    currentRow.add(field.toString());
    rows.add(currentRow);
  }
  return rows;
}

/// Independent RFC 5545 verifier checking CRLF-only endings, strict UTF-8
/// validity, `<= 75` UTF-8 octets per physical line, and lossless unfolding.
void assertValidRfc5545Ics(String ics) {
  expect(ics.endsWith('\r\n'), isTrue);
  // Zero bare \r or bare \n
  final String withoutCrlf = ics.replaceAll('\r\n', '');
  expect(withoutCrlf.contains('\r'), isFalse);
  expect(withoutCrlf.contains('\n'), isFalse);

  final List<String> physicalLines = ics.split('\r\n');
  expect(physicalLines.last, isEmpty);
  for (int idx = 0; idx < physicalLines.length - 1; idx++) {
    final String line = physicalLines[idx];
    final List<int> bytes = utf8.encode(line);
    expect(
      bytes.length,
      lessThanOrEqualTo(75),
      reason: 'Line $idx exceeds 75 UTF-8 octets (${bytes.length} bytes): "$line"',
    );
    expect(utf8.decode(bytes, allowMalformed: false), equals(line));
  }
}

void main() {
  const ExportService service = ExportService();
  final DateTime fixedNow = DateTime.utc(2026, 5, 30, 14, 0);

  GarageSnapshot makeSeed({String plate = ''}) {
    final GarageSnapshot seed = KiaRio2012GlpTemplate.createPreviewSeed(
      now: fixedNow,
    );
    return seed.copyWith(vehicle: seed.vehicle!.copyWith(plate: plate));
  }

  group('A. RFC 5545 .ics & Google Calendar Web URL', () {
    test('single legal event contains VTIMEZONE America/Lima, deterministic UID, and 3 VALARMs', () {
      final GarageSnapshot seed = makeSeed(plate: 'TST-007');
      final Vehicle vehicle = seed.vehicle!;
      final MaintenancePlanItem soat = seed.planItems.firstWhere(
        (e) => e.id == 'soat',
      );
      final EvaluatedPlanItem eval = evaluatePlanItem(
        soat,
        currentOdometerKm: vehicle.currentOdometerKm,
        now: fixedNow,
        avgKmPerDay: vehicle.avgKmPerDay,
      );

      final String ics = service.generateSingleEventIcs(
        vehicle: vehicle,
        evaluatedItem: eval,
        now: fixedNow,
      );

      assertValidRfc5545Ics(ics);
      final String unfolded = ics.replaceAll('\r\n ', '');
      expect(unfolded, contains('BEGIN:VTIMEZONE'));
      expect(unfolded, contains('TZID:America/Lima'));
      expect(unfolded, contains('TZOFFSETFROM:-0500'));
      expect(unfolded, contains('TZOFFSETTO:-0500'));
      expect(unfolded, contains('TZNAME:PET'));
      expect(unfolded, contains('@garage.saavedracbr.com'));
      expect(unfolded, contains('UID:garage-primary-soat-'));
      expect(unfolded, contains('TRIGGER:-P30D'));
      expect(unfolded, contains('TRIGGER:-P7D'));
      expect(unfolded, contains('TRIGGER:-P1D'));
    });

    test('mechanical item has 2 VALARMs (-P7D, -P1D) and supports overrideDate & uninitialized fallback', () {
      final GarageSnapshot seed = makeSeed();
      final Vehicle vehicle = seed.vehicle!;
      final MaintenancePlanItem uninitItem = seed.planItems.firstWhere(
        (e) => e.id == 'valve_clearance',
      );
      final EvaluatedPlanItem eval = evaluatePlanItem(
        uninitItem,
        currentOdometerKm: vehicle.currentOdometerKm,
        now: fixedNow,
        avgKmPerDay: vehicle.avgKmPerDay,
      );
      expect(eval.effectiveDueDate, isNull);

      final String fallbackIcs = service.generateSingleEventIcs(
        vehicle: vehicle,
        evaluatedItem: eval,
        now: fixedNow,
      );
      assertValidRfc5545Ics(fallbackIcs);
      expect(fallbackIcs, contains('DTSTART;TZID=America/Lima:20260530T090000'));
      expect(fallbackIcs, isNot(contains('TRIGGER:-P30D')));
      expect(fallbackIcs, contains('TRIGGER:-P7D'));
      expect(fallbackIcs, contains('TRIGGER:-P1D'));

      final String overridden = service.generateSingleEventIcs(
        vehicle: vehicle,
        evaluatedItem: eval,
        now: fixedNow,
        overrideDate: DateTime.utc(2026, 8, 15),
      );
      assertValidRfc5545Ics(overridden);
      expect(overridden, contains('DTSTART;TZID=America/Lima:20260815T090000'));
      expect(overridden, contains('UID:garage-primary-valve_clearance-20260815@garage.saavedracbr.com'));
    });

    test('escapes special characters and folds multi-byte UTF-8 (accents & 4-byte emojis) safely at <= 75 octets', () {
      expect(
        ExportService.escapeIcsText('a\\b;c,d\ne\r\nf'),
        r'a\\b\;c\,d\ne\nf',
      );
      // RFC 5545 C0/DEL control chars stripped while HTAB (\t) is preserved
      expect(
        ExportService.escapeIcsText(
          'Aceite\x00\x01\x07\x08\x0B\x0C\x0E\x1F\x7F\tMotor',
        ),
        'Aceite\tMotor',
      );
      final GarageSnapshot ctrlSeed = makeSeed();
      final MaintenancePlanItem ctrlItem = ctrlSeed.planItems.first.copyWith(
        name: 'Aceite\x00\x07\x1F\x7FMotor',
        specNote: 'Nota\x00con\x0Bcontrol\x0Cchars\x7F',
      );
      final EvaluatedPlanItem ctrlEval = evaluatePlanItem(
        ctrlItem,
        currentOdometerKm: ctrlSeed.vehicle!.currentOdometerKm,
        now: fixedNow,
        avgKmPerDay: ctrlSeed.vehicle!.avgKmPerDay,
      );
      final String ctrlIcs = service.generateSingleEventIcs(
        vehicle: ctrlSeed.vehicle!,
        evaluatedItem: ctrlEval,
        now: fixedNow,
      );
      assertValidRfc5545Ics(ctrlIcs);
      expect(
        RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]').hasMatch(ctrlIcs),
        isFalse,
      );
      expect(ctrlIcs.replaceAll('\r\n ', ''), contains('SUMMARY:AceiteMotor'));

      // Construct strings placing 2-byte Spanish accents and 4-byte emojis across byte 72..75
      final List<String> stressLines = <String>[
        'DESCRIPTION:${'a' * 60}áéíóúñÁÉÍÓÚÑ revisión técnica vehículo GLP',
        'DESCRIPTION:${'x' * 61}🚗🔧✅🚗🔧✅🚗🔧✅🚗🔧✅ mantenimiento completo',
        'SUMMARY:${'ñ' * 45}🔧🚗',
      ];
      for (final String rawLine in stressLines) {
        final String folded = ExportService.foldIcsLine(rawLine);
        final List<String> chunks = folded.split('\r\n');
        for (final String chunk in chunks) {
          final List<int> bytes = utf8.encode(chunk);
          expect(bytes.length, lessThanOrEqualTo(75));
          expect(utf8.decode(bytes, allowMalformed: false), equals(chunk));
        }
        // Unfolding must be 100% lossless
        expect(folded.replaceAll('\r\n ', ''), equals(rawLine));
      }
    });

    test('generateScheduleIcs exports multiple events, respects includeOkItems, and handles empty list', () {
      final GarageSnapshot seed = makeSeed();
      final Vehicle vehicle = seed.vehicle!;
      final List<EvaluatedPlanItem> evals = evaluateAndSortPlan(
        seed.planItems,
        currentOdometerKm: vehicle.currentOdometerKm,
        now: fixedNow,
        avgKmPerDay: vehicle.avgKmPerDay,
      );

      final String allIcs = service.generateScheduleIcs(
        vehicle: vehicle,
        evaluatedItems: evals,
        now: fixedNow,
        includeOkItems: true,
      );
      assertValidRfc5545Ics(allIcs);
      expect('BEGIN:VEVENT'.allMatches(allIcs).length, 12); // 2 overdue + 3 dueSoon + 7 ok

      final String urgentOnly = service.generateScheduleIcs(
        vehicle: vehicle,
        evaluatedItems: evals,
        now: fixedNow,
        includeOkItems: false,
      );
      assertValidRfc5545Ics(urgentOnly);
      expect('BEGIN:VEVENT'.allMatches(urgentOnly).length, 5);

      final String emptyIcs = service.generateScheduleIcs(
        vehicle: vehicle,
        evaluatedItems: const <EvaluatedPlanItem>[],
        now: fixedNow,
      );
      assertValidRfc5545Ics(emptyIcs);
      expect(emptyIcs, contains('BEGIN:VCALENDAR'));
      expect(emptyIcs, contains('BEGIN:VTIMEZONE'));
      expect(emptyIcs, isNot(contains('BEGIN:VEVENT')));
    });

    test('generateGoogleCalendarWebUrl encodes query params and America/Lima ctz', () {
      final GarageSnapshot seed = makeSeed();
      final Vehicle vehicle = seed.vehicle!;
      final EvaluatedPlanItem oil = evaluatePlanItem(
        seed.planItems.first,
        currentOdometerKm: vehicle.currentOdometerKm,
        now: fixedNow,
        avgKmPerDay: vehicle.avgKmPerDay,
      );

      final String url = service.generateGoogleCalendarWebUrl(
        vehicle: vehicle,
        evaluatedItem: oil,
        now: fixedNow,
        overrideDate: DateTime.utc(2026, 6, 15),
      );
      final Uri uri = Uri.parse(url);
      expect(uri.host, 'calendar.google.com');
      expect(uri.path, '/calendar/render');
      expect(uri.queryParameters['action'], 'TEMPLATE');
      expect(uri.queryParameters['ctz'], 'America/Lima');
      expect(uri.queryParameters['dates'], '20260615T090000/20260615T100000');
      expect(uri.queryParameters['text'], contains('Aceite de motor'));
    });
  });

  group('B. RFC 4180 CSV Export (Verified by Independent Parser)', () {
    test('empty records outputs UTF-8 BOM + exact 12 headers only', () {
      final String csvText = service.generateCsv(
        records: const <MaintenanceRecord>[],
      );
      expect(csvText.startsWith('\uFEFF'), isTrue);
      final List<List<String>> parsed = parseRfc4180CsvIndependent(csvText);
      expect(parsed.length, 1);
      expect(parsed.first, <String>[
        'Fecha',
        'Odometro_km',
        'Tipo',
        'Categoria',
        'Titulo',
        'Taller',
        'Mano_de_Obra_PEN',
        'Repuestos_PEN',
        'Total_PEN',
        'Piezas_Detalle',
        'Items_Plan_Vinculados',
        'Notas',
      ]);
    });

    test('escapes commas, double quotes, multiline notes, and leading/trailing spaces per RFC 4180', () {
      final MaintenanceRecord tricky = MaintenanceRecord.create(
        id: 'rec_tricky',
        date: DateTime.utc(2026, 5, 25),
        odometerKm: 116000,
        type: MaintenanceRecordType.preventive,
        category: MaintenanceCategory.engine,
        title: 'Servicio "Mayor", revisión y calibración',
        workshop: ' Taller "El Maestro", Surquillo ',
        laborCost: 120.5,
        parts: <MaintenancePart>[
          MaintenancePart.create(
            name: 'Aceite 5W-30 "Sintético", API SP',
            brand: 'Liqui Moly',
            quantity: 3.6,
            unitCost: 45.0,
          ),
        ],
        linkedPlanItemIds: const <String>['engine_oil'],
        notes: 'Línea 1: ok, sin fugas\nLínea 2: próxima revisión a 123,000 km',
        createdAt: fixedNow,
      );

      final String csvText = service.generateCsv(
        records: <MaintenanceRecord>[tricky],
        planItems: KiaRio2012GlpTemplate.defaultPlanItems(now: fixedNow),
      );
      expect(csvText.startsWith('\uFEFF'), isTrue);
      expect(csvText.contains('\r\n'), isTrue);

      final List<List<String>> parsed = parseRfc4180CsvIndependent(csvText);
      expect(parsed.length, 2);
      final List<String> row = parsed[1];
      expect(row.length, 12);
      expect(row[0], '25/05/2026');
      expect(row[1], '116000');
      expect(row[2], 'Preventivo');
      expect(row[3], 'Motor');
      expect(row[4], 'Servicio "Mayor", revisión y calibración');
      expect(row[5], ' Taller "El Maestro", Surquillo ');
      expect(row[6], '120.50');
      expect(row[7], '162.00');
      expect(row[8], '282.50');
      expect(row[9], contains('x3.6 = S/ 162.00'));
      expect(row[10], 'Aceite de motor y filtro');
      expect(
        row[11],
        'Línea 1: ok, sin fugas\nLínea 2: próxima revisión a 123,000 km',
      );
    });
  });

  group('C. Versioned JSON Backup & Strict Validated Restore', () {
    BackupBundle makeValidBundle() {
      final GarageSnapshot seed = makeSeed(plate: 'ABC-120');
      return BackupBundle.create(
        exportedAt: fixedNow,
        preferences: seed.preferences,
        vehicle: seed.vehicle!,
        maintenancePlan: seed.planItems,
        maintenanceRecords: seed.records,
        odometerLogs: seed.odometerLogs,
      );
    }

    test('full round-trip preserves all entities, schemaVersion 2, and app identifier', () {
      final BackupBundle original = makeValidBundle();
      final String raw = service.generateBackupJson(bundle: original);
      final BackupParseResult result = service.parseAndValidateBackupJson(raw);

      expect(result.isValid, isTrue, reason: '${result.errors}');
      expect(result.hasErrors, isFalse);
      expect(result.bundle, equals(original));
      expect(result.bundle!.schemaVersion, 2);
      expect(result.bundle!.app, 'garage-saavedracbr');
    });

    test('rejects malformed syntax, empty string, non-object root, bad envelope, and unknown keys without throwing', () {
      final List<String> invalidInputs = <String>[
        '',
        '   ',
        '{invalid json',
        '[]',
        '"just a string"',
        'null',
        '123',
      ];
      for (final String input in invalidInputs) {
        final BackupParseResult res = service.parseAndValidateBackupJson(input);
        expect(res.isValid, isFalse);
        expect(res.bundle, isNull);
        expect(res.errors, isNotEmpty);
      }

      // Wrong schemaVersion: 0, 3, '1', 1.5
      for (final Object badVersion in <Object>[0, 3, '1', 1.5]) {
        final Map<String, dynamic> map = makeValidBundle().toJson();
        map['schemaVersion'] = badVersion;
        final BackupParseResult res = service.parseAndValidateBackupJson(
          jsonEncode(map),
        );
        expect(res.isValid, isFalse);
      }

      // Wrong app
      final Map<String, dynamic> wrongApp = makeValidBundle().toJson();
      wrongApp['app'] = 'otro-app';
      expect(
        service.parseAndValidateBackupJson(jsonEncode(wrongApp)).isValid,
        isFalse,
      );

      // Missing section
      final Map<String, dynamic> missingVehicle = makeValidBundle().toJson()
        ..remove('vehicle');
      expect(
        service.parseAndValidateBackupJson(jsonEncode(missingVehicle)).isValid,
        isFalse,
      );

      // Unknown extra key in envelope
      final Map<String, dynamic> extraKey = makeValidBundle().toJson();
      extraKey['injected'] = true;
      expect(
        service.parseAndValidateBackupJson(jsonEncode(extraKey)).isValid,
        isFalse,
      );
    });

    test('rejects invalid enums, float for int, out-of-range, duplicate IDs, caps, null intervals, and cost tampering', () {
      // Invalid enum
      final Map<String, dynamic> badEnum = makeValidBundle().toJson();
      (badEnum['preferences'] as Map<String, dynamic>)['themeMode'] = 'neon';
      expect(
        service.parseAndValidateBackupJson(jsonEncode(badEnum)).isValid,
        isFalse,
      );

      // Float for int field
      final Map<String, dynamic> floatInt = makeValidBundle().toJson();
      (floatInt['vehicle'] as Map<String, dynamic>)['currentOdometerKm'] =
          116000.5;
      expect(
        service.parseAndValidateBackupJson(jsonEncode(floatInt)).isValid,
        isFalse,
      );

      // Out-of-range numeric bound
      final Map<String, dynamic> badRange = makeValidBundle().toJson();
      (badRange['preferences'] as Map<String, dynamic>)['kmThreshold'] = 50;
      expect(
        service.parseAndValidateBackupJson(jsonEncode(badRange)).isValid,
        isFalse,
      );

      // Duplicate plan ID
      final Map<String, dynamic> dupPlan = makeValidBundle().toJson();
      final List<dynamic> planList = dupPlan['maintenancePlan'] as List<dynamic>;
      planList.add(Map<String, dynamic>.from(planList.first as Map<String, dynamic>));
      expect(
        service.parseAndValidateBackupJson(jsonEncode(dupPlan)).isValid,
        isFalse,
      );

      // Plan item with both intervalKm and intervalMonths null
      final Map<String, dynamic> nullIntervals = makeValidBundle().toJson();
      final Map<String, dynamic> firstPlan =
          (nullIntervals['maintenancePlan'] as List<dynamic>).first
              as Map<String, dynamic>;
      firstPlan['intervalKm'] = null;
      firstPlan['intervalMonths'] = null;
      expect(
        service.parseAndValidateBackupJson(jsonEncode(nullIntervals)).isValid,
        isFalse,
      );

      // Oversized plan (> 200)
      final Map<String, dynamic> tooManyPlans = makeValidBundle().toJson();
      final Map<String, dynamic> samplePlan = Map<String, dynamic>.from(
        (tooManyPlans['maintenancePlan'] as List<dynamic>).first
            as Map<String, dynamic>,
      );
      tooManyPlans['maintenancePlan'] = List<Map<String, dynamic>>.generate(
        DomainValidators.maxBackupPlanItems + 1,
        (int i) => <String, dynamic>{...samplePlan, 'id': 'plan_$i'},
      );
      expect(
        service.parseAndValidateBackupJson(jsonEncode(tooManyPlans)).isValid,
        isFalse,
      );

      // > 50 parts in a record
      final Map<String, dynamic> tooManyParts = makeValidBundle().toJson();
      final Map<String, dynamic> rec0 =
          (tooManyParts['maintenanceRecords'] as List<dynamic>).first
              as Map<String, dynamic>;
      rec0['parts'] = List<Map<String, dynamic>>.generate(
        51,
        (int i) => <String, dynamic>{
          'name': 'P$i',
          'brand': '',
          'partNumber': '',
          'quantity': 1.0,
          'unitCost': 1.0,
          'subtotal': 1.0,
        },
      );
      expect(
        service.parseAndValidateBackupJson(jsonEncode(tooManyParts)).isValid,
        isFalse,
      );

      // > 30 linkedPlanItemIds & duplicate linkedPlanItemIds
      final Map<String, dynamic> dupLinked = makeValidBundle().toJson();
      ((dupLinked['maintenanceRecords'] as List<dynamic>).first
              as Map<String, dynamic>)['linkedPlanItemIds'] =
          <String>['engine_oil', 'engine_oil'];
      expect(
        service.parseAndValidateBackupJson(jsonEncode(dupLinked)).isValid,
        isFalse,
      );

      // Tampered totalCost
      final Map<String, dynamic> tamperedCost = makeValidBundle().toJson();
      ((tamperedCost['maintenanceRecords'] as List<dynamic>).first
              as Map<String, dynamic>)['totalCost'] =
          99999.0;
      final BackupParseResult tamperedRes = service.parseAndValidateBackupJson(
        jsonEncode(tamperedCost),
      );
      expect(tamperedRes.isValid, isFalse);
      expect(
        tamperedRes.errors.any((e) => e.code == 'cost_mismatch'),
        isTrue,
      );

      // Strict ISO-8601 date attack vectors (all 7+ Challenger vectors)
      const List<String> invalidDateVectors = <String>[
        '12345678',
        '00000000',
        '-271821-04-20T00:00:00.000Z',
        '+275760-09-13T00:00:00.000Z',
        '99999-01-01T00:00:00Z',
        '2026-02-31T00:00:00Z',
        '2026-99-99T00:00:00Z',
        '2026-13-45T99:99:99Z',
        '2026-02-29T00:00:00Z',
        '0001-01-01T00:00:00+05:00',
        '9999-12-31T23:00:00-05:00',
        '2026-05-30T00:00:00Z\n',
        ' 2026-05-30T00:00:00Z ',
        '\t2026-05-30\r\n',
        '\uFEFF2026-05-30\u00A0',
      ];
      for (final String badDate in invalidDateVectors) {
        final Map<String, dynamic> badExported = makeValidBundle().toJson()
          ..['exportedAt'] = badDate;
        expect(
          service.parseAndValidateBackupJson(jsonEncode(badExported)).isValid,
          isFalse,
          reason: 'exportedAt="$badDate" must be rejected',
        );

        final Map<String, dynamic> badRecordDate = makeValidBundle().toJson();
        ((badRecordDate['maintenanceRecords'] as List<dynamic>).first
                as Map<String, dynamic>)['date'] =
            badDate;
        expect(
          service.parseAndValidateBackupJson(jsonEncode(badRecordDate)).isValid,
          isFalse,
          reason: 'maintenanceRecords[0].date="$badDate" must be rejected',
        );

        final Map<String, dynamic> badPlanDate = makeValidBundle().toJson();
        ((badPlanDate['maintenancePlan'] as List<dynamic>).first
                as Map<String, dynamic>)['lastDoneDate'] =
            badDate;
        expect(
          service.parseAndValidateBackupJson(jsonEncode(badPlanDate)).isValid,
          isFalse,
          reason: 'maintenancePlan[0].lastDoneDate="$badDate" must be rejected',
        );

        final Map<String, dynamic> badOdoDate = makeValidBundle().toJson();
        ((badOdoDate['odometerLogs'] as List<dynamic>).first
                as Map<String, dynamic>)['date'] =
            badDate;
        expect(
          service.parseAndValidateBackupJson(jsonEncode(badOdoDate)).isValid,
          isFalse,
          reason: 'odometerLogs[0].date="$badDate" must be rejected',
        );
      }

      // Reserved Firestore document IDs (__name__, __reserved__, ____, __) rejected across all entities
      for (final String reservedId in const <String>[
        '__name__',
        '__reserved__',
        '____',
        '__',
      ]) {
        final Map<String, dynamic> badVehicleId = makeValidBundle().toJson();
        (badVehicleId['vehicle'] as Map<String, dynamic>)['id'] = reservedId;
        expect(
          service.parseAndValidateBackupJson(jsonEncode(badVehicleId)).isValid,
          isFalse,
          reason: 'vehicle.id="$reservedId" must be rejected',
        );

        final Map<String, dynamic> badPlanId = makeValidBundle().toJson();
        ((badPlanId['maintenancePlan'] as List<dynamic>).first
                as Map<String, dynamic>)['id'] =
            reservedId;
        expect(
          service.parseAndValidateBackupJson(jsonEncode(badPlanId)).isValid,
          isFalse,
          reason: 'maintenancePlan[0].id="$reservedId" must be rejected',
        );

        final Map<String, dynamic> badRecordId = makeValidBundle().toJson();
        ((badRecordId['maintenanceRecords'] as List<dynamic>).first
                as Map<String, dynamic>)['id'] =
            reservedId;
        expect(
          service.parseAndValidateBackupJson(jsonEncode(badRecordId)).isValid,
          isFalse,
          reason: 'maintenanceRecords[0].id="$reservedId" must be rejected',
        );

        final Map<String, dynamic> badLogId = makeValidBundle().toJson();
        ((badLogId['odometerLogs'] as List<dynamic>).first
                as Map<String, dynamic>)['id'] =
            reservedId;
        expect(
          service.parseAndValidateBackupJson(jsonEncode(badLogId)).isValid,
          isFalse,
          reason: 'odometerLogs[0].id="$reservedId" must be rejected',
        );
      }
    });
  });

  group('D. Offline Latin-1-Safe PDF Lifecycle Report', () {
    test('sanitizePdfText normalizes non-Latin-1 glyphs and strips emojis/controls safely', () {
      const String dirty =
          'Mi Garage — Kia Rio 2012 – ~3.5–4.0 L • “óptimo” ‘GLP’… → 100€ ≤ ≥\u0085\u009F🚗🔧✅ áéíóúñÁÉÍÓÚÑüÜ¿¡°';
      final String clean = ExportService.sanitizePdfText(dirty);
      expect(clean, contains('Mi Garage - Kia Rio 2012 - ~3.5-4.0 L -'));
      expect(clean, contains('"óptimo"'));
      expect(clean, contains("'GLP'... -> 100EUR <= >="));
      expect(clean, contains('áéíóúñÁÉÍÓÚÑüÜ¿¡°'));
      expect(clean, isNot(contains('🚗')));
      // Must encode cleanly as Latin-1 without throwing
      expect(() => latin1.encode(clean), returnsNormally);
    });

    test('generates valid PDF for full 18-item template, emojis, empty PII, empty workspace, and 60-record history', () async {
      final GarageSnapshot seed = makeSeed(); // empty plate/vin/engineSerial
      final Vehicle vehicle = seed.vehicle!;
      final List<EvaluatedPlanItem> evals = evaluateAndSortPlan(
        seed.planItems,
        currentOdometerKm: vehicle.currentOdometerKm,
        now: fixedNow,
        avgKmPerDay: vehicle.avgKmPerDay,
      );
      final MilestoneRadar radar = evaluateMilestoneRadar(
        currentOdometerKm: vehicle.currentOdometerKm,
        now: fixedNow,
        avgKmPerDay: vehicle.avgKmPerDay,
        evaluatedItems: evals,
      );

      // 1. Full 18-item seed + emoji/en-dash notes + empty plate/vin/engineSerial
      final List<MaintenanceRecord> emojiRecords = <MaintenanceRecord>[
        ...seed.records,
        MaintenanceRecord.create(
          id: 'rec_emoji',
          date: DateTime.utc(2026, 5, 28),
          odometerKm: 116000,
          title: 'Revisión completa — 116k km 🚗🔧✅',
          workshop: 'Taller “Lima” – Surquillo',
          laborCost: 80.0,
          notes: 'Voltaje alternador 13.8–14.4 V • Nivel óptimo → OK…',
          createdAt: fixedNow,
        ),
      ];
      final CostAnalyticsSummary analytics = computeCostAnalytics(
        records: emojiRecords,
        odometerLogs: seed.odometerLogs,
      );
      final Uint8List pdfBytes = await service.generatePdfReport(
        vehicle: vehicle,
        preferences: seed.preferences,
        evaluatedPlan: evals,
        records: emojiRecords,
        analytics: analytics,
        now: fixedNow,
        citvSchedule: citvScheduleForPlate('TST-007', fixedNow),
        milestoneRadar: radar,
      );
      final RegExp pdfPagePattern = RegExp(r'/Type\s*/Page(?![a-zA-Z])');
      expect(pdfBytes, isNotEmpty);
      final String pdfLatin1 = latin1.decode(pdfBytes);
      expect(pdfLatin1.startsWith('%PDF-'), isTrue);
      expect(pdfLatin1.trimRight().endsWith('%%EOF'), isTrue);
      expect(pdfPagePattern.allMatches(pdfLatin1).length, greaterThanOrEqualTo(1));

      // 2. Empty plan & empty records
      final Uint8List emptyPdf = await service.generatePdfReport(
        vehicle: vehicle,
        preferences: seed.preferences,
        evaluatedPlan: const <EvaluatedPlanItem>[],
        records: const <MaintenanceRecord>[],
        analytics: computeCostAnalytics(
          records: const <MaintenanceRecord>[],
          odometerLogs: const <OdometerLog>[],
        ),
        now: fixedNow,
      );
      expect(emptyPdf, isNotEmpty);
      final String emptyLatin1 = latin1.decode(emptyPdf);
      expect(emptyLatin1.startsWith('%PDF-'), isTrue);
      expect(emptyLatin1.trimRight().endsWith('%%EOF'), isTrue);
      expect(pdfPagePattern.allMatches(emptyLatin1).length, 1);

      // 3. 60-record history paginates cleanly without TooManyPagesException
      final List<MaintenanceRecord> sixtyRecords =
          List<MaintenanceRecord>.generate(
            60,
            (int i) => MaintenanceRecord.create(
              id: 'hist_$i',
              date: addCalendarDays(DateTime.utc(2024, 1, 1), i * 14),
              odometerKm: 90000 + i * 500,
              title: 'Mantenimiento periódico #$i — revisión GLP y frenos',
              workshop: 'Taller Demo #$i',
              laborCost: 50.0,
              parts: <MaintenancePart>[
                MaintenancePart.create(
                  name: 'Repuesto estándar #$i',
                  brand: 'Kia Genuine',
                  quantity: 1.0,
                  unitCost: 45.0,
                ),
              ],
              notes: 'Inspección #$i completada sin observaciones – OK 🚗',
              createdAt: fixedNow,
            ),
          );
      final Uint8List multiPagePdf = await service.generatePdfReport(
        vehicle: vehicle,
        preferences: seed.preferences,
        evaluatedPlan: evals,
        records: sixtyRecords,
        analytics: computeCostAnalytics(
          records: sixtyRecords,
          odometerLogs: seed.odometerLogs,
        ),
        now: fixedNow,
      );
      expect(multiPagePdf, isNotEmpty);
      final String multiLatin1 = latin1.decode(multiPagePdf);
      expect(multiLatin1.startsWith('%PDF-'), isTrue);
      expect(multiLatin1.trimRight().endsWith('%%EOF'), isTrue);
      expect(
        pdfPagePattern.allMatches(multiLatin1).length,
        greaterThanOrEqualTo(2),
      );
    });

    test('spans 150-line (~1800 char) and 200-line multi-line record.notes + 50 parts across pages cleanly and collapses single-line newlines', () async {
      expect(
        ExportService.sanitizePdfSingleLine('Taller\nSurquillo\r\nLima\n\nOK🚗'),
        'Taller Surquillo Lima OK',
      );

      final GarageSnapshot seed = makeSeed();
      final Vehicle vehicleWithNewlines = seed.vehicle!.copyWith(
        color: 'Rojo\nSeñal',
        trim: '1.4 HB\nAT (UB)',
      );

      // Case 1: 150 lines (~1,800 chars <= 2000) + 50 parts in a single domain-valid record
      final String notes150 = List<String>.generate(
        150,
        (int i) => 'N${(i + 1).toString().padLeft(3, '0')}:ok-chk',
      ).join('\n');
      expect(notes150.length, lessThanOrEqualTo(2000));
      final List<MaintenancePart> fiftyParts = List<MaintenancePart>.generate(
        50,
        (int i) => MaintenancePart.create(
          name: 'Parte\n#$i',
          brand: 'Marca\nA',
          partNumber: 'PN\n$i',
          quantity: 1.0,
          unitCost: 10.0,
        ),
      );
      final MaintenanceRecord heavyRecord = MaintenanceRecord.create(
        id: 'rec_heavy',
        date: DateTime.utc(2026, 5, 29),
        odometerKm: 116000,
        title: 'Servicio\nMayor 120k',
        workshop: 'Taller\nSurquillo',
        laborCost: 120.0,
        parts: fiftyParts,
        notes: notes150,
        createdAt: fixedNow,
      );
      expect(
        DomainValidators.validateRecord(heavyRecord, now: fixedNow).isValid,
        isTrue,
      );

      // Case 2: 200 short lines (~1,391 chars <= 2000)
      final String notes200 = List<String>.generate(
        200,
        (int i) => 'L${i + 1}:ok',
      ).join('\n');
      expect(notes200.length, lessThanOrEqualTo(2000));
      final MaintenanceRecord notes200Record = MaintenanceRecord.create(
        id: 'rec_200_lines',
        date: DateTime.utc(2026, 5, 28),
        odometerKm: 115900,
        title: 'Notas 200 lineas',
        laborCost: 15.0,
        notes: notes200,
        createdAt: fixedNow,
      );
      expect(
        DomainValidators.validateRecord(notes200Record, now: fixedNow).isValid,
        isTrue,
      );

      final List<MaintenanceRecord> stressRecords = <MaintenanceRecord>[
        heavyRecord,
        notes200Record,
      ];
      final Uint8List stressPdf = await service.generatePdfReport(
        vehicle: vehicleWithNewlines,
        preferences: seed.preferences,
        evaluatedPlan: const <EvaluatedPlanItem>[],
        records: stressRecords,
        analytics: computeCostAnalytics(
          records: stressRecords,
          odometerLogs: seed.odometerLogs,
        ),
        now: fixedNow,
      );

      final RegExp pdfPagePattern = RegExp(r'/Type\s*/Page(?![a-zA-Z])');
      final String pdfLatin1 = latin1.decode(stressPdf);
      expect(pdfLatin1.startsWith('%PDF-'), isTrue);
      expect(pdfLatin1.trimRight().endsWith('%%EOF'), isTrue);
      expect(
        pdfPagePattern.allMatches(pdfLatin1).length,
        greaterThanOrEqualTo(4),
      );
      final String extracted = extractPdfRenderedText(stressPdf);
      expect(extracted, contains('N001:ok-chk'));
      expect(extracted, contains('N150:ok-chk'));
      expect(extracted, contains('L1:ok'));
      expect(extracted, contains('L200:ok'));
      expect(extracted, contains('Servicio Mayor 120k'));
    });

    test('PDF banner and footer both use America/Lima date on UTC-next-day evening and tie-break sortedRecords by id', () async {
      final GarageSnapshot seed = makeSeed();
      // 2026-05-30 02:15 UTC == 2026-05-29 21:15 America/Lima (UTC-5)
      final DateTime utcNextDayLimaEvening = DateTime.utc(2026, 5, 30, 2, 15);

      final MaintenanceRecord recB = MaintenanceRecord.create(
        id: 'rec_b',
        date: DateTime.utc(2026, 5, 25),
        odometerKm: 115500,
        title: 'TITULO_SEGUNDO_B',
        laborCost: 20.0,
        createdAt: utcNextDayLimaEvening,
      );
      final MaintenanceRecord recA = MaintenanceRecord.create(
        id: 'rec_a',
        date: DateTime.utc(2026, 5, 25),
        odometerKm: 115500,
        title: 'TITULO_PRIMERO_A',
        laborCost: 20.0,
        createdAt: utcNextDayLimaEvening,
      );

      final Uint8List pdfBytes = await service.generatePdfReport(
        vehicle: seed.vehicle!.copyWith(
          lastOdometerDate: DateTime.utc(2026, 5, 28),
        ),
        preferences: seed.preferences,
        evaluatedPlan: const <EvaluatedPlanItem>[],
        records: <MaintenanceRecord>[recB, recA],
        analytics: computeCostAnalytics(
          records: <MaintenanceRecord>[recB, recA],
          odometerLogs: const <OdometerLog>[],
        ),
        now: utcNextDayLimaEvening,
      );

      final String extracted = extractPdfRenderedText(pdfBytes);
      // Both banner date and footer timestamp must be 29/05/2026 (America/Lima), never 30/05/2026
      expect(extracted, contains('116,000 km | 29/05/2026'));
      expect(extracted, contains('Generado el 29/05/2026 21:15 (America/Lima)'));
      expect(extracted, isNot(contains('30/05/2026')));

      // Deterministic id tie-breaker: rec_a must appear before rec_b
      final int idxA = extracted.indexOf('TITULO_PRIMERO_A');
      final int idxB = extracted.indexOf('TITULO_SEGUNDO_B');
      expect(idxA, greaterThanOrEqualTo(0));
      expect(idxB, greaterThan(idxA));
    });

    test('PDF page-2+ header wraps realistic 97-char and max 229-char vehicle displayName within A4 printable width (<= 540.0 pt)', () async {
      final GarageSnapshot seed = makeSeed();
      final List<MaintenanceRecord> manyRecords = List<MaintenanceRecord>.generate(
        25,
        (int i) => MaintenanceRecord.create(
          id: 'hdr_rec_$i',
          date: addCalendarDays(DateTime.utc(2025, 1, 1), i * 10),
          odometerKm: 100000 + i * 500,
          title: 'Servicio periódico #$i',
          workshop: 'Taller Demo',
          laborCost: 60.0,
          createdAt: fixedNow,
        ),
      );
      final CostAnalyticsSummary analytics = computeCostAnalytics(
        records: manyRecords,
        odometerLogs: seed.odometerLogs,
      );

      final List<Vehicle> longNameVehicles = <Vehicle>[
        // Realistic 97-char Kia Rio profile
        seed.vehicle!.copyWith(
          make: 'Kia',
          model: 'Rio Hatchback EX',
          trim:
              '1.4 G4FA Automática 4AT Bi-combustible GLP 5ta Generación Full Equipo',
          currentOdometerKm: 116000,
        ),
        // Max domain-valid 229-char profile using widest Latin glyph ('W')
        seed.vehicle!.copyWith(
          make: 'W' * 60,
          model: 'W' * 80,
          trim: 'W' * 80,
          currentOdometerKm: 1999999,
        ),
      ];

      expect(longNameVehicles[0].displayName.length, 97);
      expect(longNameVehicles[1].displayName.length, 229);

      for (final Vehicle v in longNameVehicles) {
        expect(DomainValidators.validateVehicle(v).isValid, isTrue);
        final Uint8List pdfBytes = await service.generatePdfReport(
          vehicle: v,
          preferences: seed.preferences,
          evaluatedPlan: const <EvaluatedPlanItem>[],
          records: manyRecords,
          analytics: analytics,
          now: fixedNow,
        );

        final List<String> pageStreams = extractInflatedPdfStreams(pdfBytes)
            .where((String s) => s.contains('BT') && s.contains('TJ'))
            .toList();
        expect(pageStreams.length, greaterThanOrEqualTo(2));

        // Inspect page 2+ streams: verify header is rendered and ZERO Td X exceeds 540.0 pt
        for (int pageIdx = 1; pageIdx < pageStreams.length; pageIdx++) {
          final String stream = pageStreams[pageIdx];
          expect(stream, contains('Od'));
          final List<double> tdXs = extractPdfStreamTdXCoordinates(stream);
          expect(tdXs, isNotEmpty);
          for (final double x in tdXs) {
            expect(
              x,
              lessThanOrEqualTo(540.0),
              reason:
                  'Page ${pageIdx + 1} for ${v.displayName.length}-char displayName had Td X=$x > 540.0 pt',
            );
          }
        }
      }
    });
  });
}
