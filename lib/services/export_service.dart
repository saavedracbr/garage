import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:garage/config/app_constants.dart';
import 'package:garage/domain/domain.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Pure-Dart export and backup validation service generating:
/// - RFC 5545 `.ics` calendar files (`America/Lima` `VTIMEZONE`, `VALARM`, 75-octet UTF-8 folding)
/// - Google Calendar Web template URLs
/// - RFC 4180 CSV with UTF-8 BOM and `S/` costs (`csv: ^8.1.0`)
/// - Versioned JSON backup (`schemaVersion: 1`) and crash-proof validated restore
/// - Offline Latin-1-safe PDF lifecycle reports (`pdf: ^3.14.0`)
///
/// Strictly free of Flutter, Firebase, `package:intl`, `dart:io`, `dart:html`,
/// and `package:web` dependencies.
class ExportService {
  static const CsvEncoder _rfc4180Encoder = CsvEncoder(
    fieldDelimiter: ',',
    lineDelimiter: '\r\n',
    quoteCharacter: '"',
    quoteMode: QuoteMode.necessary,
    addBom: true,
  );

  static const int _maxCollectedErrors = 50;

  static const List<String> _csvHeaders = <String>[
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
  ];

  static final Set<String> _vehicleAllowedKeys = <String>{
    'id',
    ...Vehicle.firestoreFields,
  };

  static const Set<String> _vehicleRequiredKeys = <String>{
    'id',
    'make',
    'model',
    'yearFabrication',
    'yearModel',
    'fuelType',
    'currentOdometerKm',
    'lastOdometerDate',
    'avgKmPerDay',
    'baselineCompleted',
    'createdAt',
    'updatedAt',
  };

  static final Set<String> _planAllowedKeys = <String>{
    'id',
    ...MaintenancePlanItem.firestoreFields,
  };

  static const Set<String> _planRequiredKeys = <String>{
    'id',
    'name',
    'category',
    'actionType',
    'criticality',
    'active',
    'sortOrder',
    'createdAt',
    'updatedAt',
  };

  static final Set<String> _recordAllowedKeys = <String>{
    'id',
    ...MaintenanceRecord.firestoreFields,
  };

  static const Set<String> _recordRequiredKeys = <String>{
    'id',
    'date',
    'odometerKm',
    'type',
    'category',
    'title',
    'laborCost',
    'partsCost',
    'totalCost',
    'parts',
    'linkedPlanItemIds',
    'createdAt',
    'updatedAt',
  };

  static const Set<String> _partRequiredKeys = <String>{
    'name',
    'quantity',
    'unitCost',
    'subtotal',
  };

  static final Set<String> _odometerLogKeys = <String>{
    'id',
    ...OdometerLog.firestoreFields,
  };

  /// Creates an [ExportService].
  const ExportService();

  // ---------------------------------------------------------------------------
  // 1. RFC 5545 `.ics` Calendar Export & Google Calendar Web URL
  // ---------------------------------------------------------------------------

  /// Generates an RFC 5545 `.ics` file for a single evaluated plan item.
  String generateSingleEventIcs({
    required Vehicle vehicle,
    required EvaluatedPlanItem evaluatedItem,
    required DateTime now,
    DateTime? overrideDate,
  }) {
    final DateTime eventDate = normalizeCalendarDate(
      overrideDate ?? evaluatedItem.effectiveDueDate ?? now,
    );
    final List<String> lines = <String>[
      ..._buildIcsHeaderLines(),
      ..._buildVEventLines(
        vehicle: vehicle,
        evaluatedItem: evaluatedItem,
        eventDate: eventDate,
        now: now,
      ),
      'END:VCALENDAR',
    ];
    return _serializeIcsLines(lines);
  }

  /// Generates an RFC 5545 `.ics` calendar containing multiple scheduled items.
  ///
  /// Excludes `inactive` items and items without an [EvaluatedPlanItem.effectiveDueDate]
  /// (and `ok` items when [includeOkItems] is `false`). Emits a valid empty
  /// `VCALENDAR` with `VTIMEZONE` when no events qualify.
  String generateScheduleIcs({
    required Vehicle vehicle,
    required List<EvaluatedPlanItem> evaluatedItems,
    required DateTime now,
    bool includeOkItems = true,
  }) {
    final List<EvaluatedPlanItem> eligible = sortEvaluations(
      evaluatedItems.where((EvaluatedPlanItem e) {
        if (!e.item.active || e.status == MaintenanceStatus.inactive) {
          return false;
        }
        if (e.effectiveDueDate == null) return false;
        if (!includeOkItems && e.status == MaintenanceStatus.ok) return false;
        return true;
      }).toList(),
    );

    final List<String> lines = <String>[..._buildIcsHeaderLines()];
    for (final EvaluatedPlanItem evaluated in eligible) {
      lines.addAll(
        _buildVEventLines(
          vehicle: vehicle,
          evaluatedItem: evaluated,
          eventDate: normalizeCalendarDate(evaluated.effectiveDueDate!),
          now: now,
        ),
      );
    }
    lines.add('END:VCALENDAR');
    return _serializeIcsLines(lines);
  }

  /// Generates a 1-tap Google Calendar Web creation URL (`America/Lima`).
  String generateGoogleCalendarWebUrl({
    required Vehicle vehicle,
    required EvaluatedPlanItem evaluatedItem,
    required DateTime now,
    DateTime? overrideDate,
  }) {
    final DateTime eventDate = normalizeCalendarDate(
      overrideDate ?? evaluatedItem.effectiveDueDate ?? now,
    );
    final String ymd = _formatIcsDate(eventDate);
    final String summary = _buildEventSummary(vehicle, evaluatedItem.item);
    final String description = _buildEventDescription(vehicle, evaluatedItem);

    final Uri uri = Uri.https('calendar.google.com', '/calendar/render', <
      String,
      String
    >{
      'action': 'TEMPLATE',
      'text': summary,
      'dates': '${ymd}T090000/${ymd}T100000',
      'ctz': AppConstants.timezoneId,
      'details': description,
    });
    return uri.toString();
  }

  List<String> _buildIcsHeaderLines() {
    return const <String>[
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//Garage//Kia Rio 2012 Lifecycle//ES',
      'CALSCALE:GREGORIAN',
      'METHOD:PUBLISH',
      'X-WR-CALNAME:Mi Garage - Mantenimientos',
      'X-WR-TIMEZONE:America/Lima',
      'BEGIN:VTIMEZONE',
      'TZID:America/Lima',
      'X-LIC-LOCATION:America/Lima',
      'BEGIN:STANDARD',
      'TZOFFSETFROM:-0500',
      'TZOFFSETTO:-0500',
      'TZNAME:PET',
      'DTSTART:19700101T000000',
      'END:STANDARD',
      'END:VTIMEZONE',
    ];
  }

  List<String> _buildVEventLines({
    required Vehicle vehicle,
    required EvaluatedPlanItem evaluatedItem,
    required DateTime eventDate,
    required DateTime now,
  }) {
    final MaintenancePlanItem item = evaluatedItem.item;
    final String ymd = _formatIcsDate(eventDate);
    final String safeVehicleId = _sanitizeUidSegment(vehicle.id);
    final String safeItemId = _sanitizeUidSegment(item.id);
    final String uid =
        'garage-$safeVehicleId-$safeItemId-$ymd@${AppConstants.calendarUidDomain}';

    final String summary = _buildEventSummary(vehicle, item);
    final String description = _buildEventDescription(vehicle, evaluatedItem);
    final List<String> alarmTriggers = item.isLegal
        ? const <String>['-P30D', '-P7D', '-P1D']
        : const <String>['-P7D', '-P1D'];

    final List<String> lines = <String>[
      'BEGIN:VEVENT',
      'UID:$uid',
      'DTSTAMP:${_formatIcsUtcTimestamp(now)}',
      'DTSTART;TZID=${AppConstants.timezoneId}:${ymd}T090000',
      'DTEND;TZID=${AppConstants.timezoneId}:${ymd}T100000',
      'SUMMARY:${escapeIcsText(summary)}',
      'DESCRIPTION:${escapeIcsText(description)}',
      'CATEGORIES:${escapeIcsText(item.category.labelEs)}',
      'STATUS:CONFIRMED',
    ];

    for (final String trigger in alarmTriggers) {
      lines.addAll(<String>[
        'BEGIN:VALARM',
        'ACTION:DISPLAY',
        'TRIGGER:$trigger',
        'DESCRIPTION:${escapeIcsText('Recordatorio: $summary')}',
        'END:VALARM',
      ]);
    }

    lines.add('END:VEVENT');
    return lines;
  }

  String _buildEventSummary(Vehicle vehicle, MaintenancePlanItem item) {
    return '${item.name} - ${vehicle.displayName}';
  }

  String _buildEventDescription(
    Vehicle vehicle,
    EvaluatedPlanItem evaluatedItem,
  ) {
    final MaintenancePlanItem item = evaluatedItem.item;
    final List<String> parts = <String>[
      'Vehículo: ${vehicle.displayName}',
      if (vehicle.hasPlate) 'Placa: ${vehicle.plate.trim()}',
      'Odómetro actual: ${formatKm(vehicle.currentOdometerKm)}',
      'Categoría: ${item.category.labelEs} (${item.actionType.labelEs})',
      'Estado: ${evaluatedItem.status.labelEs}',
      if (evaluatedItem.nextDueKm != null)
        'Próximo por km: ${formatKm(evaluatedItem.nextDueKm!)}',
      if (evaluatedItem.nextDueDateByTime != null)
        'Próximo por fecha: ${formatDatePe(evaluatedItem.nextDueDateByTime!)}',
      if (item.specNote.trim().isNotEmpty)
        'Nota técnica: ${item.specNote.trim()}',
    ];
    return parts.join('\n');
  }

  String _serializeIcsLines(List<String> unfoldedLines) {
    final StringBuffer buffer = StringBuffer();
    for (final String line in unfoldedLines) {
      buffer.write(foldIcsLine(line));
      buffer.write('\r\n');
    }
    return buffer.toString();
  }

  // ---------------------------------------------------------------------------
  // 2. RFC 4180 CSV Export (UTF-8 BOM, CRLF, 12 Columns)
  // ---------------------------------------------------------------------------

  /// Generates an RFC 4180 CSV with UTF-8 BOM (`\uFEFF`), CRLF line endings,
  /// and exact 12 Spanish columns with `PEN` (`S/`) costs.
  String generateCsv({
    required List<MaintenanceRecord> records,
    List<MaintenancePlanItem> planItems = const <MaintenancePlanItem>[],
  }) {
    final Map<String, String> planNameById = <String, String>{
      for (final MaintenancePlanItem item in planItems) item.id: item.name,
    };

    final List<MaintenanceRecord> sorted = List<MaintenanceRecord>.of(records)
      ..sort((MaintenanceRecord a, MaintenanceRecord b) {
        final int dateCmp = compareCalendarDates(b.date, a.date);
        if (dateCmp != 0) return dateCmp;
        final int kmCmp = b.odometerKm.compareTo(a.odometerKm);
        if (kmCmp != 0) return kmCmp;
        return a.id.compareTo(b.id);
      });

    final List<List<dynamic>> rows = <List<dynamic>>[_csvHeaders];
    for (final MaintenanceRecord record in sorted) {
      final String partsDetail = record.parts
          .map((MaintenancePart part) {
            final String brandSuffix = part.brand.trim().isEmpty
                ? ''
                : ' (${part.brand.trim()})';
            return '${part.name}$brandSuffix x${formatQuantity(part.quantity)} = ${formatPen(part.subtotal)}';
          })
          .join(' | ');

      final String linkedNames = record.linkedPlanItemIds
          .map((String id) => planNameById[id] ?? id)
          .join('; ');

      rows.add(<dynamic>[
        formatDatePe(record.date),
        record.odometerKm.toString(),
        record.type.labelEs,
        record.category.labelEs,
        record.title,
        record.workshop,
        round2(record.laborCost).toStringAsFixed(2),
        round2(record.partsCost).toStringAsFixed(2),
        round2(record.totalCost).toStringAsFixed(2),
        partsDetail,
        linkedNames,
        record.notes,
      ]);
    }

    return _rfc4180Encoder.convert(rows);
  }

  /// Generates an RFC 4180 UTF-8 BOM CSV export of GLP & Gasoline fill-ups.
  String generateFuelCsv({required List<FuelLog> fuelLogs}) {
    final List<FuelLog> sorted = List<FuelLog>.of(fuelLogs)
      ..sort((FuelLog a, FuelLog b) {
        final int dateCmp = compareCalendarDates(b.date, a.date);
        if (dateCmp != 0) return dateCmp;
        final int kmCmp = b.odometerKm.compareTo(a.odometerKm);
        if (kmCmp != 0) return kmCmp;
        return a.id.compareTo(b.id);
      });

    final List<List<dynamic>> rows = <List<dynamic>>[
      const <String>[
        'Fecha',
        'Odometro_km',
        'Combustible',
        'Octanaje',
        'Galones',
        'Litros',
        'Precio_Galon_PEN',
        'Total_PEN',
        'Tanque_Lleno',
        'Grifo',
        'Notas',
      ],
    ];
    for (final FuelLog log in sorted) {
      rows.add(<dynamic>[
        formatDatePe(log.date),
        log.odometerKm.toString(),
        log.fuelKind.labelEs,
        log.octane,
        log.volumeGallons.toStringAsFixed(3),
        log.volumeLiters.toStringAsFixed(2),
        round2(log.pricePerGallon).toStringAsFixed(2),
        round2(log.totalCost).toStringAsFixed(2),
        log.fullTank ? 'Sí' : 'No',
        log.station,
        log.notes,
      ]);
    }
    return _rfc4180Encoder.convert(rows);
  }

  // ---------------------------------------------------------------------------
  // 3. Versioned JSON Backup & Crash-Proof Validated Restore
  // ---------------------------------------------------------------------------

  /// Serializes [bundle] as versioned JSON (`schemaVersion: 1`).
  String generateBackupJson({required BackupBundle bundle, bool pretty = true}) {
    final Map<String, dynamic> map = bundle.toJson();
    if (pretty) {
      return const JsonEncoder.withIndent('  ').convert(map);
    }
    return jsonEncode(map);
  }

  /// Parses and strictly validates [raw] JSON backup content without ever
  /// throwing an uncaught exception.
  BackupParseResult parseAndValidateBackupJson(String raw) {
    if (raw.trim().isEmpty) {
      return BackupParseResult.failure(const <BackupValidationError>[
        BackupValidationError(
          field: '',
          message: 'El archivo de respaldo está vacío.',
          code: 'empty_input',
        ),
      ]);
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return BackupParseResult.failure(const <BackupValidationError>[
        BackupValidationError(
          field: '',
          message:
              'El archivo no contiene un JSON válido. Verifique el formato del respaldo.',
          code: 'invalid_json',
        ),
      ]);
    } catch (_) {
      return BackupParseResult.failure(const <BackupValidationError>[
        BackupValidationError(
          field: '',
          message: 'No se pudo leer el archivo de respaldo JSON.',
          code: 'invalid_json',
        ),
      ]);
    }

    if (decoded is! Map<String, dynamic>) {
      return BackupParseResult.failure(const <BackupValidationError>[
        BackupValidationError(
          field: '',
          message:
              'El respaldo debe ser un objeto JSON con la estructura de Mi Garage.',
          code: 'invalid_type',
        ),
      ]);
    }

    final List<BackupValidationError> errors = <BackupValidationError>[];
    void addError(String field, String message, String code) {
      if (errors.length < _maxCollectedErrors) {
        errors.add(
          BackupValidationError(field: field, message: message, code: code),
        );
      }
    }

    void addValidationErrors(
      ValidationResult result, {
      String fieldPrefix = '',
    }) {
      for (final ValidationError err in result.errors) {
        if (errors.length >= _maxCollectedErrors) return;
        errors.add(err.toBackupError(fieldPrefix: fieldPrefix));
      }
    }

    // 1. Validate schemaVersion first so v1 and v2 envelopes use the right key set.
    final Object? rawSchemaVersion = decoded['schemaVersion'];
    int? schemaVersion;
    if (decoded.containsKey('schemaVersion')) {
      if (rawSchemaVersion is! int) {
        addError(
          'schemaVersion',
          'El campo "schemaVersion" debe ser un número entero.',
          'invalid_type',
        );
      } else if (!AppConstants.supportedBackupSchemaVersions.contains(
        rawSchemaVersion,
      )) {
        addError(
          'schemaVersion',
          'Versión de esquema no soportada ($rawSchemaVersion); se requiere versión 1 o ${AppConstants.backupSchemaVersion}.',
          'invalid_enum',
        );
      } else {
        schemaVersion = rawSchemaVersion;
      }
    }

    // 2. Envelope keys (hasAll + hasOnly matching schemaVersion 1 or 2)
    final Set<String> expectedEnvelopeFields = schemaVersion == 1
        ? BackupBundle.envelopeFieldsV1
        : BackupBundle.envelopeFields;
    addValidationErrors(
      DomainValidators.validateMapKeys(
        decoded,
        requiredKeys: expectedEnvelopeFields,
        allowedKeys: expectedEnvelopeFields,
      ),
    );

    final Object? rawApp = decoded['app'];
    String? appId;
    if (decoded.containsKey('app')) {
      if (rawApp is! String) {
        addError('app', 'El campo "app" debe ser texto.', 'invalid_type');
      } else if (rawApp != AppConstants.backupAppIdentifier) {
        addError(
          'app',
          'El respaldo pertenece a otra aplicación ("$rawApp").',
          'invalid_enum',
        );
      } else {
        appId = rawApp;
      }
    }

    DateTime? exportedAt;
    if (decoded.containsKey('exportedAt')) {
      exportedAt = _parseStrictUtcDate(decoded['exportedAt']);
      if (exportedAt == null) {
        addError(
          'exportedAt',
          'El campo "exportedAt" debe ser una fecha ISO-8601 válida.',
          'invalid_type',
        );
      }
    }

    // 3. Preferences section
    UserPreferences? preferences;
    if (decoded.containsKey('preferences')) {
      final Object? rawPrefs = decoded['preferences'];
      if (rawPrefs is! Map<String, dynamic>) {
        addError(
          'preferences',
          'La sección "preferences" debe ser un objeto JSON.',
          'invalid_type',
        );
      } else {
        preferences = _parseRawPreferences(rawPrefs, addError, addValidationErrors);
      }
    }

    // 4. Vehicle section
    Vehicle? vehicle;
    if (decoded.containsKey('vehicle')) {
      final Object? rawVehicle = decoded['vehicle'];
      if (rawVehicle is! Map<String, dynamic>) {
        addError(
          'vehicle',
          'La sección "vehicle" debe ser un objeto JSON.',
          'invalid_type',
        );
      } else {
        vehicle = _parseRawVehicle(rawVehicle, addError, addValidationErrors);
      }
    }

    // 5. Maintenance Plan section
    final List<MaintenancePlanItem> planItems = <MaintenancePlanItem>[];
    if (decoded.containsKey('maintenancePlan')) {
      final Object? rawPlan = decoded['maintenancePlan'];
      if (rawPlan is! List) {
        addError(
          'maintenancePlan',
          'La sección "maintenancePlan" debe ser una lista JSON.',
          'invalid_type',
        );
      } else if (rawPlan.length > DomainValidators.maxBackupPlanItems) {
        addError(
          'maintenancePlan',
          'El respaldo supera el límite máximo de ${DomainValidators.maxBackupPlanItems} ítems en el plan.',
          'max_items_exceeded',
        );
      } else {
        for (int i = 0; i < rawPlan.length; i++) {
          if (errors.length >= _maxCollectedErrors) break;
          final Object? entry = rawPlan[i];
          if (entry is! Map<String, dynamic>) {
            addError(
              'maintenancePlan[$i]',
              'El ítem maintenancePlan[$i] debe ser un objeto JSON.',
              'invalid_type',
            );
            continue;
          }
          final MaintenancePlanItem? item = _parseRawPlanItem(
            entry,
            'maintenancePlan[$i].',
            addError,
            addValidationErrors,
          );
          if (item != null) planItems.add(item);
        }
      }
    }

    // 6. Maintenance Records section
    final List<MaintenanceRecord> records = <MaintenanceRecord>[];
    if (decoded.containsKey('maintenanceRecords')) {
      final Object? rawRecords = decoded['maintenanceRecords'];
      if (rawRecords is! List) {
        addError(
          'maintenanceRecords',
          'La sección "maintenanceRecords" debe ser una lista JSON.',
          'invalid_type',
        );
      } else if (rawRecords.length > DomainValidators.maxBackupRecords) {
        addError(
          'maintenanceRecords',
          'El respaldo supera el límite máximo de ${DomainValidators.maxBackupRecords} registros de mantenimiento.',
          'max_items_exceeded',
        );
      } else {
        for (int i = 0; i < rawRecords.length; i++) {
          if (errors.length >= _maxCollectedErrors) break;
          final Object? entry = rawRecords[i];
          if (entry is! Map<String, dynamic>) {
            addError(
              'maintenanceRecords[$i]',
              'El registro maintenanceRecords[$i] debe ser un objeto JSON.',
              'invalid_type',
            );
            continue;
          }
          final MaintenanceRecord? record = _parseRawRecord(
            entry,
            'maintenanceRecords[$i].',
            addError,
            addValidationErrors,
          );
          if (record != null) records.add(record);
        }
      }
    }

    // 7. Odometer Logs section
    final List<OdometerLog> odometerLogs = <OdometerLog>[];
    if (decoded.containsKey('odometerLogs')) {
      final Object? rawLogs = decoded['odometerLogs'];
      if (rawLogs is! List) {
        addError(
          'odometerLogs',
          'La sección "odometerLogs" debe ser una lista JSON.',
          'invalid_type',
        );
      } else if (rawLogs.length > DomainValidators.maxBackupOdometerLogs) {
        addError(
          'odometerLogs',
          'El respaldo supera el límite máximo de ${DomainValidators.maxBackupOdometerLogs} registros de odómetro.',
          'max_items_exceeded',
        );
      } else {
        for (int i = 0; i < rawLogs.length; i++) {
          if (errors.length >= _maxCollectedErrors) break;
          final Object? entry = rawLogs[i];
          if (entry is! Map<String, dynamic>) {
            addError(
              'odometerLogs[$i]',
              'El registro odometerLogs[$i] debe ser un objeto JSON.',
              'invalid_type',
            );
            continue;
          }
          final OdometerLog? log = _parseRawOdometerLog(
            entry,
            'odometerLogs[$i].',
            addError,
            addValidationErrors,
          );
          if (log != null) odometerLogs.add(log);
        }
      }
    }

    // 8. Phase 2 collections (present in schemaVersion: 2; empty in v1)
    final Map<String, dynamic> root = decoded;
    List<FuelLog> parseFuelLogs() {
      final List<FuelLog> out = <FuelLog>[];
      final Object? raw = root['fuelLogs'];
      if (raw == null) return out;
      if (raw is! List) {
        addError('fuelLogs', 'La sección "fuelLogs" debe ser una lista JSON.', 'invalid_type');
        return out;
      }
      for (int i = 0; i < raw.length; i++) {
        final Object? entry = raw[i];
        if (entry is! Map<String, dynamic>) {
          addError('fuelLogs[$i]', 'Elemento fuelLogs[$i] inválido.', 'invalid_type');
          continue;
        }
        try {
          out.add(FuelLog.fromJson(entry));
        } on FormatException catch (e) {
          addError('fuelLogs[$i]', e.message, 'invalid_format');
        }
      }
      return out;
    }

    List<SparePartItem> parsePartCatalog() {
      final List<SparePartItem> out = <SparePartItem>[];
      final Object? raw = root['partCatalog'];
      if (raw == null) return out;
      if (raw is! List) {
        addError('partCatalog', 'La sección "partCatalog" debe ser una lista JSON.', 'invalid_type');
        return out;
      }
      for (int i = 0; i < raw.length; i++) {
        final Object? entry = raw[i];
        if (entry is! Map<String, dynamic>) {
          addError('partCatalog[$i]', 'Elemento partCatalog[$i] inválido.', 'invalid_type');
          continue;
        }
        try {
          out.add(SparePartItem.fromJson(entry));
        } on FormatException catch (e) {
          addError('partCatalog[$i]', e.message, 'invalid_format');
        }
      }
      return out;
    }

    List<CheckItem> parseCheckItems() {
      final List<CheckItem> out = <CheckItem>[];
      final Object? raw = root['checkItems'];
      if (raw == null) return out;
      if (raw is! List) {
        addError('checkItems', 'La sección "checkItems" debe ser una lista JSON.', 'invalid_type');
        return out;
      }
      for (int i = 0; i < raw.length; i++) {
        final Object? entry = raw[i];
        if (entry is! Map<String, dynamic>) {
          addError('checkItems[$i]', 'Elemento checkItems[$i] inválido.', 'invalid_type');
          continue;
        }
        try {
          out.add(CheckItem.fromJson(entry));
        } on FormatException catch (e) {
          addError('checkItems[$i]', e.message, 'invalid_format');
        }
      }
      return out;
    }

    List<Workshop> parseWorkshops() {
      final List<Workshop> out = <Workshop>[];
      final Object? raw = root['workshops'];
      if (raw == null) return out;
      if (raw is! List) {
        addError('workshops', 'La sección "workshops" debe ser una lista JSON.', 'invalid_type');
        return out;
      }
      for (int i = 0; i < raw.length; i++) {
        final Object? entry = raw[i];
        if (entry is! Map<String, dynamic>) {
          addError('workshops[$i]', 'Elemento workshops[$i] inválido.', 'invalid_type');
          continue;
        }
        try {
          out.add(Workshop.fromJson(entry));
        } on FormatException catch (e) {
          addError('workshops[$i]', e.message, 'invalid_format');
        }
      }
      return out;
    }

    final List<FuelLog> fuelLogs = parseFuelLogs();
    final List<SparePartItem> partCatalog = parsePartCatalog();
    final List<CheckItem> checkItems = parseCheckItems();
    final List<Workshop> workshops = parseWorkshops();

    if (errors.isNotEmpty ||
        schemaVersion == null ||
        appId == null ||
        exportedAt == null ||
        preferences == null ||
        vehicle == null) {
      return BackupParseResult.failure(errors);
    }

    final BackupBundle bundle = BackupBundle.create(
      schemaVersion: schemaVersion,
      app: appId,
      exportedAt: exportedAt,
      preferences: preferences,
      vehicle: vehicle,
      maintenancePlan: planItems,
      maintenanceRecords: records,
      odometerLogs: odometerLogs,
      fuelLogs: fuelLogs,
      partCatalog: partCatalog,
      checkItems: checkItems,
      workshops: workshops,
    );

    final ValidationResult domainValidation =
        DomainValidators.validateBackupBundle(bundle);
    if (!domainValidation.isValid) {
      return BackupParseResult.failure(
        domainValidation.errors
            .take(_maxCollectedErrors)
            .map((ValidationError e) => e.toBackupError())
            .toList(),
      );
    }

    return BackupParseResult.success(bundle);
  }

  UserPreferences? _parseRawPreferences(
    Map<String, dynamic> map,
    void Function(String field, String message, String code) addError,
    void Function(ValidationResult result, {String fieldPrefix})
    addValidationErrors,
  ) {
    const String prefix = 'preferences.';
    final ValidationResult keyResult = DomainValidators.validateMapKeys(
      map,
      requiredKeys: UserPreferences.firestoreFields,
      allowedKeys: UserPreferences.firestoreFields,
      fieldPrefix: prefix,
    );
    addValidationErrors(keyResult);

    final String? uid = _readReqString(map, 'uid', prefix, addError);
    final String? currency = _readReqString(map, 'currency', prefix, addError);
    final String? distanceUnit = _readReqString(
      map,
      'distanceUnit',
      prefix,
      addError,
    );
    final int? kmThreshold = _readReqInt(map, 'kmThreshold', prefix, addError);
    final int? daysThreshold = _readReqInt(
      map,
      'daysThreshold',
      prefix,
      addError,
    );
    final int? odometerReminderDays = _readReqInt(
      map,
      'odometerReminderDays',
      prefix,
      addError,
    );
    final double? defaultKmPerDay = _readReqDouble(
      map,
      'defaultKmPerDay',
      prefix,
      addError,
    );
    final String? rawThemeMode = _readReqString(
      map,
      'themeMode',
      prefix,
      addError,
    );
    final AppThemePreference? themeMode = rawThemeMode == null
        ? null
        : AppThemePreference.tryFromWire(rawThemeMode);
    if (rawThemeMode != null && themeMode == null) {
      addError(
        '${prefix}themeMode',
        'El tema "$rawThemeMode" no es válido (use system, light o dark).',
        'invalid_enum',
      );
    }
    final bool? notificationsEnabled = _readReqBool(
      map,
      'notificationsEnabled',
      prefix,
      addError,
    );
    final bool? onboardingCompleted = _readReqBool(
      map,
      'onboardingCompleted',
      prefix,
      addError,
    );
    final DateTime? createdAt = _readReqDate(
      map,
      'createdAt',
      prefix,
      addError,
    );
    final DateTime? updatedAt = _readReqDate(
      map,
      'updatedAt',
      prefix,
      addError,
    );

    if (!keyResult.isValid ||
        uid == null ||
        currency == null ||
        distanceUnit == null ||
        kmThreshold == null ||
        daysThreshold == null ||
        odometerReminderDays == null ||
        defaultKmPerDay == null ||
        themeMode == null ||
        notificationsEnabled == null ||
        onboardingCompleted == null ||
        createdAt == null ||
        updatedAt == null) {
      return null;
    }

    return UserPreferences(
      uid: uid,
      currency: currency,
      distanceUnit: distanceUnit,
      kmThreshold: kmThreshold,
      daysThreshold: daysThreshold,
      odometerReminderDays: odometerReminderDays,
      defaultKmPerDay: defaultKmPerDay,
      themeMode: themeMode,
      notificationsEnabled: notificationsEnabled,
      onboardingCompleted: onboardingCompleted,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  Vehicle? _parseRawVehicle(
    Map<String, dynamic> map,
    void Function(String field, String message, String code) addError,
    void Function(ValidationResult result, {String fieldPrefix})
    addValidationErrors,
  ) {
    const String prefix = 'vehicle.';
    final ValidationResult keyResult = DomainValidators.validateMapKeys(
      map,
      requiredKeys: _vehicleRequiredKeys,
      allowedKeys: _vehicleAllowedKeys,
      fieldPrefix: prefix,
    );
    addValidationErrors(keyResult);

    final String? id = _readReqString(map, 'id', prefix, addError);
    final String? make = _readReqString(map, 'make', prefix, addError);
    final String? model = _readReqString(map, 'model', prefix, addError);
    final String? trim = _readOptString(map, 'trim', prefix, addError);
    final int? yearFabrication = _readReqInt(
      map,
      'yearFabrication',
      prefix,
      addError,
    );
    final int? yearModel = _readReqInt(map, 'yearModel', prefix, addError);
    final String? color = _readOptString(map, 'color', prefix, addError);
    final String? fuelType = _readReqString(map, 'fuelType', prefix, addError);
    final String? engineCode = _readOptString(
      map,
      'engineCode',
      prefix,
      addError,
    );
    final String? transmission = _readOptString(
      map,
      'transmission',
      prefix,
      addError,
    );
    final String? plate = _readOptString(map, 'plate', prefix, addError);
    final String? vin = _readOptString(map, 'vin', prefix, addError);
    final String? engineSerial = _readOptString(
      map,
      'engineSerial',
      prefix,
      addError,
    );
    final int? currentOdometerKm = _readReqInt(
      map,
      'currentOdometerKm',
      prefix,
      addError,
    );
    final DateTime? lastOdometerDate = _readReqDate(
      map,
      'lastOdometerDate',
      prefix,
      addError,
    );
    final double? avgKmPerDay = _readReqDouble(
      map,
      'avgKmPerDay',
      prefix,
      addError,
    );
    final bool? baselineCompleted = _readReqBool(
      map,
      'baselineCompleted',
      prefix,
      addError,
    );
    final DateTime? createdAt = _readReqDate(
      map,
      'createdAt',
      prefix,
      addError,
    );
    final DateTime? updatedAt = _readReqDate(
      map,
      'updatedAt',
      prefix,
      addError,
    );

    if (!keyResult.isValid ||
        id == null ||
        make == null ||
        model == null ||
        trim == null ||
        yearFabrication == null ||
        yearModel == null ||
        color == null ||
        fuelType == null ||
        engineCode == null ||
        transmission == null ||
        plate == null ||
        vin == null ||
        engineSerial == null ||
        currentOdometerKm == null ||
        lastOdometerDate == null ||
        avgKmPerDay == null ||
        baselineCompleted == null ||
        createdAt == null ||
        updatedAt == null) {
      return null;
    }

    final String glpSystemBrand = _readOptString(map, 'glpSystemBrand', prefix, addError) ?? '';
    final String glpTankBrand = _readOptString(map, 'glpTankBrand', prefix, addError) ?? '';
    final String glpTankSerial = _readOptString(map, 'glpTankSerial', prefix, addError) ?? '';
    final double glpTankCapacityLiters = map.containsKey('glpTankCapacityLiters') &&
            map['glpTankCapacityLiters'] is num
        ? (map['glpTankCapacityLiters'] as num).toDouble()
        : AppConstants.defaultGlpTankCapacityLiters;
    final DateTime? glpTankManufactureDate = map.containsKey('glpTankManufactureDate') &&
            map['glpTankManufactureDate'] != null
        ? _parseStrictUtcDate(map['glpTankManufactureDate'])
        : null;
    final String soatProvider = _readOptString(map, 'soatProvider', prefix, addError) ?? '';
    final String soatPolicyNumber = _readOptString(map, 'soatPolicyNumber', prefix, addError) ?? '';
    final String insuranceProvider = _readOptString(map, 'insuranceProvider', prefix, addError) ?? '';
    final String insurancePolicyNumber = _readOptString(map, 'insurancePolicyNumber', prefix, addError) ?? '';
    final String roadsidePhone = _readOptString(map, 'roadsidePhone', prefix, addError) ?? '';
    final List<AttachmentRef> vaultAttachments = <AttachmentRef>[];
    if (map['vaultAttachments'] is List) {
      final List<dynamic> rawVault = map['vaultAttachments'] as List<dynamic>;
      for (int i = 0; i < rawVault.length; i++) {
        final Object? entry = rawVault[i];
        if (entry is Map<String, dynamic>) {
          try {
            vaultAttachments.add(AttachmentRef.fromJson(entry));
          } on FormatException catch (e) {
            addError('${prefix}vaultAttachments[$i]', e.message, 'invalid_format');
          }
        }
      }
    }

    return Vehicle(
      id: id,
      make: make,
      model: model,
      trim: trim,
      yearFabrication: yearFabrication,
      yearModel: yearModel,
      color: color,
      fuelType: fuelType,
      engineCode: engineCode,
      transmission: transmission,
      plate: plate,
      vin: vin,
      engineSerial: engineSerial,
      currentOdometerKm: currentOdometerKm,
      lastOdometerDate: lastOdometerDate,
      avgKmPerDay: avgKmPerDay,
      baselineCompleted: baselineCompleted,
      glpSystemBrand: glpSystemBrand,
      glpTankBrand: glpTankBrand,
      glpTankSerial: glpTankSerial,
      glpTankCapacityLiters: glpTankCapacityLiters,
      glpTankManufactureDate: glpTankManufactureDate,
      soatProvider: soatProvider,
      soatPolicyNumber: soatPolicyNumber,
      insuranceProvider: insuranceProvider,
      insurancePolicyNumber: insurancePolicyNumber,
      roadsidePhone: roadsidePhone,
      vaultAttachments: List<AttachmentRef>.unmodifiable(vaultAttachments),
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  MaintenancePlanItem? _parseRawPlanItem(
    Map<String, dynamic> map,
    String prefix,
    void Function(String field, String message, String code) addError,
    void Function(ValidationResult result, {String fieldPrefix})
    addValidationErrors,
  ) {
    final ValidationResult keyResult = DomainValidators.validateMapKeys(
      map,
      requiredKeys: _planRequiredKeys,
      allowedKeys: _planAllowedKeys,
      fieldPrefix: prefix,
    );
    addValidationErrors(keyResult);

    bool ok = keyResult.isValid;
    final String? id = _readReqString(map, 'id', prefix, addError);
    final ({bool ok, String? value}) templateKey = _readNullableString(
      map,
      'templateKey',
      prefix,
      addError,
    );
    ok = ok && templateKey.ok;

    final String? name = _readReqString(map, 'name', prefix, addError);
    final String? rawCategory = _readReqString(
      map,
      'category',
      prefix,
      addError,
    );
    final MaintenanceCategory? category = rawCategory == null
        ? null
        : MaintenanceCategory.tryFromWire(rawCategory);
    if (rawCategory != null && category == null) {
      addError(
        '${prefix}category',
        'La categoría "$rawCategory" no es válida.',
        'invalid_enum',
      );
    }

    final String? rawActionType = _readReqString(
      map,
      'actionType',
      prefix,
      addError,
    );
    final MaintenanceActionType? actionType = rawActionType == null
        ? null
        : MaintenanceActionType.tryFromWire(rawActionType);
    if (rawActionType != null && actionType == null) {
      addError(
        '${prefix}actionType',
        'El tipo de acción "$rawActionType" no es válido.',
        'invalid_enum',
      );
    }

    final ({bool ok, int? value}) intervalKm = _readNullableInt(
      map,
      'intervalKm',
      prefix,
      addError,
    );
    ok = ok && intervalKm.ok;
    final ({bool ok, int? value}) intervalMonths = _readNullableInt(
      map,
      'intervalMonths',
      prefix,
      addError,
    );
    ok = ok && intervalMonths.ok;

    final String? specNote = _readOptString(map, 'specNote', prefix, addError);

    final String? rawCriticality = _readReqString(
      map,
      'criticality',
      prefix,
      addError,
    );
    final Criticality? criticality = rawCriticality == null
        ? null
        : Criticality.tryFromWire(rawCriticality);
    if (rawCriticality != null && criticality == null) {
      addError(
        '${prefix}criticality',
        'La criticidad "$rawCriticality" no es válida.',
        'invalid_enum',
      );
    }

    final ({bool ok, int? value}) lastDoneKm = _readNullableInt(
      map,
      'lastDoneKm',
      prefix,
      addError,
    );
    ok = ok && lastDoneKm.ok;
    final ({bool ok, DateTime? value}) lastDoneDate = _readNullableDate(
      map,
      'lastDoneDate',
      prefix,
      addError,
    );
    ok = ok && lastDoneDate.ok;

    final bool? active = _readReqBool(map, 'active', prefix, addError);
    final int? sortOrder = _readReqInt(map, 'sortOrder', prefix, addError);
    final DateTime? createdAt = _readReqDate(
      map,
      'createdAt',
      prefix,
      addError,
    );
    final DateTime? updatedAt = _readReqDate(
      map,
      'updatedAt',
      prefix,
      addError,
    );

    if (!ok ||
        id == null ||
        name == null ||
        category == null ||
        actionType == null ||
        specNote == null ||
        criticality == null ||
        active == null ||
        sortOrder == null ||
        createdAt == null ||
        updatedAt == null) {
      return null;
    }

    return MaintenancePlanItem(
      id: id,
      templateKey: templateKey.value,
      name: name,
      category: category,
      actionType: actionType,
      intervalKm: intervalKm.value,
      intervalMonths: intervalMonths.value,
      specNote: specNote,
      criticality: criticality,
      lastDoneKm: lastDoneKm.value,
      lastDoneDate: lastDoneDate.value,
      active: active,
      sortOrder: sortOrder,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  MaintenanceRecord? _parseRawRecord(
    Map<String, dynamic> map,
    String prefix,
    void Function(String field, String message, String code) addError,
    void Function(ValidationResult result, {String fieldPrefix})
    addValidationErrors,
  ) {
    final ValidationResult keyResult = DomainValidators.validateMapKeys(
      map,
      requiredKeys: _recordRequiredKeys,
      allowedKeys: _recordAllowedKeys,
      fieldPrefix: prefix,
    );
    addValidationErrors(keyResult);

    bool ok = keyResult.isValid;
    final String? id = _readReqString(map, 'id', prefix, addError);
    final DateTime? date = _readReqDate(map, 'date', prefix, addError);
    final int? odometerKm = _readReqInt(map, 'odometerKm', prefix, addError);

    final String? rawType = _readReqString(map, 'type', prefix, addError);
    final MaintenanceRecordType? type = rawType == null
        ? null
        : MaintenanceRecordType.tryFromWire(rawType);
    if (rawType != null && type == null) {
      addError(
        '${prefix}type',
        'El tipo de registro "$rawType" no es válido.',
        'invalid_enum',
      );
    }

    final String? rawCategory = _readReqString(
      map,
      'category',
      prefix,
      addError,
    );
    final MaintenanceCategory? category = rawCategory == null
        ? null
        : MaintenanceCategory.tryFromWire(rawCategory);
    if (rawCategory != null && category == null) {
      addError(
        '${prefix}category',
        'La categoría "$rawCategory" no es válida.',
        'invalid_enum',
      );
    }

    final String? title = _readReqString(map, 'title', prefix, addError);
    final String? workshop = _readOptString(map, 'workshop', prefix, addError);
    final double? laborCost = _readReqDouble(
      map,
      'laborCost',
      prefix,
      addError,
    );
    final double? partsCost = _readReqDouble(
      map,
      'partsCost',
      prefix,
      addError,
    );
    final double? totalCost = _readReqDouble(
      map,
      'totalCost',
      prefix,
      addError,
    );
    final String? notes = _readOptString(map, 'notes', prefix, addError);
    final DateTime? createdAt = _readReqDate(
      map,
      'createdAt',
      prefix,
      addError,
    );
    final DateTime? updatedAt = _readReqDate(
      map,
      'updatedAt',
      prefix,
      addError,
    );

    final List<MaintenancePart> parts = <MaintenancePart>[];
    if (map.containsKey('parts')) {
      final Object? rawParts = map['parts'];
      if (rawParts is! List) {
        ok = false;
        addError(
          '${prefix}parts',
          'El campo "parts" debe ser una lista JSON.',
          'invalid_type',
        );
      } else if (rawParts.length > AppConstants.maxPartsPerRecord) {
        ok = false;
        addError(
          '${prefix}parts',
          'Un registro no puede superar ${AppConstants.maxPartsPerRecord} repuestos.',
          'max_items_exceeded',
        );
      } else {
        for (int i = 0; i < rawParts.length; i++) {
          final Object? entry = rawParts[i];
          if (entry is! Map<String, dynamic>) {
            ok = false;
            addError(
              '${prefix}parts[$i]',
              'El repuesto parts[$i] debe ser un objeto JSON.',
              'invalid_type',
            );
            continue;
          }
          final MaintenancePart? part = _parseRawPart(
            entry,
            '${prefix}parts[$i].',
            addError,
            addValidationErrors,
          );
          if (part == null) {
            ok = false;
          } else {
            parts.add(part);
          }
        }
      }
    }

    final List<String> linkedIds = <String>[];
    if (map.containsKey('linkedPlanItemIds')) {
      final Object? rawLinked = map['linkedPlanItemIds'];
      if (rawLinked is! List) {
        ok = false;
        addError(
          '${prefix}linkedPlanItemIds',
          'El campo "linkedPlanItemIds" debe ser una lista JSON.',
          'invalid_type',
        );
      } else if (rawLinked.length > AppConstants.maxLinkedPlanItemsPerRecord) {
        ok = false;
        addError(
          '${prefix}linkedPlanItemIds',
          'No se pueden vincular más de ${AppConstants.maxLinkedPlanItemsPerRecord} ítems del plan por registro.',
          'max_items_exceeded',
        );
      } else {
        for (int i = 0; i < rawLinked.length; i++) {
          final Object? entry = rawLinked[i];
          if (entry is! String) {
            ok = false;
            addError(
              '${prefix}linkedPlanItemIds[$i]',
              'El identificador vinculado debe ser texto.',
              'invalid_type',
            );
          } else {
            linkedIds.add(entry);
          }
        }
      }
    }

    if (!ok ||
        id == null ||
        date == null ||
        odometerKm == null ||
        type == null ||
        category == null ||
        title == null ||
        workshop == null ||
        laborCost == null ||
        partsCost == null ||
        totalCost == null ||
        notes == null ||
        createdAt == null ||
        updatedAt == null) {
      return null;
    }

    final List<AttachmentRef> attachments = <AttachmentRef>[];
    if (map['attachments'] is List) {
      final List<dynamic> rawAtts = map['attachments'] as List<dynamic>;
      for (int i = 0; i < rawAtts.length; i++) {
        final Object? entry = rawAtts[i];
        if (entry is Map<String, dynamic>) {
          try {
            attachments.add(AttachmentRef.fromJson(entry));
          } on FormatException catch (e) {
            addError('${prefix}attachments[$i]', e.message, 'invalid_format');
          }
        }
      }
    }

    return MaintenanceRecord(
      id: id,
      date: date,
      odometerKm: odometerKm,
      type: type,
      category: category,
      title: title,
      workshop: workshop,
      laborCost: laborCost,
      partsCost: partsCost,
      totalCost: totalCost,
      parts: List<MaintenancePart>.unmodifiable(parts),
      linkedPlanItemIds: List<String>.unmodifiable(linkedIds),
      notes: notes,
      attachments: List<AttachmentRef>.unmodifiable(attachments),
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  MaintenancePart? _parseRawPart(
    Map<String, dynamic> map,
    String prefix,
    void Function(String field, String message, String code) addError,
    void Function(ValidationResult result, {String fieldPrefix})
    addValidationErrors,
  ) {
    final ValidationResult keyResult = DomainValidators.validateMapKeys(
      map,
      requiredKeys: _partRequiredKeys,
      allowedKeys: MaintenancePart.wireFields,
      fieldPrefix: prefix,
    );
    addValidationErrors(keyResult);

    final String? name = _readReqString(map, 'name', prefix, addError);
    final String? brand = _readOptString(map, 'brand', prefix, addError);
    final String? partNumber = _readOptString(
      map,
      'partNumber',
      prefix,
      addError,
    );
    final double? quantity = _readReqDouble(map, 'quantity', prefix, addError);
    final double? unitCost = _readReqDouble(map, 'unitCost', prefix, addError);
    final double? subtotal = _readReqDouble(map, 'subtotal', prefix, addError);

    if (!keyResult.isValid ||
        name == null ||
        brand == null ||
        partNumber == null ||
        quantity == null ||
        unitCost == null ||
        subtotal == null) {
      return null;
    }

    return MaintenancePart(
      name: name,
      brand: brand,
      partNumber: partNumber,
      quantity: quantity,
      unitCost: unitCost,
      subtotal: subtotal,
    );
  }

  OdometerLog? _parseRawOdometerLog(
    Map<String, dynamic> map,
    String prefix,
    void Function(String field, String message, String code) addError,
    void Function(ValidationResult result, {String fieldPrefix})
    addValidationErrors,
  ) {
    final ValidationResult keyResult = DomainValidators.validateMapKeys(
      map,
      requiredKeys: _odometerLogKeys,
      allowedKeys: _odometerLogKeys,
      fieldPrefix: prefix,
    );
    addValidationErrors(keyResult);

    final String? id = _readReqString(map, 'id', prefix, addError);
    final DateTime? date = _readReqDate(map, 'date', prefix, addError);
    final int? odometerKm = _readReqInt(map, 'odometerKm', prefix, addError);
    final String? rawSource = _readReqString(map, 'source', prefix, addError);
    final OdometerLogSource? source = rawSource == null
        ? null
        : OdometerLogSource.tryFromWire(rawSource);
    if (rawSource != null && source == null) {
      addError(
        '${prefix}source',
        'El origen de odómetro "$rawSource" no es válido.',
        'invalid_enum',
      );
    }
    final DateTime? createdAt = _readReqDate(
      map,
      'createdAt',
      prefix,
      addError,
    );

    if (!keyResult.isValid ||
        id == null ||
        date == null ||
        odometerKm == null ||
        source == null ||
        createdAt == null) {
      return null;
    }

    return OdometerLog(
      id: id,
      date: date,
      odometerKm: odometerKm,
      source: source,
      createdAt: createdAt,
    );
  }

  // ---------------------------------------------------------------------------
  // 4. Offline Latin-1-Safe PDF Lifecycle Report
  // ---------------------------------------------------------------------------

  /// Generates an offline A4 PDF lifecycle dossier safe for built-in Helvetica
  /// WinAnsi/Latin-1 encoding (zero network font downloads).
  Future<Uint8List> generatePdfReport({
    required Vehicle vehicle,
    required UserPreferences preferences,
    required List<EvaluatedPlanItem> evaluatedPlan,
    required List<MaintenanceRecord> records,
    required CostAnalyticsSummary analytics,
    required DateTime now,
    CitvScheduleInfo? citvSchedule,
    MilestoneRadar? milestoneRadar,
    FuelAnalyticsSummary? fuelAnalytics,
    TcoAnalyticsSummary? tcoAnalytics,
    Map<String, Uint8List> attachmentImages = const <String, Uint8List>{},
  }) async {
    const PdfColor rojoSenal = PdfColor.fromInt(AppConstants.rojoSenalLightHex);
    const PdfColor lightGrey = PdfColors.grey100;
    const PdfColor borderGrey = PdfColors.grey300;
    const PdfColor textDark = PdfColors.grey900;
    const PdfColor textMuted = PdfColors.grey700;

    final String currency = preferences.currency;
    final String distanceUnit = preferences.distanceUnit;
    final DateTime limaNow = now.toUtc().add(
      const Duration(hours: AppConstants.timezoneUtcOffsetHours),
    );
    final String generatedAtLima = '${formatDateTimeLima(now)} (America/Lima)';

    final pw.Document doc = pw.Document(
      title: sanitizePdfSingleLine(
        'Historial de Mantenimiento - ${vehicle.displayName}',
      ),
      author: sanitizePdfSingleLine(AppConstants.appShortTitle),
      creator: sanitizePdfSingleLine(AppConstants.appName),
      subject: sanitizePdfSingleLine('Reporte de ciclo de vida vehicular'),
      theme: pw.ThemeData.withFont(
        base: pw.Font.helvetica(),
        bold: pw.Font.helveticaBold(),
        italic: pw.Font.helveticaOblique(),
        boldItalic: pw.Font.helveticaBoldOblique(),
      ),
    );

    final List<EvaluatedPlanItem> activePlan = sortEvaluations(
      evaluatedPlan
          .where(
            (EvaluatedPlanItem e) =>
                e.item.active && e.status != MaintenanceStatus.inactive,
          )
          .toList(),
    );

    final List<MaintenanceRecord> sortedRecords = List<MaintenanceRecord>.of(
      records,
    )..sort((MaintenanceRecord a, MaintenanceRecord b) {
        final int dateCmp = compareCalendarDates(b.date, a.date);
        if (dateCmp != 0) return dateCmp;
        final int kmCmp = b.odometerKm.compareTo(a.odometerKm);
        if (kmCmp != 0) return kmCmp;
        return a.id.compareTo(b.id);
      });

    String displayOrEmpty(String value, {String fallback = 'No registrada'}) {
      final String trimmed = value.trim();
      return trimmed.isEmpty ? fallback : trimmed;
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        maxPages: 100,
        header: (pw.Context context) {
          if (context.pageNumber == 1) return pw.SizedBox.shrink();
          return pw.Container(
            margin: const pw.EdgeInsets.only(bottom: 10),
            padding: const pw.EdgeInsets.only(bottom: 6),
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                bottom: pw.BorderSide(color: borderGrey, width: 0.7),
              ),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: <pw.Widget>[
                pw.Expanded(
                  child: pw.Text(
                    sanitizePdfSingleLine(
                      '${AppConstants.appShortTitle} - ${vehicle.displayName}',
                    ),
                    style: pw.TextStyle(
                      fontSize: 9,
                      fontWeight: pw.FontWeight.bold,
                      color: rojoSenal,
                    ),
                  ),
                ),
                pw.SizedBox(width: 8),
                pw.Text(
                  sanitizePdfSingleLine(
                    'Odómetro: ${formatKm(vehicle.currentOdometerKm, unit: distanceUnit)}',
                  ),
                  style: const pw.TextStyle(fontSize: 8.5, color: textMuted),
                ),
              ],
            ),
          );
        },
        footer: (pw.Context context) {
          return pw.Container(
            margin: const pw.EdgeInsets.only(top: 10),
            padding: const pw.EdgeInsets.only(top: 6),
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                top: pw.BorderSide(color: borderGrey, width: 0.7),
              ),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: <pw.Widget>[
                pw.Expanded(
                  child: pw.Text(
                    sanitizePdfSingleLine('Generado el $generatedAtLima'),
                    style: const pw.TextStyle(fontSize: 8, color: textMuted),
                  ),
                ),
                pw.SizedBox(width: 8),
                pw.Text(
                  sanitizePdfSingleLine(
                    'Página ${context.pageNumber} de ${context.pagesCount}',
                  ),
                  style: const pw.TextStyle(fontSize: 8, color: textMuted),
                ),
              ],
            ),
          );
        },
        build: (pw.Context context) {
          final List<pw.Widget> widgets = <pw.Widget>[
            // Brand header banner
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(14),
              decoration: const pw.BoxDecoration(
                color: rojoSenal,
                borderRadius: pw.BorderRadius.all(pw.Radius.circular(6)),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: <pw.Widget>[
                  pw.Text(
                    sanitizePdfSingleLine('REPORTE DE CICLO DE VIDA VEHICULAR'),
                    style: pw.TextStyle(
                      fontSize: 14,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.white,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    sanitizePdfSingleLine(
                      '${vehicle.displayName} | ${formatKm(vehicle.currentOdometerKm, unit: distanceUnit)} | ${formatDatePe(limaNow)}',
                    ),
                    style: const pw.TextStyle(
                      fontSize: 10,
                      color: PdfColors.white,
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 14),

            // Vehicle profile box
            _pdfSectionTitle('Ficha del Vehículo', rojoSenal),
            pw.SizedBox(height: 6),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: lightGrey,
                border: pw.Border.all(color: borderGrey, width: 0.7),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: <pw.Widget>[
                  _pdfKeyValueRow(
                    'Vehículo',
                    vehicle.displayName,
                    'Año Fab. / Modelo',
                    '${vehicle.yearFabrication} / ${vehicle.yearModel}',
                  ),
                  pw.SizedBox(height: 4),
                  _pdfKeyValueRow(
                    'Combustible',
                    vehicle.fuelType,
                    'Color',
                    displayOrEmpty(vehicle.color, fallback: 'No registrado'),
                  ),
                  pw.SizedBox(height: 4),
                  _pdfKeyValueRow(
                    'Motor',
                    displayOrEmpty(
                      vehicle.engineCode,
                      fallback: 'No registrado',
                    ),
                    'Transmisión',
                    displayOrEmpty(
                      vehicle.transmission,
                      fallback: 'No registrada',
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  _pdfKeyValueRow(
                    'Placa',
                    displayOrEmpty(vehicle.plate),
                    'VIN / Serie Motor',
                    '${displayOrEmpty(vehicle.vin, fallback: 'No registrada')} / ${displayOrEmpty(vehicle.engineSerial, fallback: 'No registrada')}',
                  ),
                  pw.SizedBox(height: 4),
                  _pdfKeyValueRow(
                    'Odómetro actual',
                    '${formatKm(vehicle.currentOdometerKm, unit: distanceUnit)} (${formatDatePe(vehicle.lastOdometerDate)})',
                    'Uso estimado',
                    '${vehicle.avgKmPerDay.toStringAsFixed(1)} $distanceUnit/día',
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 12),

            // Optional Milestone Radar & CITV Schedule
            if (milestoneRadar != null || citvSchedule != null) ...<pw.Widget>[
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: <pw.Widget>[
                  if (milestoneRadar != null)
                    pw.Expanded(
                      child: pw.Container(
                        padding: const pw.EdgeInsets.all(9),
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(color: borderGrey, width: 0.7),
                          borderRadius: const pw.BorderRadius.all(
                            pw.Radius.circular(4),
                          ),
                        ),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: <pw.Widget>[
                            pw.Text(
                              sanitizePdfText(
                                'Radar Hito ${formatKm(milestoneRadar.targetKm, unit: distanceUnit)}',
                              ),
                              style: pw.TextStyle(
                                fontSize: 9.5,
                                fontWeight: pw.FontWeight.bold,
                                color: rojoSenal,
                              ),
                            ),
                            pw.SizedBox(height: 3),
                            pw.Text(
                              sanitizePdfText(
                                milestoneRadar.isReached
                                    ? 'Hito alcanzado | Avance: ${(milestoneRadar.progress * 100).round()}%'
                                    : 'Faltan ${formatKm(milestoneRadar.kmToMilestone, unit: distanceUnit)} (estimado ${formatDatePe(milestoneRadar.projectedArrivalDate)})',
                              ),
                              style: const pw.TextStyle(
                                fontSize: 8.5,
                                color: textDark,
                              ),
                            ),
                            pw.Text(
                              sanitizePdfText(
                                'Ítems convergentes: ${milestoneRadar.dueForMilestone.length} | Críticos sin base: ${milestoneRadar.unverifiedCritical.length}',
                              ),
                              style: const pw.TextStyle(
                                fontSize: 8,
                                color: textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (milestoneRadar != null && citvSchedule != null)
                    pw.SizedBox(width: 8),
                  if (citvSchedule != null)
                    pw.Expanded(
                      child: pw.Container(
                        padding: const pw.EdgeInsets.all(9),
                        decoration: pw.BoxDecoration(
                          border: pw.Border.all(color: borderGrey, width: 0.7),
                          borderRadius: const pw.BorderRadius.all(
                            pw.Radius.circular(4),
                          ),
                        ),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: <pw.Widget>[
                            pw.Text(
                              sanitizePdfText(
                                'Ventana CITV MTC (Dígito ${citvSchedule.lastDigit})',
                              ),
                              style: pw.TextStyle(
                                fontSize: 9.5,
                                fontWeight: pw.FontWeight.bold,
                                color: rojoSenal,
                              ),
                            ),
                            pw.SizedBox(height: 3),
                            pw.Text(
                              sanitizePdfText(
                                '${citvSchedule.monthRangeLabel} (${formatDatePe(citvSchedule.windowStartDate)} al ${formatDatePe(citvSchedule.windowEndDate)})',
                              ),
                              style: const pw.TextStyle(
                                fontSize: 8.5,
                                color: textDark,
                              ),
                            ),
                            pw.Text(
                              sanitizePdfText(citvSchedule.glpAdvisory),
                              style: const pw.TextStyle(
                                fontSize: 7.5,
                                color: textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              pw.SizedBox(height: 12),
            ],

            // Cost KPI Summary
            _pdfSectionTitle(
              analytics.yearFilter == null
                  ? 'Resumen de Costos (Histórico Total)'
                  : 'Resumen de Costos (Año ${analytics.yearFilter})',
              rojoSenal,
            ),
            pw.SizedBox(height: 6),
            pw.Row(
              children: <pw.Widget>[
                _pdfKpiCard(
                  'Total invertido',
                  formatPen(analytics.totalSpent, currency: currency),
                  borderGrey,
                  rojoSenal,
                ),
                pw.SizedBox(width: 6),
                _pdfKpiCard(
                  'Repuestos (${(analytics.partsShare * 100).round()}%)',
                  formatPen(analytics.totalPartsCost, currency: currency),
                  borderGrey,
                  textDark,
                ),
                pw.SizedBox(width: 6),
                _pdfKpiCard(
                  'Mano de obra (${(analytics.laborShare * 100).round()}%)',
                  formatPen(analytics.totalLaborCost, currency: currency),
                  borderGrey,
                  textDark,
                ),
                pw.SizedBox(width: 6),
                _pdfKpiCard(
                  'Costo por $distanceUnit',
                  formatCostPerKm(
                    analytics.costPerKm,
                    currency: currency,
                    distanceUnit: distanceUnit,
                  ),
                  borderGrey,
                  textDark,
                ),
              ],
            ),
            pw.SizedBox(height: 5),
            pw.Text(
              sanitizePdfText(
                'Registros: ${analytics.recordCount} | Preventivo: ${formatPen(analytics.preventiveCost, currency: currency)} | '
                'Correctivo: ${formatPen(analytics.correctiveCost, currency: currency)} | '
                'Inspección: ${formatPen(analytics.inspectionCost, currency: currency)} | '
                'Legal: ${formatPen(analytics.legalCost, currency: currency)}',
              ),
              style: const pw.TextStyle(fontSize: 8, color: textMuted),
            ),
            pw.SizedBox(height: 14),

            // Active Maintenance Plan Table
            _pdfSectionTitle(
              'Estado del Plan de Mantenimiento (${activePlan.length} ítems activos)',
              rojoSenal,
            ),
            pw.SizedBox(height: 6),
            if (activePlan.isEmpty)
              pw.Text(
                sanitizePdfText(
                  'No hay ítems activos en el plan de mantenimiento.',
                ),
                style: const pw.TextStyle(fontSize: 9, color: textMuted),
              )
            else
              pw.TableHelper.fromTextArray(
                headerStyle: pw.TextStyle(
                  fontSize: 8,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.white,
                ),
                headerDecoration: const pw.BoxDecoration(color: rojoSenal),
                cellStyle: const pw.TextStyle(fontSize: 7.5, color: textDark),
                cellPadding: const pw.EdgeInsets.symmetric(
                  horizontal: 5,
                  vertical: 4,
                ),
                oddRowDecoration: const pw.BoxDecoration(color: lightGrey),
                border: pw.TableBorder.all(color: borderGrey, width: 0.4),
                headers: <String>[
                  sanitizePdfText('Mantenimiento'),
                  sanitizePdfText('Estado'),
                  sanitizePdfText('Intervalo'),
                  sanitizePdfText('Último servicio'),
                  sanitizePdfText('Próximo vencimiento'),
                ],
                data: activePlan.map((EvaluatedPlanItem e) {
                  final MaintenancePlanItem item = e.item;
                  final String intervalStr = <String>[
                    if (item.intervalKm != null)
                      formatKm(item.intervalKm!, unit: distanceUnit),
                    if (item.intervalMonths != null)
                      '${item.intervalMonths} m',
                  ].join(' / ');
                  final String lastDoneStr =
                      (item.lastDoneKm == null && item.lastDoneDate == null)
                      ? 'Sin registro'
                      : <String>[
                          if (item.lastDoneDate != null)
                            formatDatePe(item.lastDoneDate!),
                          if (item.lastDoneKm != null)
                            formatKm(item.lastDoneKm!, unit: distanceUnit),
                        ].join(' - ');
                  final String nextDueStr =
                      (e.nextDueKm == null && e.effectiveDueDate == null)
                      ? 'Pendiente'
                      : <String>[
                          if (e.effectiveDueDate != null)
                            formatDatePe(e.effectiveDueDate!),
                          if (e.nextDueKm != null)
                            formatKm(e.nextDueKm!, unit: distanceUnit),
                        ].join(' / ');

                  return <String>[
                    sanitizePdfSingleLine(item.name),
                    sanitizePdfSingleLine(e.status.labelEs),
                    sanitizePdfSingleLine(intervalStr),
                    sanitizePdfSingleLine(lastDoneStr),
                    sanitizePdfSingleLine(nextDueStr),
                  ];
                }).toList(),
              ),
            pw.SizedBox(height: 14),

            // Chronological Itemized Maintenance History
            _pdfSectionTitle(
              'Historial Detallado de Mantenimientos (${sortedRecords.length})',
              rojoSenal,
            ),
            pw.SizedBox(height: 6),
          ];

          if (sortedRecords.isEmpty) {
            widgets.add(
              pw.Text(
                sanitizePdfText(
                  'Aún no se han registrado servicios en el historial.',
                ),
                style: const pw.TextStyle(fontSize: 9, color: textMuted),
              ),
            );
          } else {
            for (final MaintenanceRecord record in sortedRecords) {
              // Compact record header block (bounded single-line fields; always << 1 page)
              widgets.add(
                pw.Container(
                  width: double.infinity,
                  margin: const pw.EdgeInsets.only(top: 4),
                  padding: const pw.EdgeInsets.fromLTRB(8, 6, 8, 6),
                  decoration: pw.BoxDecoration(
                    color: lightGrey,
                    border: pw.Border.all(color: borderGrey, width: 0.6),
                    borderRadius: const pw.BorderRadius.all(
                      pw.Radius.circular(3),
                    ),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: <pw.Widget>[
                      pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: <pw.Widget>[
                          pw.Expanded(
                            child: pw.Text(
                              sanitizePdfSingleLine(
                                '${formatDatePe(record.date)} | ${formatKm(record.odometerKm, unit: distanceUnit)} - ${record.title}',
                              ),
                              style: pw.TextStyle(
                                fontSize: 9,
                                fontWeight: pw.FontWeight.bold,
                                color: textDark,
                              ),
                            ),
                          ),
                          pw.SizedBox(width: 8),
                          pw.Text(
                            sanitizePdfSingleLine(
                              formatPen(record.totalCost, currency: currency),
                            ),
                            style: pw.TextStyle(
                              fontSize: 9,
                              fontWeight: pw.FontWeight.bold,
                              color: rojoSenal,
                            ),
                          ),
                        ],
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        sanitizePdfSingleLine(
                          '${record.type.labelEs} | ${record.category.labelEs}'
                          '${record.workshop.trim().isNotEmpty ? ' | Taller: ${record.workshop.trim()}' : ''}'
                          ' | Mano de obra: ${formatPen(record.laborCost, currency: currency)}'
                          ' | Repuestos: ${formatPen(record.partsCost, currency: currency)}',
                        ),
                        style: const pw.TextStyle(
                          fontSize: 7.5,
                          color: textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              );

              // Itemized parts emitted individually so long part lists span pages cleanly
              if (record.parts.isNotEmpty) {
                widgets.add(pw.SizedBox(height: 3));
                for (final MaintenancePart part in record.parts) {
                  final String cleanName = sanitizePdfSingleLine(part.name);
                  final String cleanBrand = sanitizePdfSingleLine(
                    part.brand.trim(),
                  );
                  final String cleanPartNumber = sanitizePdfSingleLine(
                    part.partNumber.trim(),
                  );
                  final String brandPart = <String>[
                    if (cleanBrand.isNotEmpty) cleanBrand,
                    if (cleanPartNumber.isNotEmpty) cleanPartNumber,
                  ].join(' / ');
                  final String detail = brandPart.isEmpty
                      ? '- $cleanName: ${formatQuantity(part.quantity)} x ${formatPen(part.unitCost, currency: currency)} = ${formatPen(part.subtotal, currency: currency)}'
                      : '- $cleanName ($brandPart): ${formatQuantity(part.quantity)} x ${formatPen(part.unitCost, currency: currency)} = ${formatPen(part.subtotal, currency: currency)}';
                  widgets.add(
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(
                        left: 10,
                        right: 8,
                        bottom: 1.5,
                      ),
                      child: pw.Text(
                        sanitizePdfSingleLine(detail),
                        style: const pw.TextStyle(
                          fontSize: 7.5,
                          color: textDark,
                        ),
                      ),
                    ),
                  );
                }
              }

              // Multi-line notes split per line & chunked so long notes span pages cleanly
              final String sanitizedNotes = sanitizePdfText(
                record.notes,
              ).trim();
              if (sanitizedNotes.isNotEmpty) {
                widgets.add(pw.SizedBox(height: 2));
                final List<String> noteLines = _splitPdfNoteLines(
                  sanitizedNotes,
                );
                for (int i = 0; i < noteLines.length; i++) {
                  final String line = noteLines[i];
                  if (i == 0) {
                    widgets.add(
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(
                          left: 10,
                          right: 8,
                          bottom: 1,
                        ),
                        child: pw.Text(
                          'Notas: $line',
                          style: pw.TextStyle(
                            fontSize: 7.5,
                            fontStyle: pw.FontStyle.italic,
                            color: textMuted,
                          ),
                        ),
                      ),
                    );
                  } else if (line.isEmpty) {
                    widgets.add(pw.SizedBox(height: 3));
                  } else {
                    widgets.add(
                      pw.Padding(
                        padding: const pw.EdgeInsets.only(
                          left: 10,
                          right: 8,
                          bottom: 1,
                        ),
                        child: pw.Text(
                          line,
                          style: pw.TextStyle(
                            fontSize: 7.5,
                            fontStyle: pw.FontStyle.italic,
                            color: textMuted,
                          ),
                        ),
                      ),
                    );
                  }
                }
              }

              widgets.add(pw.SizedBox(height: 6));
            }
          }

          if (fuelAnalytics != null && fuelAnalytics.totalCount > 0 ||
              tcoAnalytics != null) {
            widgets.add(pw.SizedBox(height: 10));
            widgets.add(
              _pdfSectionTitle(
                'Resumen de Combustible y Costo Total (TCO)',
                rojoSenal,
              ),
            );
            widgets.add(pw.SizedBox(height: 6));
            widgets.add(
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  color: lightGrey,
                  border: pw.Border.all(color: borderGrey, width: 0.7),
                  borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: <pw.Widget>[
                    if (fuelAnalytics != null && fuelAnalytics.totalCount > 0)
                      _pdfKeyValueRow(
                        'Rendimiento GLP prom.',
                        fuelAnalytics.avgGlpKmPerGallon != null
                            ? '${fuelAnalytics.avgGlpKmPerGallon!.toStringAsFixed(1)} km/gal'
                            : 'N/D',
                        'Gasto Combustible',
                        formatPen(fuelAnalytics.totalFuelCost, currency: currency),
                      ),
                    if (fuelAnalytics != null && fuelAnalytics.totalCount > 0)
                      pw.SizedBox(height: 4),
                    if (tcoAnalytics != null)
                      _pdfKeyValueRow(
                        'Costo Total (TCO)',
                        formatPen(tcoAnalytics.totalCost, currency: currency),
                        'Costo Total / $distanceUnit',
                        formatCostPerKm(
                          tcoAnalytics.costPerKm,
                          currency: currency,
                          distanceUnit: distanceUnit,
                        ),
                      ),
                  ],
                ),
              ),
            );
          }

          final List<({MaintenanceRecord record, AttachmentRef ref, Uint8List? bytes})>
          appendixEntries =
              <({MaintenanceRecord record, AttachmentRef ref, Uint8List? bytes})>[
                for (final MaintenanceRecord record in sortedRecords)
                  for (final AttachmentRef ref in record.attachments)
                    if (attachmentImages.containsKey(ref.id) || ref.isPdf)
                      (
                        record: record,
                        ref: ref,
                        bytes: attachmentImages[ref.id],
                      ),
              ];
          if (appendixEntries.isNotEmpty && attachmentImages.isNotEmpty) {
            widgets.add(pw.SizedBox(height: 12));
            widgets.add(
              _pdfSectionTitle('Anexo: Boletas y Comprobantes', rojoSenal),
            );
            widgets.add(pw.SizedBox(height: 6));
            for (final entry in appendixEntries) {
              final String caption = sanitizePdfSingleLine(
                '${formatDatePe(entry.record.date)} - ${entry.record.title} - '
                '${entry.ref.label.isNotEmpty ? entry.ref.label : entry.ref.name}',
              );
              if (entry.bytes != null) {
                try {
                  final pw.MemoryImage img = pw.MemoryImage(entry.bytes!);
                  widgets.add(
                    pw.Container(
                      margin: const pw.EdgeInsets.only(bottom: 10),
                      padding: const pw.EdgeInsets.all(6),
                      decoration: pw.BoxDecoration(
                        border: pw.Border.all(color: borderGrey, width: 0.6),
                        borderRadius: const pw.BorderRadius.all(
                          pw.Radius.circular(4),
                        ),
                      ),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: <pw.Widget>[
                          pw.Text(
                            caption,
                            style: pw.TextStyle(
                              fontSize: 8,
                              fontWeight: pw.FontWeight.bold,
                              color: textDark,
                            ),
                          ),
                          pw.SizedBox(height: 4),
                          pw.ConstrainedBox(
                            constraints: const pw.BoxConstraints(maxHeight: 280),
                            child: pw.Image(img, fit: pw.BoxFit.contain),
                          ),
                        ],
                      ),
                    ),
                  );
                } catch (_) {
                  widgets.add(
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(bottom: 4),
                      child: pw.Text(
                        sanitizePdfSingleLine(
                          '$caption (imagen no incrustable en PDF)',
                        ),
                        style: const pw.TextStyle(
                          fontSize: 7.5,
                          color: textMuted,
                        ),
                      ),
                    ),
                  );
                }
              } else {
                widgets.add(
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 4),
                    child: pw.Text(
                      sanitizePdfSingleLine('[PDF adjunto] $caption'),
                      style: const pw.TextStyle(
                        fontSize: 7.5,
                        color: textMuted,
                      ),
                    ),
                  ),
                );
              }
            }
          }

          return widgets;
        },
      ),
    );

    return doc.save();
  }

  pw.Widget _pdfSectionTitle(String title, PdfColor accent) {
    return pw.Text(
      sanitizePdfSingleLine(title),
      style: pw.TextStyle(
        fontSize: 11,
        fontWeight: pw.FontWeight.bold,
        color: accent,
      ),
    );
  }

  pw.Widget _pdfKeyValueRow(
    String leftLabel,
    String leftValue,
    String rightLabel,
    String rightValue,
  ) {
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: <pw.Widget>[
        pw.Expanded(
          child: pw.Text(
            sanitizePdfSingleLine('$leftLabel: $leftValue'),
            style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey900),
          ),
        ),
        pw.SizedBox(width: 10),
        pw.Expanded(
          child: pw.Text(
            sanitizePdfSingleLine('$rightLabel: $rightValue'),
            style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey900),
          ),
        ),
      ],
    );
  }

  pw.Widget _pdfKpiCard(
    String label,
    String value,
    PdfColor borderColor,
    PdfColor valueColor,
  ) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(8),
        decoration: pw.BoxDecoration(
          border: pw.Border.all(color: borderColor, width: 0.6),
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: <pw.Widget>[
            pw.Text(
              sanitizePdfSingleLine(label),
              style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
            ),
            pw.SizedBox(height: 3),
            pw.Text(
              sanitizePdfSingleLine(value),
              style: pw.TextStyle(
                fontSize: 10,
                fontWeight: pw.FontWeight.bold,
                color: valueColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 5. Public Pure Static Helpers
  // ---------------------------------------------------------------------------

  /// Folds an RFC 5545 content line so every physical line is at most 75 UTF-8
  /// octets without ever splitting multi-byte UTF-8 runes.
  static String foldIcsLine(String line) {
    if (utf8.encode(line).length <= 75) return line;
    final StringBuffer buffer = StringBuffer();
    int currentLineBytes = 0;
    int maxBytes = 75;

    for (final int rune in line.runes) {
      final String char = String.fromCharCode(rune);
      final int charBytes = utf8.encode(char).length;
      if (currentLineBytes + charBytes > maxBytes && currentLineBytes > 0) {
        buffer.write('\r\n ');
        currentLineBytes = 1; // Leading space on continuation line is 1 octet.
        maxBytes = 75;
      }
      buffer.write(char);
      currentLineBytes += charBytes;
    }

    return buffer.toString();
  }

  static final RegExp _icsForbiddenControlChars = RegExp(
    r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]',
  );

  /// Escapes RFC 5545 TEXT values (`\`, `;`, `,`, and newlines) after stripping
  /// RFC 5545-forbidden C0/DEL control characters (`U+0000`–`U+0008`, `U+000B`,
  /// `U+000C`, `U+000E`–`U+001F`, `U+007F`).
  static String escapeIcsText(String input) {
    return input
        .replaceAll(_icsForbiddenControlChars, '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll(r'\', r'\\')
        .replaceAll(';', r'\;')
        .replaceAll(',', r'\,')
        .replaceAll('\n', r'\n');
  }

  /// Sanitizes arbitrary Unicode text for built-in PDF Helvetica WinAnsi /
  /// Latin-1 encoding so `latin1.encode` never throws and Spanish accents
  /// (`áéíóúñÁÉÍÓÚÑüÜ¿¡°`) remain crisp.
  static String sanitizePdfText(String input) {
    if (input.isEmpty) return '';
    final String normalized = input
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('\t', ' ')
        .replaceAll('\u2013', '-')
        .replaceAll('\u2014', '-')
        .replaceAll('\u2212', '-')
        .replaceAll('\u2018', "'")
        .replaceAll('\u2019', "'")
        .replaceAll('\u201C', '"')
        .replaceAll('\u201D', '"')
        .replaceAll('\u2026', '...')
        .replaceAll('\u2022', '-')
        .replaceAll('\u25AA', '-')
        .replaceAll('\u25CF', '-')
        .replaceAll('\u2192', '->')
        .replaceAll('\u2190', '<-')
        .replaceAll('\u2264', '<=')
        .replaceAll('\u2265', '>=')
        .replaceAll('\u20AC', 'EUR')
        .replaceAll('\u00A0', ' ')
        .replaceAll('\u202F', ' ')
        .replaceAll('\u3000', ' ');

    final StringBuffer buffer = StringBuffer();
    for (final int rune in normalized.runes) {
      if (rune >= 0x2000 && rune <= 0x200A) {
        buffer.write(' ');
      } else if (rune == 0x0A ||
          (rune >= 0x20 && rune <= 0x7E) ||
          (rune >= 0xA0 && rune <= 0xFF)) {
        buffer.writeCharCode(rune);
      }
    }
    return buffer.toString();
  }

  /// Sanitizes arbitrary Unicode text for single-line PDF labels by applying
  /// [sanitizePdfText] and collapsing line breaks into spaces.
  static String sanitizePdfSingleLine(String input) {
    if (input.isEmpty) return '';
    return sanitizePdfText(input).replaceAll(RegExp(r'\n+'), ' ');
  }

  // ---------------------------------------------------------------------------
  // Private Formatting & Raw JSON Readers
  // ---------------------------------------------------------------------------

  static List<String> _splitPdfNoteLines(
    String sanitizedNotes, {
    int maxCharsPerLine = 240,
  }) {
    final List<String> result = <String>[];
    for (final String rawLine in sanitizedNotes.split('\n')) {
      if (rawLine.length <= maxCharsPerLine) {
        result.add(rawLine);
        continue;
      }
      int start = 0;
      while (start < rawLine.length) {
        final int end = start + maxCharsPerLine;
        if (end >= rawLine.length) {
          result.add(rawLine.substring(start));
          break;
        }
        final int lastSpace = rawLine.lastIndexOf(' ', end);
        if (lastSpace > start) {
          result.add(rawLine.substring(start, lastSpace));
          start = lastSpace + 1;
        } else {
          result.add(rawLine.substring(start, end));
          start = end;
        }
      }
    }
    return result;
  }

  static String _formatIcsDate(DateTime date) {
    final String yyyy = date.year.toString().padLeft(4, '0');
    final String mm = date.month.toString().padLeft(2, '0');
    final String dd = date.day.toString().padLeft(2, '0');
    return '$yyyy$mm$dd';
  }

  static String _formatIcsUtcTimestamp(DateTime instant) {
    final DateTime utc = instant.toUtc();
    final String yyyy = utc.year.toString().padLeft(4, '0');
    final String mm = utc.month.toString().padLeft(2, '0');
    final String dd = utc.day.toString().padLeft(2, '0');
    final String hh = utc.hour.toString().padLeft(2, '0');
    final String min = utc.minute.toString().padLeft(2, '0');
    final String ss = utc.second.toString().padLeft(2, '0');
    return '$yyyy$mm${dd}T$hh$min${ss}Z';
  }

  static String _sanitizeUidSegment(String raw) {
    final String cleaned = raw.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return cleaned.isEmpty ? 'item' : cleaned;
  }

  static DateTime? _parseStrictUtcDate(Object? raw) {
    if (raw is! String) return null;
    return tryParseStrictIso8601Utc(raw);
  }

  static String? _readReqString(
    Map<String, dynamic> map,
    String key,
    String prefix,
    void Function(String field, String message, String code) addError,
  ) {
    if (!map.containsKey(key)) return null;
    final Object? value = map[key];
    if (value is String) return value;
    addError('$prefix$key', 'El campo "$key" debe ser texto.', 'invalid_type');
    return null;
  }

  static String? _readOptString(
    Map<String, dynamic> map,
    String key,
    String prefix,
    void Function(String field, String message, String code) addError,
  ) {
    if (!map.containsKey(key) || map[key] == null) return '';
    final Object? value = map[key];
    if (value is String) return value;
    addError('$prefix$key', 'El campo "$key" debe ser texto.', 'invalid_type');
    return null;
  }

  static ({bool ok, String? value}) _readNullableString(
    Map<String, dynamic> map,
    String key,
    String prefix,
    void Function(String field, String message, String code) addError,
  ) {
    if (!map.containsKey(key) || map[key] == null) {
      return (ok: true, value: null);
    }
    final Object? value = map[key];
    if (value is String) return (ok: true, value: value);
    addError(
      '$prefix$key',
      'El campo "$key" debe ser texto o null.',
      'invalid_type',
    );
    return (ok: false, value: null);
  }

  static int? _readReqInt(
    Map<String, dynamic> map,
    String key,
    String prefix,
    void Function(String field, String message, String code) addError,
  ) {
    if (!map.containsKey(key)) return null;
    final Object? value = map[key];
    if (value is int) return value;
    addError(
      '$prefix$key',
      'El campo "$key" debe ser un número entero.',
      'invalid_type',
    );
    return null;
  }

  static ({bool ok, int? value}) _readNullableInt(
    Map<String, dynamic> map,
    String key,
    String prefix,
    void Function(String field, String message, String code) addError,
  ) {
    if (!map.containsKey(key) || map[key] == null) {
      return (ok: true, value: null);
    }
    final Object? value = map[key];
    if (value is int) return (ok: true, value: value);
    addError(
      '$prefix$key',
      'El campo "$key" debe ser un número entero o null.',
      'invalid_type',
    );
    return (ok: false, value: null);
  }

  static double? _readReqDouble(
    Map<String, dynamic> map,
    String key,
    String prefix,
    void Function(String field, String message, String code) addError,
  ) {
    if (!map.containsKey(key)) return null;
    final Object? value = map[key];
    if (value is num) return value.toDouble();
    addError('$prefix$key', 'El campo "$key" debe ser numérico.', 'invalid_type');
    return null;
  }

  static bool? _readReqBool(
    Map<String, dynamic> map,
    String key,
    String prefix,
    void Function(String field, String message, String code) addError,
  ) {
    if (!map.containsKey(key)) return null;
    final Object? value = map[key];
    if (value is bool) return value;
    addError(
      '$prefix$key',
      'El campo "$key" debe ser booleano (true/false).',
      'invalid_type',
    );
    return null;
  }

  static DateTime? _readReqDate(
    Map<String, dynamic> map,
    String key,
    String prefix,
    void Function(String field, String message, String code) addError,
  ) {
    if (!map.containsKey(key)) return null;
    final DateTime? parsed = _parseStrictUtcDate(map[key]);
    if (parsed != null) return parsed;
    addError(
      '$prefix$key',
      'El campo "$key" debe ser una fecha ISO-8601 válida.',
      'invalid_type',
    );
    return null;
  }

  static ({bool ok, DateTime? value}) _readNullableDate(
    Map<String, dynamic> map,
    String key,
    String prefix,
    void Function(String field, String message, String code) addError,
  ) {
    if (!map.containsKey(key) || map[key] == null) {
      return (ok: true, value: null);
    }
    final DateTime? parsed = _parseStrictUtcDate(map[key]);
    if (parsed != null) return (ok: true, value: parsed);
    addError(
      '$prefix$key',
      'El campo "$key" debe ser una fecha ISO-8601 válida o null.',
      'invalid_type',
    );
    return (ok: false, value: null);
  }
}
