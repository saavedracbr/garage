/// Domain enumerations for Garage — Kia Rio 2012 vehicle maintenance lifecycle.
///
/// Pure Dart (zero Flutter or Firebase imports). Wire values match
/// `AppConstants`, `firebase-blueprint.json`, and `firestore.rules` 1:1.
library;

/// Category of a maintenance plan rule or recorded service.
enum MaintenanceCategory {
  engine('engine', 'Motor'),
  lpg('lpg', 'Sistema GLP'),
  transmission('transmission', 'Transmisión'),
  brakes('brakes', 'Frenos'),
  cooling('cooling', 'Refrigeración'),
  tiresSuspension('tires_suspension', 'Llantas y Suspensión'),
  electrical('electrical', 'Eléctrico / Batería'),
  cabinAc('cabin_ac', 'Cabina y A/C'),
  legal('legal', 'Documentos Legales'),
  other('other', 'Otros');

  const MaintenanceCategory(this.wireValue, this.labelEs);

  /// Stable serialization value used in Firestore and JSON backups.
  final String wireValue;

  /// Spanish (Perú) display label.
  final String labelEs;

  /// Returns the canonical wire representation.
  String toWire() => wireValue;

  /// Parses [value] into a [MaintenanceCategory] or throws [FormatException].
  static MaintenanceCategory fromWire(String value) {
    final MaintenanceCategory? parsed = tryFromWire(value);
    if (parsed == null) {
      throw FormatException('Valor inválido para MaintenanceCategory: "$value"');
    }
    return parsed;
  }

  /// Parses [value] into a [MaintenanceCategory], or returns `null` if unknown.
  static MaintenanceCategory? tryFromWire(String? value) {
    if (value == null) return null;
    for (final MaintenanceCategory item in values) {
      if (item.wireValue == value) return item;
    }
    return null;
  }
}

/// Action performed for a maintenance plan rule.
enum MaintenanceActionType {
  replace('replace', 'Cambio / Reemplazo'),
  inspect('inspect', 'Inspección'),
  service('service', 'Servicio / Calibración'),
  legal('legal', 'Trámite / Renovación');

  const MaintenanceActionType(this.wireValue, this.labelEs);

  /// Stable serialization value used in Firestore and JSON backups.
  final String wireValue;

  /// Spanish (Perú) display label.
  final String labelEs;

  /// Returns the canonical wire representation.
  String toWire() => wireValue;

  /// Parses [value] into a [MaintenanceActionType] or throws [FormatException].
  static MaintenanceActionType fromWire(String value) {
    final MaintenanceActionType? parsed = tryFromWire(value);
    if (parsed == null) {
      throw FormatException(
        'Valor inválido para MaintenanceActionType: "$value"',
      );
    }
    return parsed;
  }

  /// Parses [value] into a [MaintenanceActionType], or returns `null` if unknown.
  static MaintenanceActionType? tryFromWire(String? value) {
    if (value == null) return null;
    for (final MaintenanceActionType item in values) {
      if (item.wireValue == value) return item;
    }
    return null;
  }
}

/// Mechanical or legal criticality of a maintenance plan item.
enum Criticality {
  high('high', 'Alta', 0),
  medium('medium', 'Media', 1),
  low('low', 'Baja', 2);

  const Criticality(this.wireValue, this.labelEs, this.sortRank);

  /// Stable serialization value used in Firestore and JSON backups.
  final String wireValue;

  /// Spanish (Perú) display label.
  final String labelEs;

  /// Deterministic priority rank (`0` = highest priority).
  final int sortRank;

  /// Returns the canonical wire representation.
  String toWire() => wireValue;

  /// Parses [value] into a [Criticality] or throws [FormatException].
  static Criticality fromWire(String value) {
    final Criticality? parsed = tryFromWire(value);
    if (parsed == null) {
      throw FormatException('Valor inválido para Criticality: "$value"');
    }
    return parsed;
  }

  /// Parses [value] into a [Criticality], or returns `null` if unknown.
  static Criticality? tryFromWire(String? value) {
    if (value == null) return null;
    for (final Criticality item in values) {
      if (item.wireValue == value) return item;
    }
    return null;
  }
}

/// Classification of a logged maintenance record.
enum MaintenanceRecordType {
  preventive('preventive', 'Preventivo'),
  corrective('corrective', 'Correctivo'),
  inspection('inspection', 'Inspección'),
  legal('legal', 'Legal / Trámite');

  const MaintenanceRecordType(this.wireValue, this.labelEs);

  /// Stable serialization value used in Firestore and JSON backups.
  final String wireValue;

  /// Spanish (Perú) display label.
  final String labelEs;

  /// Returns the canonical wire representation.
  String toWire() => wireValue;

  /// Parses [value] into a [MaintenanceRecordType] or throws [FormatException].
  static MaintenanceRecordType fromWire(String value) {
    final MaintenanceRecordType? parsed = tryFromWire(value);
    if (parsed == null) {
      throw FormatException(
        'Valor inválido para MaintenanceRecordType: "$value"',
      );
    }
    return parsed;
  }

  /// Parses [value] into a [MaintenanceRecordType], or returns `null` if unknown.
  static MaintenanceRecordType? tryFromWire(String? value) {
    if (value == null) return null;
    for (final MaintenanceRecordType item in values) {
      if (item.wireValue == value) return item;
    }
    return null;
  }
}

/// Source of an odometer log entry.
enum OdometerLogSource {
  manual('manual', 'Actualización manual'),
  maintenance('maintenance', 'Mantenimiento'),
  fuel('fuel', 'Tanqueada'),
  onboarding('onboarding', 'Línea base'),
  import('import', 'Importación');

  const OdometerLogSource(this.wireValue, this.labelEs);

  /// Stable serialization value used in Firestore and JSON backups.
  final String wireValue;

  /// Spanish (Perú) display label.
  final String labelEs;

  /// Returns the canonical wire representation.
  String toWire() => wireValue;

  /// Parses [value] into an [OdometerLogSource] or throws [FormatException].
  static OdometerLogSource fromWire(String value) {
    final OdometerLogSource? parsed = tryFromWire(value);
    if (parsed == null) {
      throw FormatException('Valor inválido para OdometerLogSource: "$value"');
    }
    return parsed;
  }

  /// Parses [value] into an [OdometerLogSource], or returns `null` if unknown.
  static OdometerLogSource? tryFromWire(String? value) {
    if (value == null) return null;
    for (final OdometerLogSource item in values) {
      if (item.wireValue == value) return item;
    }
    return null;
  }
}

/// Computed urgency status for a maintenance plan item.
enum MaintenanceStatus {
  overdue('overdue', 'Vencido', 0, 3),
  dueSoon('due_soon', 'Próximo', 1, 2),
  uninitialized('uninitialized', 'Sin registro', 2, 0),
  ok('ok', 'Al día', 3, 1),
  inactive('inactive', 'Inactivo', 4, -1);

  const MaintenanceStatus(
    this.wireValue,
    this.labelEs,
    this.sortRank,
    this.severityRank,
  );

  /// Stable wire representation.
  final String wireValue;

  /// Spanish (Perú) display label.
  final String labelEs;

  /// Deterministic UI display order (`0` = first).
  final int sortRank;

  /// Dual-trigger max-severity rank (`overdue > dueSoon > ok > uninitialized > inactive`).
  final int severityRank;

  /// Returns the canonical wire representation.
  String toWire() => wireValue;

  /// Parses [value] into a [MaintenanceStatus] or throws [FormatException].
  static MaintenanceStatus fromWire(String value) {
    final MaintenanceStatus? parsed = tryFromWire(value);
    if (parsed == null) {
      throw FormatException('Valor inválido para MaintenanceStatus: "$value"');
    }
    return parsed;
  }

  /// Parses [value] into a [MaintenanceStatus], or returns `null` if unknown.
  static MaintenanceStatus? tryFromWire(String? value) {
    if (value == null) return null;
    for (final MaintenanceStatus item in values) {
      if (item.wireValue == value) return item;
    }
    return null;
  }
}

/// Dominant trigger that determined an evaluated plan item's status.
enum DominantTrigger {
  km('km', 'Kilometraje'),
  time('time', 'Tiempo'),
  both('both', 'Kilometraje y tiempo'),
  none('none', 'Sin base');

  const DominantTrigger(this.wireValue, this.labelEs);

  /// Stable wire representation.
  final String wireValue;

  /// Spanish (Perú) display label.
  final String labelEs;

  /// Returns the canonical wire representation.
  String toWire() => wireValue;

  /// Parses [value] into a [DominantTrigger] or throws [FormatException].
  static DominantTrigger fromWire(String value) {
    final DominantTrigger? parsed = tryFromWire(value);
    if (parsed == null) {
      throw FormatException('Valor inválido para DominantTrigger: "$value"');
    }
    return parsed;
  }

  /// Parses [value] into a [DominantTrigger], or returns `null` if unknown.
  static DominantTrigger? tryFromWire(String? value) {
    if (value == null) return null;
    for (final DominantTrigger item in values) {
      if (item.wireValue == value) return item;
    }
    return null;
  }
}

/// User theme preference persisted under `users/{uid}`.
enum AppThemePreference {
  system('system', 'Automático (sistema)'),
  light('light', 'Claro'),
  dark('dark', 'Oscuro');

  const AppThemePreference(this.wireValue, this.labelEs);

  /// Stable serialization value used in Firestore and JSON backups.
  final String wireValue;

  /// Spanish (Perú) display label.
  final String labelEs;

  /// Returns the canonical wire representation.
  String toWire() => wireValue;

  /// Parses [value] into an [AppThemePreference] or throws [FormatException].
  static AppThemePreference fromWire(String value) {
    final AppThemePreference? parsed = tryFromWire(value);
    if (parsed == null) {
      throw FormatException('Valor inválido para AppThemePreference: "$value"');
    }
    return parsed;
  }

  /// Parses [value] into an [AppThemePreference], or returns `null` if unknown.
  static AppThemePreference? tryFromWire(String? value) {
    if (value == null) return null;
    for (final AppThemePreference item in values) {
      if (item.wireValue == value) return item;
    }
    return null;
  }
}

/// Fuel type for bi-combustible GLP/Gasolina fill-ups.
enum FuelKind {
  glp('glp', 'GLP'),
  gasoline('gasoline', 'Gasolina');

  const FuelKind(this.wireValue, this.labelEs);

  final String wireValue;
  final String labelEs;

  String toWire() => wireValue;

  static FuelKind fromWire(String value) {
    final FuelKind? parsed = tryFromWire(value);
    if (parsed == null) {
      throw FormatException('Valor inválido para FuelKind: "$value"');
    }
    return parsed;
  }

  static FuelKind? tryFromWire(String? value) {
    if (value == null) return null;
    for (final FuelKind item in values) {
      if (item.wireValue == value) return item;
    }
    return null;
  }
}

/// Original volume unit selected by the user when logging a fill-up.
enum FuelVolumeUnit {
  gallons('gal', 'Galones', 'gal'),
  liters('l', 'Litros', 'L');

  const FuelVolumeUnit(this.wireValue, this.labelEs, this.shortLabel);

  final String wireValue;
  final String labelEs;
  final String shortLabel;

  String toWire() => wireValue;

  static FuelVolumeUnit fromWire(String value) {
    final FuelVolumeUnit? parsed = tryFromWire(value);
    if (parsed == null) {
      throw FormatException('Valor inválido para FuelVolumeUnit: "$value"');
    }
    return parsed;
  }

  static FuelVolumeUnit? tryFromWire(String? value) {
    if (value == null) return null;
    for (final FuelVolumeUnit item in values) {
      if (item.wireValue == value) return item;
    }
    return null;
  }
}

/// Status of a pending symptom or check item ("Por revisar").
enum CheckItemStatus {
  open('open', 'Pendiente'),
  resolved('resolved', 'Resuelto');

  const CheckItemStatus(this.wireValue, this.labelEs);

  final String wireValue;
  final String labelEs;

  String toWire() => wireValue;

  static CheckItemStatus fromWire(String value) {
    final CheckItemStatus? parsed = tryFromWire(value);
    if (parsed == null) {
      throw FormatException('Valor inválido para CheckItemStatus: "$value"');
    }
    return parsed;
  }

  static CheckItemStatus? tryFromWire(String? value) {
    if (value == null) return null;
    for (final CheckItemStatus item in values) {
      if (item.wireValue == value) return item;
    }
    return null;
  }
}

final RegExp _strictIso8601Regex = RegExp(
  r'^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.(\d{1,9}))?)?([Zz]|([+-])(\d{2}):?(\d{2}))?)?$',
);

/// Strictly parses an ISO-8601 date/timestamp string into a UTC [DateTime],
/// returning `null` on empty strings, leading/trailing whitespace or newlines,
/// malformed syntax, non-existent calendar dates (zero rollover), out-of-range
/// clock/offset fields, or UTC years outside `0001..9999` (Cloud Firestore
/// `Timestamp` limits).
///
/// Date-only (`YYYY-MM-DD`) and timezone-less date-time strings are normalized
/// deterministically to UTC so results never depend on the host timezone.
DateTime? tryParseStrictIso8601Utc(String raw) {
  if (raw.isEmpty) return null;

  final RegExpMatch? match = _strictIso8601Regex.firstMatch(raw);
  if (match == null) return null;

  final int year = int.parse(match.group(1)!);
  final int month = int.parse(match.group(2)!);
  final int day = int.parse(match.group(3)!);

  if (year < 1 || year > 9999 || month < 1 || month > 12) {
    return null;
  }

  final int maxDay = DateTime.utc(year, month + 1, 0).day;
  if (day < 1 || day > maxDay) {
    return null;
  }

  final String? hourGroup = match.group(4);
  final String? minGroup = match.group(5);
  final String? secGroup = match.group(6);
  final String? fracGroup = match.group(7);
  final String? tzGroup = match.group(8);
  final String? offsetHourGroup = match.group(10);
  final String? offsetMinGroup = match.group(11);

  if (hourGroup != null) {
    final int hour = int.parse(hourGroup);
    final int minute = int.parse(minGroup!);
    final int second = secGroup != null ? int.parse(secGroup) : 0;
    if (hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59 ||
        second < 0 ||
        second > 59) {
      return null;
    }
  }

  if (offsetHourGroup != null) {
    final int offsetHour = int.parse(offsetHourGroup);
    final int offsetMin = int.parse(offsetMinGroup!);
    if (offsetHour < 0 ||
        offsetHour > 23 ||
        offsetMin < 0 ||
        offsetMin > 59) {
      return null;
    }
  }

  final String secStr = secGroup ?? '00';
  final String fracStr = fracGroup == null
      ? ''
      : '.${fracGroup.length > 6 ? fracGroup.substring(0, 6) : fracGroup}';
  final String tzStr = tzGroup == null
      ? 'Z'
      : (tzGroup == 'z' ? 'Z' : tzGroup);
  final String normalized =
      '${match.group(1)}-${match.group(2)}-${match.group(3)}'
      'T${hourGroup ?? '00'}:${minGroup ?? '00'}:$secStr$fracStr$tzStr';

  final DateTime? utc = DateTime.tryParse(normalized)?.toUtc();
  if (utc == null || utc.year < 1 || utc.year > 9999) {
    return null;
  }
  return utc;
}

/// Strictly parses an ISO-8601 date/timestamp string into a UTC [DateTime] or
/// throws a [FormatException] with a clear Spanish message referencing
/// [fieldName].
DateTime parseStrictIso8601Utc(String raw, {String fieldName = 'date'}) {
  final DateTime? parsed = tryParseStrictIso8601Utc(raw);
  if (parsed == null) {
    throw FormatException(
      'Campo "$fieldName" inválido (se esperaba fecha ISO-8601 válida entre los años 0001 y 9999).',
    );
  }
  return parsed;
}
