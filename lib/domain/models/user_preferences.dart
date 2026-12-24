import 'package:garage/config/app_constants.dart';
import 'package:garage/domain/models/enums.dart';

/// User-level preferences persisted at `users/{uid}` in Cloud Firestore.
///
/// Immutable value object with UTC-normalized JSON serialization and equality.
class UserPreferences {
  /// Exact keys allowed in Firestore `users/{uid}` documents (`hasAll`/`hasOnly`).
  static const Set<String> firestoreFields = <String>{
    'uid',
    'currency',
    'distanceUnit',
    'kmThreshold',
    'daysThreshold',
    'odometerReminderDays',
    'defaultKmPerDay',
    'themeMode',
    'notificationsEnabled',
    'onboardingCompleted',
    'createdAt',
    'updatedAt',
  };

  /// Owner Firebase Auth UID (immutable once created).
  final String uid;

  /// ISO 4217 currency code (`PEN` or `USD`).
  final String currency;

  /// Distance unit (`km` or `mi`).
  final String distanceUnit;

  /// Warning threshold in km before a maintenance item becomes `dueSoon`.
  final int kmThreshold;

  /// Warning threshold in calendar days before an item becomes `dueSoon`.
  final int daysThreshold;

  /// Biweekly odometer update reminder interval in days (`0` disables it).
  final int odometerReminderDays;

  /// Fallback daily usage rate (`km/día`) when odometer logs are insufficient.
  final double defaultKmPerDay;

  /// Adaptive theme mode preference (`system`, `light`, `dark`).
  final AppThemePreference themeMode;

  /// Whether local Android notifications are enabled.
  final bool notificationsEnabled;

  /// Whether the baseline onboarding wizard has been completed.
  final bool onboardingCompleted;

  /// Creation timestamp (immutable once created).
  final DateTime createdAt;

  /// Last update timestamp.
  final DateTime updatedAt;

  /// Creates an immutable [UserPreferences] instance.
  const UserPreferences({
    required this.uid,
    this.currency = AppConstants.defaultCurrency,
    this.distanceUnit = AppConstants.defaultDistanceUnit,
    this.kmThreshold = AppConstants.defaultKmThreshold,
    this.daysThreshold = AppConstants.defaultDaysThreshold,
    this.odometerReminderDays = AppConstants.defaultOdometerReminderDays,
    this.defaultKmPerDay = AppConstants.defaultKmPerDay,
    this.themeMode = AppThemePreference.system,
    this.notificationsEnabled = AppConstants.defaultNotificationsEnabled,
    this.onboardingCompleted = AppConstants.defaultOnboardingCompleted,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Creates a [UserPreferences] instance initialized with Peru defaults.
  factory UserPreferences.defaults({
    required String uid,
    required DateTime now,
    bool onboardingCompleted = AppConstants.defaultOnboardingCompleted,
  }) {
    final DateTime utcNow = now.toUtc();
    return UserPreferences(
      uid: uid,
      onboardingCompleted: onboardingCompleted,
      createdAt: utcNow,
      updatedAt: utcNow,
    );
  }

  /// Display currency symbol (`S/` for `PEN`, `$` for `USD`).
  String get currencySymbol => AppConstants.currencySymbolFor(currency);

  /// Returns a copy with selectively updated fields.
  UserPreferences copyWith({
    String? uid,
    String? currency,
    String? distanceUnit,
    int? kmThreshold,
    int? daysThreshold,
    int? odometerReminderDays,
    double? defaultKmPerDay,
    AppThemePreference? themeMode,
    bool? notificationsEnabled,
    bool? onboardingCompleted,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return UserPreferences(
      uid: uid ?? this.uid,
      currency: currency ?? this.currency,
      distanceUnit: distanceUnit ?? this.distanceUnit,
      kmThreshold: kmThreshold ?? this.kmThreshold,
      daysThreshold: daysThreshold ?? this.daysThreshold,
      odometerReminderDays: odometerReminderDays ?? this.odometerReminderDays,
      defaultKmPerDay: defaultKmPerDay ?? this.defaultKmPerDay,
      themeMode: themeMode ?? this.themeMode,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Serializes to JSON using ISO-8601 UTC timestamps.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'uid': uid,
      'currency': currency,
      'distanceUnit': distanceUnit,
      'kmThreshold': kmThreshold,
      'daysThreshold': daysThreshold,
      'odometerReminderDays': odometerReminderDays,
      'defaultKmPerDay': defaultKmPerDay,
      'themeMode': themeMode.toWire(),
      'notificationsEnabled': notificationsEnabled,
      'onboardingCompleted': onboardingCompleted,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  /// Deserializes from JSON, throwing [FormatException] on missing/invalid types.
  factory UserPreferences.fromJson(Map<String, dynamic> json) {
    return UserPreferences(
      uid: _requireString(json, 'uid'),
      currency: _requireString(json, 'currency'),
      distanceUnit: _requireString(json, 'distanceUnit'),
      kmThreshold: _requireInt(json, 'kmThreshold'),
      daysThreshold: _requireInt(json, 'daysThreshold'),
      odometerReminderDays: _requireInt(json, 'odometerReminderDays'),
      defaultKmPerDay: _requireDouble(json, 'defaultKmPerDay'),
      themeMode: AppThemePreference.fromWire(_requireString(json, 'themeMode')),
      notificationsEnabled: _requireBool(json, 'notificationsEnabled'),
      onboardingCompleted: _requireBool(json, 'onboardingCompleted'),
      createdAt: _requireUtcDateTime(json, 'createdAt'),
      updatedAt: _requireUtcDateTime(json, 'updatedAt'),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is UserPreferences &&
        other.uid == uid &&
        other.currency == currency &&
        other.distanceUnit == distanceUnit &&
        other.kmThreshold == kmThreshold &&
        other.daysThreshold == daysThreshold &&
        other.odometerReminderDays == odometerReminderDays &&
        other.defaultKmPerDay == defaultKmPerDay &&
        other.themeMode == themeMode &&
        other.notificationsEnabled == notificationsEnabled &&
        other.onboardingCompleted == onboardingCompleted &&
        other.createdAt.toUtc() == createdAt.toUtc() &&
        other.updatedAt.toUtc() == updatedAt.toUtc();
  }

  @override
  int get hashCode => Object.hash(
    uid,
    currency,
    distanceUnit,
    kmThreshold,
    daysThreshold,
    odometerReminderDays,
    defaultKmPerDay,
    themeMode,
    notificationsEnabled,
    onboardingCompleted,
    createdAt.toUtc(),
    updatedAt.toUtc(),
  );

  @override
  String toString() =>
      'UserPreferences(uid: $uid, currency: $currency, distanceUnit: $distanceUnit, '
      'kmThreshold: $kmThreshold, daysThreshold: $daysThreshold, '
      'odometerReminderDays: $odometerReminderDays, defaultKmPerDay: $defaultKmPerDay, '
      'themeMode: ${themeMode.wireValue}, notificationsEnabled: $notificationsEnabled, '
      'onboardingCompleted: $onboardingCompleted)';
}

String _requireString(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value is String) return value;
  throw FormatException('Campo "$key" inválido o faltante (se esperaba texto).');
}

int _requireInt(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value is int) return value;
  throw FormatException('Campo "$key" inválido o faltante (se esperaba entero).');
}

double _requireDouble(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value is num) return value.toDouble();
  throw FormatException('Campo "$key" inválido o faltante (se esperaba número).');
}

bool _requireBool(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value is bool) return value;
  throw FormatException('Campo "$key" inválido o faltante (se esperaba booleano).');
}

DateTime _requireUtcDateTime(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value is String) {
    return parseStrictIso8601Utc(value, fieldName: key);
  }
  throw FormatException(
    'Campo "$key" inválido o faltante (se esperaba fecha ISO-8601).',
  );
}
