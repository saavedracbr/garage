/// Application-wide non-PII constants, palette tokens, default preferences,
/// Firestore identifiers, and schema validation bounds shared across all layers.
///
/// Strictly Pure Dart (zero Flutter or Firebase imports) so `lib/domain/`
/// and pure unit tests can import this file without breaking acyclic layering.
///
/// PRIVACY: NEVER store personal identifiers (real license plate, VIN,
/// engine serial, vehicle registration numbers, personal email, or keystores) here.
abstract final class AppConstants {
  // ---------------------------------------------------------------------------
  // App Identity & Cloud Identifiers (Zero PII)
  // ---------------------------------------------------------------------------
  static const String appName = 'Garage';
  static const String appShortTitle = 'Mi Garage';
  static const String appTitle = 'Mi Garage — Kia Rio 2012';
  static const String androidPackageName = 'com.saavedracbr.garage';
  static const String webDomain = 'garage.saavedracbr.com';
  static const String calendarUidDomain = 'garage.saavedracbr.com';
  static const String backupAppIdentifier = 'garage-saavedracbr';
  static const int backupSchemaVersion = 1;

  /// Named Cloud Firestore Enterprise database ID (NEVER use `(default)`).
  static const String firestoreDatabaseId = 'garage-db';

  /// Firestore collection names (exact match to firebase-blueprint.json & firestore.rules).
  static const String usersCollection = 'users';
  static const String vehiclesCollection = 'vehicles';
  static const String maintenancePlanCollection = 'maintenancePlan';
  static const String maintenanceRecordsCollection = 'maintenanceRecords';
  static const String odometerLogsCollection = 'odometerLogs';

  static const String defaultVehicleDocId = 'primary';
  static const String previewUserUid = 'preview';

  // ---------------------------------------------------------------------------
  // Locale & Timezone (Lima, Perú)
  // ---------------------------------------------------------------------------
  static const String timezoneId = 'America/Lima';
  static const int timezoneUtcOffsetHours = -5;
  static const String localeCode = 'es_PE';
  static const String languageCode = 'es';
  static const String countryCode = 'PE';

  // ---------------------------------------------------------------------------
  // Rojo Señal Brand & Semantic Status Palette (Pure Dart ARGB 32-bit hex)
  // Consume in lib/ui/theme/app_theme.dart via `Color(AppConstants.xxxHex)`.
  // ---------------------------------------------------------------------------
  static const int rojoSenalLightHex = 0xFFC62828;
  static const int rojoSenalDarkHex = 0xFFEF5350;
  static const int onPrimaryLightHex = 0xFFFFFFFF;
  static const int onPrimaryDarkHex = 0xFF1A0000;
  static const int lightSurfaceHex = 0xFFFAFAFA;
  static const int darkSurfaceHex = 0xFF121212;
  static const int darkCardSurfaceHex = 0xFF1E1E1E;

  static const int statusOverdueLightHex = 0xFFB71C1C;
  static const int statusOverdueDarkHex = 0xFFEF5350;
  static const int statusDueSoonLightHex = 0xFFE65100;
  static const int statusDueSoonDarkHex = 0xFFFFB74D;
  static const int statusOkLightHex = 0xFF2E7D32;
  static const int statusOkDarkHex = 0xFF66BB6A;
  static const int statusUninitializedLightHex = 0xFF546E7A;
  static const int statusUninitializedDarkHex = 0xFF90A4AE;

  // ---------------------------------------------------------------------------
  // Default Preferences & Lifecycle Engine Parameters
  // ---------------------------------------------------------------------------
  static const String defaultCurrency = 'PEN';
  static const String defaultCurrencySymbol = 'S/';
  static const String usdCurrency = 'USD';
  static const String usdCurrencySymbol = r'$';
  static const String defaultDistanceUnit = 'km';
  static const String milesDistanceUnit = 'mi';

  static const int defaultKmThreshold = 1000;
  static const int defaultDaysThreshold = 30;
  static const int defaultOdometerReminderDays = 14;
  static const double defaultKmPerDay = 35.0;
  static const String defaultThemeMode = 'system';
  static const bool defaultNotificationsEnabled = true;
  static const bool defaultOnboardingCompleted = false;

  static const int defaultRollingWindowDays = 180;
  static const int defaultBaselineOdometerKm = 116000;
  static const int milestoneTargetKm = 120000;
  static const int milestoneAdvanceCutoffKm = 125000;
  static const int milestoneStepKm = 20000;
  static const int milestoneBaseStartKm = 100000;
  static const int maxProjectedDaysClamp = 3650;

  // ---------------------------------------------------------------------------
  // Non-PII Default Vehicle Profile (Kia Rio UB 2012 1.4 G4FA AT GLP)
  // plate, vin, and engineSerial MUST ALWAYS default to '' (empty string).
  // ---------------------------------------------------------------------------
  static const String defaultVehicleMake = 'Kia';
  static const String defaultVehicleModel = 'Rio Hatchback';
  static const String defaultVehicleTrim = '1.4 HB AT (UB)';
  static const int defaultVehicleYearFabrication = 2011;
  static const int defaultVehicleYearModel = 2012;
  static const String defaultVehicleColor = 'Rojo Señal';
  static const String defaultVehicleFuelType = 'Bi-combustible GLP';
  static const String defaultVehicleEngineCode = 'Gamma 1.4L MPI G4FA';
  static const String defaultVehicleTransmission = 'Automática 4AT (A4CF1)';

  // ---------------------------------------------------------------------------
  // Validation & Schema Bounds (Mirrored 1:1 in domain_validators.dart,
  // firebase-blueprint.json, and firestore.rules)
  // ---------------------------------------------------------------------------
  // Document IDs & UID
  static const int minIdLength = 1;
  static const int maxDocIdLength = 64;
  static const int maxUidLength = 128;
  static const String docIdPattern = r'^[a-zA-Z0-9_-]+$';

  // UserPreferences (users/{uid})
  static const List<String> supportedCurrencies = <String>['PEN', 'USD'];
  static const int currencyCodeLength = 3;
  static const List<String> supportedDistanceUnits = <String>['km', 'mi'];
  static const int distanceUnitLength = 2;
  static const List<String> supportedThemeModes = <String>[
    'system',
    'light',
    'dark',
  ];
  static const int minKmThreshold = 100;
  static const int maxKmThreshold = 20000;
  static const int minDaysThreshold = 1;
  static const int maxDaysThreshold = 365;
  static const int minOdometerReminderDays = 0;
  static const int maxOdometerReminderDays = 90;
  static const double minAvgKmPerDay = 1.0;
  static const double maxAvgKmPerDay = 500.0;

  // Vehicle (users/{uid}/vehicles/{vehicleId})
  static const int minVehicleYear = 1950;
  static const int maxVehicleYear = 2100;
  static const int minOdometerKm = 0;
  static const int maxOdometerKm = 2000000;
  static const int minVehicleMakeLength = 1;
  static const int maxVehicleMakeLength = 60;
  static const int minVehicleModelLength = 1;
  static const int maxVehicleModelLength = 80;
  static const int maxVehicleTrimLength = 80;
  static const int maxVehicleColorLength = 50;
  static const int minVehicleFuelTypeLength = 1;
  static const int maxVehicleFuelTypeLength = 60;
  static const int maxVehicleEngineCodeLength = 60;
  static const int maxVehicleTransmissionLength = 60;
  static const int maxPlateLength = 20;
  static const int maxVinLength = 30;
  static const int maxEngineSerialLength = 40;

  // MaintenancePlanItem (maintenancePlan/{itemId})
  static const int minPlanNameLength = 1;
  static const int maxPlanNameLength = 120;
  static const int maxTemplateKeyLength = 64;
  static const int maxSpecNoteLength = 600;
  static const int minIntervalKm = 500;
  static const int maxIntervalKm = 500000;
  static const int minIntervalMonths = 1;
  static const int maxIntervalMonths = 240;
  static const int minSortOrder = 0;
  static const int maxSortOrder = 1000;
  static const List<String> maintenanceCategories = <String>[
    'engine',
    'lpg',
    'transmission',
    'brakes',
    'cooling',
    'tires_suspension',
    'electrical',
    'cabin_ac',
    'legal',
    'other',
  ];
  static const List<String> maintenanceActionTypes = <String>[
    'replace',
    'inspect',
    'service',
    'legal',
  ];
  static const List<String> criticalities = <String>[
    'high',
    'medium',
    'low',
  ];

  // MaintenanceRecord & MaintenancePart (maintenanceRecords/{recordId})
  static const int minRecordTitleLength = 1;
  static const int maxRecordTitleLength = 140;
  static const int maxWorkshopLength = 120;
  static const int maxRecordNotesLength = 2000;
  static const double minCost = 0.0;
  static const double maxLaborCost = 1000000.0;
  static const double maxPartsCost = 1000000.0;
  static const double maxTotalCost = 2000000.0;
  static const int maxPartsPerRecord = 50;
  static const int maxLinkedPlanItemsPerRecord = 30;
  static const List<String> maintenanceRecordTypes = <String>[
    'preventive',
    'corrective',
    'inspection',
    'legal',
  ];

  static const int minPartNameLength = 1;
  static const int maxPartNameLength = 120;
  static const int maxPartBrandLength = 80;
  static const int maxPartNumberLength = 60;
  static const double minPartQuantity = 0.01;
  static const double maxPartQuantity = 1000.0;
  static const double maxPartUnitCost = 1000000.0;
  static const double maxPartSubtotal = 1000000.0;

  // OdometerLog (odometerLogs/{logId})
  static const List<String> odometerLogSources = <String>[
    'manual',
    'maintenance',
    'onboarding',
    'import',
  ];

  // ---------------------------------------------------------------------------
  // Android Local Notification Channels & Deterministic IDs
  // ---------------------------------------------------------------------------
  static const String urgentNotificationChannelId = 'maintenance_urgent';
  static const String reminderNotificationChannelId = 'maintenance_reminders';
  static const int fixedDateNotificationIdBase = 1000;
  static const int projectedKmNotificationIdBase = 2000;
  static const int odometerReminderNotificationId = 9001;
  static const int maintenanceReminderHourLima = 9;
  static const int odometerReminderHourLima = 19;

  /// Resolves display symbol for supported currency codes (`PEN` -> `S/`, `USD` -> `$`).
  static String currencySymbolFor(String currency) {
    return switch (currency) {
      defaultCurrency => defaultCurrencySymbol,
      usdCurrency => usdCurrencySymbol,
      _ => currency,
    };
  }
}
