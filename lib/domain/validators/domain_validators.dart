import 'package:garage/config/app_constants.dart';
import 'package:garage/domain/models/attachment_ref.dart';
import 'package:garage/domain/models/backup_bundle.dart';
import 'package:garage/domain/models/check_item.dart';
import 'package:garage/domain/models/fuel_log.dart';
import 'package:garage/domain/models/maintenance_part.dart';
import 'package:garage/domain/models/maintenance_plan_item.dart';
import 'package:garage/domain/models/maintenance_record.dart';
import 'package:garage/domain/models/odometer_log.dart';
import 'package:garage/domain/models/spare_part_item.dart';
import 'package:garage/domain/models/user_preferences.dart';
import 'package:garage/domain/models/vehicle.dart';
import 'package:garage/domain/models/workshop.dart';

/// Single domain validation violation with Spanish (Perú) user-facing message.
class ValidationError {
  /// Dotted field name (e.g. `'currentOdometerKm'`, `'parts[0].subtotal'`).
  final String field;

  /// Clear Spanish (Perú) error message.
  final String message;

  /// Machine-readable error code.
  final String code;

  /// Creates an immutable [ValidationError].
  const ValidationError({
    required this.field,
    required this.message,
    this.code = 'validation_error',
  });

  /// Converts this error into a [BackupValidationError] with an optional prefix.
  BackupValidationError toBackupError({String fieldPrefix = ''}) =>
      BackupValidationError(
        field: fieldPrefix.isEmpty ? field : '$fieldPrefix$field',
        message: message,
        code: code,
      );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ValidationError &&
        other.field == field &&
        other.message == message &&
        other.code == code;
  }

  @override
  int get hashCode => Object.hash(field, message, code);

  @override
  String toString() =>
      'ValidationError(field: $field, code: $code, message: $message)';
}

/// Immutable result returned by [DomainValidators].
class ValidationResult {
  /// Validation errors found (empty when valid).
  final List<ValidationError> errors;

  /// Creates a valid result with zero errors.
  const ValidationResult.valid() : errors = const <ValidationError>[];

  /// Creates an invalid result wrapping [errors] as an unmodifiable list.
  factory ValidationResult.invalid(List<ValidationError> errors) {
    return ValidationResult._(List<ValidationError>.unmodifiable(errors));
  }

  const ValidationResult._(this.errors);

  /// Creates a valid result if [errors] is empty, or an invalid result otherwise.
  factory ValidationResult.fromErrors(List<ValidationError> errors) =>
      errors.isEmpty
      ? const ValidationResult.valid()
      : ValidationResult.invalid(errors);

  /// Whether validation succeeded with zero errors.
  bool get isValid => errors.isEmpty;

  /// Whether one or more validation errors were found.
  bool get hasErrors => errors.isNotEmpty;

  /// Convenience list of Spanish user-facing error messages.
  List<String> get messages =>
      errors.map((ValidationError e) => e.message).toList(growable: false);

  /// Returns the first error message matching [field], or `null` if none.
  String? errorForField(String field) {
    for (final ValidationError error in errors) {
      if (error.field == field) return error.message;
    }
    return null;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ValidationResult && _listEquals(other.errors, errors);
  }

  @override
  int get hashCode => Object.hashAll(errors);

  @override
  String toString() => isValid
      ? 'ValidationResult.valid()'
      : 'ValidationResult.invalid(errors: ${errors.length})';
}

/// Pure-Dart domain validators mirroring every [AppConstants] and
/// `firestore.rules` length, type, range, uniqueness, and arithmetic invariant.
abstract final class DomainValidators {
  /// Compiled regular expression for Firestore document IDs.
  static final RegExp docIdRegex = RegExp(AppConstants.docIdPattern);

  /// Floating-point tolerance for 2-decimal monetary arithmetic equality.
  static const double costTolerance = 0.001;

  /// Canonical maximum number of plan items accepted in a backup bundle.
  static const int maxBackupPlanItems = 200;

  /// Canonical maximum number of maintenance records accepted in a backup bundle.
  static const int maxBackupRecords = 5000;

  /// Canonical maximum number of odometer logs accepted in a backup bundle.
  static const int maxBackupOdometerLogs = 10000;

  /// Validates a Firestore document ID (`1..64` chars, `[a-zA-Z0-9_-]`,
  /// excluding Cloud Firestore reserved IDs matching `^__.*__$`).
  static bool isValidDocId(String id) {
    if (id.length < AppConstants.minIdLength ||
        id.length > AppConstants.maxDocIdLength ||
        !docIdRegex.hasMatch(id)) {
      return false;
    }
    if (id.startsWith('__') && id.endsWith('__')) {
      return false;
    }
    return true;
  }

  static final RegExp _whitespaceRegex = RegExp(r'\s');
  static final RegExp _asciiControlRegex = RegExp(r'[\x00-\x1F\x7F]');

  /// Validates a Firebase Auth UID (`1..128` chars, no leading/trailing or
  /// embedded whitespace, no ASCII control characters, no `'/'`, and not a
  /// reserved Firestore document ID such as `'.'`, `'..'`, or `'__...__'`).
  static bool isValidUid(String uid) {
    if (uid.length < AppConstants.minIdLength ||
        uid.length > AppConstants.maxUidLength) {
      return false;
    }
    if (uid != uid.trim() ||
        _whitespaceRegex.hasMatch(uid) ||
        _asciiControlRegex.hasMatch(uid)) {
      return false;
    }
    if (uid.contains('/') || uid == '.' || uid == '..') {
      return false;
    }
    if (uid.startsWith('__') && uid.endsWith('__')) {
      return false;
    }
    return true;
  }

  /// Returns `true` iff [value] is finite and within `[min, max]` inclusive.
  static bool isFiniteInRange(double value, double min, double max) {
    return value.isFinite && value >= min && value <= max;
  }

  /// Mirrors Firestore `hasAll` + `hasOnly` key checks for strict raw JSON maps.
  static ValidationResult validateMapKeys(
    Map<String, dynamic> map, {
    required Set<String> requiredKeys,
    required Set<String> allowedKeys,
    String fieldPrefix = '',
  }) {
    final List<ValidationError> errors = <ValidationError>[];
    for (final String key in requiredKeys) {
      if (!map.containsKey(key)) {
        errors.add(
          ValidationError(
            field: '$fieldPrefix$key',
            message: 'Falta el campo requerido "$key".',
            code: 'missing_field',
          ),
        );
      }
    }
    for (final String key in map.keys) {
      if (!allowedKeys.contains(key)) {
        errors.add(
          ValidationError(
            field: '$fieldPrefix$key',
            message: 'Campo no permitido "$key".',
            code: 'unknown_field',
          ),
        );
      }
    }
    return ValidationResult.fromErrors(errors);
  }

  /// Validates [UserPreferences] against all Firestore bounds.
  static ValidationResult validateUserPreferences(
    UserPreferences prefs, {
    String? expectedUid,
  }) {
    final List<ValidationError> errors = <ValidationError>[];

    if (!isValidUid(prefs.uid)) {
      errors.add(
        const ValidationError(
          field: 'uid',
          message: 'El identificador de usuario (uid) es inválido.',
          code: 'invalid_id',
        ),
      );
    } else if (expectedUid != null && prefs.uid != expectedUid) {
      errors.add(
        const ValidationError(
          field: 'uid',
          message: 'El uid de preferencias no coincide con el usuario activo.',
          code: 'invalid_id',
        ),
      );
    }

    if (prefs.currency.length != AppConstants.currencyCodeLength ||
        !AppConstants.supportedCurrencies.contains(prefs.currency)) {
      errors.add(
        ValidationError(
          field: 'currency',
          message:
              'La moneda "${prefs.currency}" no es válida (use PEN o USD).',
          code: 'invalid_enum',
        ),
      );
    }

    if (prefs.distanceUnit.length != AppConstants.distanceUnitLength ||
        !AppConstants.supportedDistanceUnits.contains(prefs.distanceUnit)) {
      errors.add(
        ValidationError(
          field: 'distanceUnit',
          message:
              'La unidad de distancia "${prefs.distanceUnit}" no es válida (use km o mi).',
          code: 'invalid_enum',
        ),
      );
    }

    if (prefs.kmThreshold < AppConstants.minKmThreshold ||
        prefs.kmThreshold > AppConstants.maxKmThreshold) {
      errors.add(
        const ValidationError(
          field: 'kmThreshold',
          message:
              'El umbral de kilometraje debe estar entre ${AppConstants.minKmThreshold} y ${AppConstants.maxKmThreshold} km.',
          code: 'out_of_range',
        ),
      );
    }

    if (prefs.daysThreshold < AppConstants.minDaysThreshold ||
        prefs.daysThreshold > AppConstants.maxDaysThreshold) {
      errors.add(
        const ValidationError(
          field: 'daysThreshold',
          message:
              'El umbral de días debe estar entre ${AppConstants.minDaysThreshold} y ${AppConstants.maxDaysThreshold} días.',
          code: 'out_of_range',
        ),
      );
    }

    if (prefs.odometerReminderDays < AppConstants.minOdometerReminderDays ||
        prefs.odometerReminderDays > AppConstants.maxOdometerReminderDays) {
      errors.add(
        const ValidationError(
          field: 'odometerReminderDays',
          message:
              'El recordatorio de odómetro debe estar entre ${AppConstants.minOdometerReminderDays} y ${AppConstants.maxOdometerReminderDays} días.',
          code: 'out_of_range',
        ),
      );
    }

    if (!isFiniteInRange(
      prefs.defaultKmPerDay,
      AppConstants.minAvgKmPerDay,
      AppConstants.maxAvgKmPerDay,
    )) {
      errors.add(
        const ValidationError(
          field: 'defaultKmPerDay',
          message:
              'El promedio diario por defecto debe estar entre 1 y 500 km/día.',
          code: 'out_of_range',
        ),
      );
    }

    return ValidationResult.fromErrors(errors);
  }

  /// Validates [Vehicle] against all Firestore bounds.
  static ValidationResult validateVehicle(Vehicle vehicle) {
    final List<ValidationError> errors = <ValidationError>[];

    if (!isValidDocId(vehicle.id)) {
      errors.add(
        const ValidationError(
          field: 'id',
          message: 'El identificador del vehículo es inválido.',
          code: 'invalid_id',
        ),
      );
    }

    _validateRequiredString(
      errors,
      field: 'make',
      label: 'La marca',
      value: vehicle.make,
      maxLength: AppConstants.maxVehicleMakeLength,
    );
    _validateRequiredString(
      errors,
      field: 'model',
      label: 'El modelo',
      value: vehicle.model,
      maxLength: AppConstants.maxVehicleModelLength,
    );
    _validateOptionalString(
      errors,
      field: 'trim',
      label: 'La versión',
      value: vehicle.trim,
      maxLength: AppConstants.maxVehicleTrimLength,
    );

    if (vehicle.yearFabrication < AppConstants.minVehicleYear ||
        vehicle.yearFabrication > AppConstants.maxVehicleYear) {
      errors.add(
        const ValidationError(
          field: 'yearFabrication',
          message:
              'El año de fabricación debe estar entre ${AppConstants.minVehicleYear} y ${AppConstants.maxVehicleYear}.',
          code: 'out_of_range',
        ),
      );
    }

    if (vehicle.yearModel < AppConstants.minVehicleYear ||
        vehicle.yearModel > AppConstants.maxVehicleYear) {
      errors.add(
        const ValidationError(
          field: 'yearModel',
          message:
              'El año modelo debe estar entre ${AppConstants.minVehicleYear} y ${AppConstants.maxVehicleYear}.',
          code: 'out_of_range',
        ),
      );
    }

    _validateOptionalString(
      errors,
      field: 'color',
      label: 'El color',
      value: vehicle.color,
      maxLength: AppConstants.maxVehicleColorLength,
    );
    _validateRequiredString(
      errors,
      field: 'fuelType',
      label: 'El tipo de combustible',
      value: vehicle.fuelType,
      maxLength: AppConstants.maxVehicleFuelTypeLength,
    );
    _validateOptionalString(
      errors,
      field: 'engineCode',
      label: 'El código de motor',
      value: vehicle.engineCode,
      maxLength: AppConstants.maxVehicleEngineCodeLength,
    );
    _validateOptionalString(
      errors,
      field: 'transmission',
      label: 'La transmisión',
      value: vehicle.transmission,
      maxLength: AppConstants.maxVehicleTransmissionLength,
    );
    _validateOptionalString(
      errors,
      field: 'plate',
      label: 'La placa',
      value: vehicle.plate,
      maxLength: AppConstants.maxPlateLength,
    );
    _validateOptionalString(
      errors,
      field: 'vin',
      label: 'El VIN',
      value: vehicle.vin,
      maxLength: AppConstants.maxVinLength,
    );
    _validateOptionalString(
      errors,
      field: 'engineSerial',
      label: 'El número de serie de motor',
      value: vehicle.engineSerial,
      maxLength: AppConstants.maxEngineSerialLength,
    );

    if (vehicle.currentOdometerKm < AppConstants.minOdometerKm ||
        vehicle.currentOdometerKm > AppConstants.maxOdometerKm) {
      errors.add(
        const ValidationError(
          field: 'currentOdometerKm',
          message:
              'El odómetro actual debe estar entre ${AppConstants.minOdometerKm} y ${AppConstants.maxOdometerKm} km.',
          code: 'out_of_range',
        ),
      );
    }

    if (!isFiniteInRange(
      vehicle.avgKmPerDay,
      AppConstants.minAvgKmPerDay,
      AppConstants.maxAvgKmPerDay,
    )) {
      errors.add(
        const ValidationError(
          field: 'avgKmPerDay',
          message: 'El promedio diario debe estar entre 1 y 500 km/día.',
          code: 'out_of_range',
        ),
      );
    }

    _validateOptionalString(
      errors,
      field: 'glpSystemBrand',
      label: 'El sistema GLP',
      value: vehicle.glpSystemBrand,
      maxLength: AppConstants.maxGlpSystemBrandLength,
    );
    _validateOptionalString(
      errors,
      field: 'glpTankBrand',
      label: 'La marca del tanque GLP',
      value: vehicle.glpTankBrand,
      maxLength: AppConstants.maxGlpTankBrandLength,
    );
    _validateOptionalString(
      errors,
      field: 'glpTankSerial',
      label: 'La serie del tanque GLP',
      value: vehicle.glpTankSerial,
      maxLength: AppConstants.maxGlpTankSerialLength,
    );
    if (!isFiniteInRange(
      vehicle.glpTankCapacityLiters,
      AppConstants.minGlpTankCapacityLiters,
      AppConstants.maxGlpTankCapacityLiters,
    )) {
      errors.add(
        const ValidationError(
          field: 'glpTankCapacityLiters',
          message: 'La capacidad del tanque GLP debe estar entre 10 y 200 L.',
          code: 'out_of_range',
        ),
      );
    }
    _validateOptionalString(
      errors,
      field: 'soatProvider',
      label: 'La aseguradora SOAT',
      value: vehicle.soatProvider,
      maxLength: AppConstants.maxProviderLength,
    );
    _validateOptionalString(
      errors,
      field: 'soatPolicyNumber',
      label: 'El número de póliza SOAT',
      value: vehicle.soatPolicyNumber,
      maxLength: AppConstants.maxPolicyNumberLength,
    );
    _validateOptionalString(
      errors,
      field: 'insuranceProvider',
      label: 'La aseguradora vehicular',
      value: vehicle.insuranceProvider,
      maxLength: AppConstants.maxProviderLength,
    );
    _validateOptionalString(
      errors,
      field: 'insurancePolicyNumber',
      label: 'El número de póliza',
      value: vehicle.insurancePolicyNumber,
      maxLength: AppConstants.maxPolicyNumberLength,
    );
    _validateOptionalString(
      errors,
      field: 'roadsidePhone',
      label: 'El teléfono de auxilio vial',
      value: vehicle.roadsidePhone,
      maxLength: AppConstants.maxPhoneLength,
    );
    if (vehicle.vaultAttachments.length > AppConstants.maxVaultAttachments) {
      errors.add(
        const ValidationError(
          field: 'vaultAttachments',
          message:
              'La bóveda admite hasta ${AppConstants.maxVaultAttachments} documentos adjuntos.',
          code: 'max_items_exceeded',
        ),
      );
    }
    for (int i = 0; i < vehicle.vaultAttachments.length; i++) {
      _appendPrefixed(
        errors,
        validateAttachment(vehicle.vaultAttachments[i]),
        'vaultAttachments[$i].',
      );
    }

    return ValidationResult.fromErrors(errors);
  }

  /// Validates [MaintenancePlanItem] including the `intervalKm || intervalMonths` invariant.
  static ValidationResult validatePlanItem(MaintenancePlanItem item) {
    final List<ValidationError> errors = <ValidationError>[];

    if (!isValidDocId(item.id)) {
      errors.add(
        const ValidationError(
          field: 'id',
          message: 'El identificador del ítem del plan es inválido.',
          code: 'invalid_id',
        ),
      );
    }

    if (item.templateKey != null) {
      if (item.templateKey!.trim().isEmpty) {
        errors.add(
          const ValidationError(
            field: 'templateKey',
            message: 'La clave de plantilla no puede estar vacía si se indica.',
            code: 'required',
          ),
        );
      } else if (item.templateKey!.length > AppConstants.maxTemplateKeyLength) {
        errors.add(
          const ValidationError(
            field: 'templateKey',
            message:
                'La clave de plantilla no puede superar ${AppConstants.maxTemplateKeyLength} caracteres.',
            code: 'max_length_exceeded',
          ),
        );
      }
    }

    _validateRequiredString(
      errors,
      field: 'name',
      label: 'El nombre del mantenimiento',
      value: item.name,
      maxLength: AppConstants.maxPlanNameLength,
    );

    if (!item.hasValidInterval) {
      errors.add(
        const ValidationError(
          field: 'intervalKm',
          message:
              'Debe configurar al menos un intervalo por kilometraje o por meses.',
          code: 'invariant_violation',
        ),
      );
    }

    if (item.intervalKm != null &&
        (item.intervalKm! < AppConstants.minIntervalKm ||
            item.intervalKm! > AppConstants.maxIntervalKm)) {
      errors.add(
        const ValidationError(
          field: 'intervalKm',
          message:
              'El intervalo en km debe estar entre ${AppConstants.minIntervalKm} y ${AppConstants.maxIntervalKm} km.',
          code: 'out_of_range',
        ),
      );
    }

    if (item.intervalMonths != null &&
        (item.intervalMonths! < AppConstants.minIntervalMonths ||
            item.intervalMonths! > AppConstants.maxIntervalMonths)) {
      errors.add(
        const ValidationError(
          field: 'intervalMonths',
          message:
              'El intervalo en meses debe estar entre ${AppConstants.minIntervalMonths} y ${AppConstants.maxIntervalMonths} meses.',
          code: 'out_of_range',
        ),
      );
    }

    _validateOptionalString(
      errors,
      field: 'specNote',
      label: 'La nota técnica',
      value: item.specNote,
      maxLength: AppConstants.maxSpecNoteLength,
    );

    if (item.lastDoneKm != null &&
        (item.lastDoneKm! < AppConstants.minOdometerKm ||
            item.lastDoneKm! > AppConstants.maxOdometerKm)) {
      errors.add(
        const ValidationError(
          field: 'lastDoneKm',
          message:
              'El kilometraje del último servicio debe estar entre ${AppConstants.minOdometerKm} y ${AppConstants.maxOdometerKm} km.',
          code: 'out_of_range',
        ),
      );
    }

    if (item.sortOrder < AppConstants.minSortOrder ||
        item.sortOrder > AppConstants.maxSortOrder) {
      errors.add(
        const ValidationError(
          field: 'sortOrder',
          message:
              'El orden debe estar entre ${AppConstants.minSortOrder} y ${AppConstants.maxSortOrder}.',
          code: 'out_of_range',
        ),
      );
    }

    return ValidationResult.fromErrors(errors);
  }

  /// Validates a single itemized [MaintenancePart] including `subtotal == round2(quantity * unitCost)`.
  static ValidationResult validatePart(
    MaintenancePart part, {
    String fieldPrefix = '',
  }) {
    final List<ValidationError> errors = <ValidationError>[];

    _validateRequiredString(
      errors,
      field: '${fieldPrefix}name',
      label: 'El nombre del repuesto',
      value: part.name,
      maxLength: AppConstants.maxPartNameLength,
    );
    _validateOptionalString(
      errors,
      field: '${fieldPrefix}brand',
      label: 'La marca del repuesto',
      value: part.brand,
      maxLength: AppConstants.maxPartBrandLength,
    );
    _validateOptionalString(
      errors,
      field: '${fieldPrefix}partNumber',
      label: 'El número de parte',
      value: part.partNumber,
      maxLength: AppConstants.maxPartNumberLength,
    );

    final bool qtyValid = isFiniteInRange(
      part.quantity,
      AppConstants.minPartQuantity,
      AppConstants.maxPartQuantity,
    );
    if (!qtyValid) {
      errors.add(
        ValidationError(
          field: '${fieldPrefix}quantity',
          message:
              'La cantidad debe estar entre ${AppConstants.minPartQuantity} y ${AppConstants.maxPartQuantity}.',
          code: 'out_of_range',
        ),
      );
    }

    final bool unitCostValid = isFiniteInRange(
      part.unitCost,
      AppConstants.minCost,
      AppConstants.maxPartUnitCost,
    );
    if (!unitCostValid) {
      errors.add(
        ValidationError(
          field: '${fieldPrefix}unitCost',
          message:
              'El precio unitario debe estar entre 0 y ${AppConstants.maxPartUnitCost.toInt()}.',
          code: 'out_of_range',
        ),
      );
    }

    final bool subtotalValid = isFiniteInRange(
      part.subtotal,
      AppConstants.minCost,
      AppConstants.maxPartSubtotal,
    );
    if (!subtotalValid) {
      errors.add(
        ValidationError(
          field: '${fieldPrefix}subtotal',
          message:
              'El subtotal del repuesto debe estar entre 0 y ${AppConstants.maxPartSubtotal.toInt()}.',
          code: 'out_of_range',
        ),
      );
    } else if (qtyValid && unitCostValid) {
      final double expected = MaintenancePart.computeSubtotal(
        part.quantity,
        part.unitCost,
      );
      if ((part.subtotal - expected).abs() > costTolerance) {
        errors.add(
          ValidationError(
            field: '${fieldPrefix}subtotal',
            message:
                'El subtotal (${part.subtotal.toStringAsFixed(2)}) no coincide con cantidad x precio unitario (${expected.toStringAsFixed(2)}).',
            code: 'cost_mismatch',
          ),
        );
      }
    }

    return ValidationResult.fromErrors(errors);
  }

  /// Validates [MaintenanceRecord], its nested [parts], linked plan IDs, and
  /// monetary consistency. When [now] is provided, enforces `date <= now + 1 day`.
  static ValidationResult validateRecord(
    MaintenanceRecord record, {
    DateTime? now,
  }) {
    final List<ValidationError> errors = <ValidationError>[];

    if (!isValidDocId(record.id)) {
      errors.add(
        const ValidationError(
          field: 'id',
          message: 'El identificador del registro de mantenimiento es inválido.',
          code: 'invalid_id',
        ),
      );
    }

    if (now != null && _isMoreThanOneCalendarDayInFuture(record.date, now)) {
      errors.add(
        const ValidationError(
          field: 'date',
          message:
              'La fecha del mantenimiento no puede estar más de 1 día en el futuro.',
          code: 'future_date',
        ),
      );
    }

    if (record.odometerKm < AppConstants.minOdometerKm ||
        record.odometerKm > AppConstants.maxOdometerKm) {
      errors.add(
        const ValidationError(
          field: 'odometerKm',
          message:
              'El odómetro del registro debe estar entre ${AppConstants.minOdometerKm} y ${AppConstants.maxOdometerKm} km.',
          code: 'out_of_range',
        ),
      );
    }

    _validateRequiredString(
      errors,
      field: 'title',
      label: 'El título',
      value: record.title,
      maxLength: AppConstants.maxRecordTitleLength,
    );
    _validateOptionalString(
      errors,
      field: 'workshop',
      label: 'El taller',
      value: record.workshop,
      maxLength: AppConstants.maxWorkshopLength,
    );
    _validateOptionalString(
      errors,
      field: 'notes',
      label: 'Las notas',
      value: record.notes,
      maxLength: AppConstants.maxRecordNotesLength,
    );

    final bool laborValid = isFiniteInRange(
      record.laborCost,
      AppConstants.minCost,
      AppConstants.maxLaborCost,
    );
    if (!laborValid) {
      errors.add(
        ValidationError(
          field: 'laborCost',
          message:
              'El costo de mano de obra debe estar entre 0 y ${AppConstants.maxLaborCost.toInt()}.',
          code: 'out_of_range',
        ),
      );
    }

    final bool partsCostValid = isFiniteInRange(
      record.partsCost,
      AppConstants.minCost,
      AppConstants.maxPartsCost,
    );
    if (!partsCostValid) {
      errors.add(
        ValidationError(
          field: 'partsCost',
          message:
              'El costo de repuestos debe estar entre 0 y ${AppConstants.maxPartsCost.toInt()}.',
          code: 'out_of_range',
        ),
      );
    }

    final bool totalCostValid = isFiniteInRange(
      record.totalCost,
      AppConstants.minCost,
      AppConstants.maxTotalCost,
    );
    if (!totalCostValid) {
      errors.add(
        ValidationError(
          field: 'totalCost',
          message:
              'El costo total debe estar entre 0 y ${AppConstants.maxTotalCost.toInt()}.',
          code: 'out_of_range',
        ),
      );
    }

    if (record.parts.length > AppConstants.maxPartsPerRecord) {
      errors.add(
        const ValidationError(
          field: 'parts',
          message:
              'Un registro no puede superar ${AppConstants.maxPartsPerRecord} repuestos.',
          code: 'max_items_exceeded',
        ),
      );
    }

    for (int i = 0; i < record.parts.length; i++) {
      final ValidationResult partResult = validatePart(
        record.parts[i],
        fieldPrefix: 'parts[$i].',
      );
      errors.addAll(partResult.errors);
    }

    if (partsCostValid) {
      final double expectedPartsCost = MaintenanceRecord.computePartsCost(
        record.parts,
      );
      if (expectedPartsCost.isFinite &&
          (record.partsCost - expectedPartsCost).abs() > costTolerance) {
        errors.add(
          ValidationError(
            field: 'partsCost',
            message:
                'El costo de repuestos (${record.partsCost.toStringAsFixed(2)}) no coincide con la suma de subtotales (${expectedPartsCost.toStringAsFixed(2)}).',
            code: 'cost_mismatch',
          ),
        );
      }
    }

    if (laborValid && partsCostValid && totalCostValid) {
      final double expectedTotal = MaintenanceRecord.computeTotalCost(
        laborCost: record.laborCost,
        partsCost: record.partsCost,
      );
      if ((record.totalCost - expectedTotal).abs() > costTolerance) {
        errors.add(
          ValidationError(
            field: 'totalCost',
            message:
                'El costo total (${record.totalCost.toStringAsFixed(2)}) no coincide con mano de obra + repuestos (${expectedTotal.toStringAsFixed(2)}).',
            code: 'cost_mismatch',
          ),
        );
      }
    }

    if (record.linkedPlanItemIds.length >
        AppConstants.maxLinkedPlanItemsPerRecord) {
      errors.add(
        const ValidationError(
          field: 'linkedPlanItemIds',
          message:
              'No se pueden vincular más de ${AppConstants.maxLinkedPlanItemsPerRecord} ítems del plan por registro.',
          code: 'max_items_exceeded',
        ),
      );
    }

    final Set<String> seenLinkedIds = <String>{};
    for (int i = 0; i < record.linkedPlanItemIds.length; i++) {
      final String linkedId = record.linkedPlanItemIds[i];
      if (!isValidDocId(linkedId)) {
        errors.add(
          ValidationError(
            field: 'linkedPlanItemIds[$i]',
            message: 'El identificador vinculado "$linkedId" es inválido.',
            code: 'invalid_id',
          ),
        );
      } else if (!seenLinkedIds.add(linkedId)) {
        errors.add(
          ValidationError(
            field: 'linkedPlanItemIds[$i]',
            message: 'El ítem del plan "$linkedId" está duplicado en el registro.',
            code: 'duplicate_id',
          ),
        );
      }
    }

    if (record.attachments.length > AppConstants.maxAttachmentsPerRecord) {
      errors.add(
        const ValidationError(
          field: 'attachments',
          message:
              'Un registro admite hasta ${AppConstants.maxAttachmentsPerRecord} archivos adjuntos.',
          code: 'max_items_exceeded',
        ),
      );
    }
    for (int i = 0; i < record.attachments.length; i++) {
      _appendPrefixed(
        errors,
        validateAttachment(record.attachments[i]),
        'attachments[$i].',
      );
    }

    return ValidationResult.fromErrors(errors);
  }

  /// Validates an [OdometerLog]. When [now] is provided, enforces `date <= now + 1 day`.
  static ValidationResult validateOdometerLog(
    OdometerLog log, {
    DateTime? now,
  }) {
    final List<ValidationError> errors = <ValidationError>[];

    if (!isValidDocId(log.id)) {
      errors.add(
        const ValidationError(
          field: 'id',
          message: 'El identificador del registro de odómetro es inválido.',
          code: 'invalid_id',
        ),
      );
    }

    if (now != null && _isMoreThanOneCalendarDayInFuture(log.date, now)) {
      errors.add(
        const ValidationError(
          field: 'date',
          message:
              'La fecha del odómetro no puede estar más de 1 día en el futuro.',
          code: 'future_date',
        ),
      );
    }

    if (log.odometerKm < AppConstants.minOdometerKm ||
        log.odometerKm > AppConstants.maxOdometerKm) {
      errors.add(
        const ValidationError(
          field: 'odometerKm',
          message:
              'El odómetro debe estar entre ${AppConstants.minOdometerKm} y ${AppConstants.maxOdometerKm} km.',
          code: 'out_of_range',
        ),
      );
    }

    return ValidationResult.fromErrors(errors);
  }

  /// Validates a Storage [AttachmentRef] metadata entry.
  static ValidationResult validateAttachment(AttachmentRef ref) {
    final List<ValidationError> errors = <ValidationError>[];
    if (!isValidDocId(ref.id)) {
      errors.add(
        const ValidationError(
          field: 'id',
          message: 'El identificador del archivo adjunto es inválido.',
          code: 'invalid_id',
        ),
      );
    }
    _validateRequiredString(
      errors,
      field: 'name',
      label: 'El nombre del archivo',
      value: ref.name,
      maxLength: AppConstants.maxAttachmentNameLength,
    );
    _validateRequiredString(
      errors,
      field: 'storagePath',
      label: 'La ruta del archivo',
      value: ref.storagePath,
      maxLength: AppConstants.maxAttachmentPathLength,
    );
    final List<String> segs = ref.storagePath.split('/');
    if (segs.length != 6 ||
        segs[0] != 'users' ||
        !isValidUid(segs[1]) ||
        segs[2] != 'vehicles' ||
        !isValidDocId(segs[3]) ||
        segs[4] != 'attachments' ||
        segs[5].isEmpty ||
        segs[5] == '.' ||
        segs[5] == '..') {
      errors.add(
        const ValidationError(
          field: 'storagePath',
          message: 'La ruta de almacenamiento no pertenece a este vehículo.',
          code: 'invalid_path',
        ),
      );
    }
    if (!AppConstants.allowedAttachmentMimeTypes.contains(ref.mimeType)) {
      errors.add(
        ValidationError(
          field: 'mimeType',
          message: 'Tipo de archivo no permitido (${ref.mimeType}).',
          code: 'invalid_enum',
        ),
      );
    }
    if (ref.sizeBytes < 1 || ref.sizeBytes > AppConstants.maxAttachmentBytes) {
      errors.add(
        const ValidationError(
          field: 'sizeBytes',
          message: 'El archivo debe pesar entre 1 byte y 10 MB.',
          code: 'out_of_range',
        ),
      );
    }
    _validateOptionalString(
      errors,
      field: 'label',
      label: 'La etiqueta',
      value: ref.label,
      maxLength: AppConstants.maxAttachmentLabelLength,
    );
    return ValidationResult.fromErrors(errors);
  }

  /// Validates a [FuelLog] fill-up entry.
  static ValidationResult validateFuelLog(FuelLog log, {DateTime? now}) {
    final List<ValidationError> errors = <ValidationError>[];
    if (!isValidDocId(log.id)) {
      errors.add(
        const ValidationError(
          field: 'id',
          message: 'El identificador de la tanqueada es inválido.',
          code: 'invalid_id',
        ),
      );
    }
    if (now != null && _isMoreThanOneCalendarDayInFuture(log.date, now)) {
      errors.add(
        const ValidationError(
          field: 'date',
          message: 'La fecha no puede estar más de 1 día en el futuro.',
          code: 'future_date',
        ),
      );
    }
    if (log.odometerKm < AppConstants.minOdometerKm ||
        log.odometerKm > AppConstants.maxOdometerKm) {
      errors.add(
        const ValidationError(
          field: 'odometerKm',
          message: 'El odómetro debe estar entre 0 y 2,000,000 km.',
          code: 'out_of_range',
        ),
      );
    }
    _validateOptionalString(
      errors,
      field: 'octane',
      label: 'El octanaje',
      value: log.octane,
      maxLength: AppConstants.maxFuelOctaneLength,
    );
    final bool volValid = isFiniteInRange(
      log.volumeGallons,
      AppConstants.minFuelVolumeGallons,
      AppConstants.maxFuelVolumeGallons,
    );
    if (!volValid) {
      errors.add(
        const ValidationError(
          field: 'volumeGallons',
          message: 'El volumen debe estar entre 0.05 y 200 gal.',
          code: 'out_of_range',
        ),
      );
    }
    final bool costValid = isFiniteInRange(
      log.totalCost,
      0.0,
      AppConstants.maxFuelTotalCost,
    );
    if (!costValid) {
      errors.add(
        const ValidationError(
          field: 'totalCost',
          message: 'El monto total debe estar entre S/ 0 y S/ 5,000.',
          code: 'out_of_range',
        ),
      );
    }
    final bool priceValid = isFiniteInRange(
      log.pricePerGallon,
      0.0,
      AppConstants.maxFuelPricePerGallon,
    );
    if (!priceValid) {
      errors.add(
        const ValidationError(
          field: 'pricePerGallon',
          message: 'El precio por galón debe estar entre S/ 0 y S/ 200.',
          code: 'out_of_range',
        ),
      );
    }
    if (volValid && costValid && priceValid) {
      final double tol = 0.01 * log.volumeGallons + 0.05;
      if ((log.totalCost - (log.volumeGallons * log.pricePerGallon)).abs() >
          tol) {
        errors.add(
          const ValidationError(
            field: 'pricePerGallon',
            message: 'El monto total no coincide con volumen x precio por galón.',
            code: 'cost_mismatch',
          ),
        );
      }
    }
    _validateOptionalString(
      errors,
      field: 'station',
      label: 'El grifo / estación',
      value: log.station,
      maxLength: AppConstants.maxFuelStationLength,
    );
    _validateOptionalString(
      errors,
      field: 'notes',
      label: 'Las notas',
      value: log.notes,
      maxLength: AppConstants.maxFuelNotesLength,
    );
    return ValidationResult.fromErrors(errors);
  }

  /// Validates a [SparePartItem] catalog entry.
  static ValidationResult validateSparePartItem(SparePartItem item) {
    final List<ValidationError> errors = <ValidationError>[];
    if (!isValidDocId(item.id)) {
      errors.add(
        const ValidationError(
          field: 'id',
          message: 'El identificador del repuesto es inválido.',
          code: 'invalid_id',
        ),
      );
    }
    if (item.catalogKey != null && item.catalogKey!.trim().isEmpty) {
      errors.add(
        const ValidationError(
          field: 'catalogKey',
          message: 'La clave de catálogo no puede estar vacía.',
          code: 'required',
        ),
      );
    } else if (item.catalogKey != null &&
        item.catalogKey!.length > AppConstants.maxTemplateKeyLength) {
      errors.add(
        const ValidationError(
          field: 'catalogKey',
          message: 'La clave de catálogo supera el máximo permitido.',
          code: 'max_length_exceeded',
        ),
      );
    }
    _validateRequiredString(
      errors,
      field: 'name',
      label: 'El nombre del repuesto',
      value: item.name,
      maxLength: AppConstants.maxPartNameLength,
    );
    _validateOptionalString(
      errors,
      field: 'oemCode',
      label: 'El código OEM',
      value: item.oemCode,
      maxLength: AppConstants.maxPartOemCodeLength,
    );
    _validateOptionalString(
      errors,
      field: 'aftermarketEquivalents',
      label: 'Las equivalencias aftermarket',
      value: item.aftermarketEquivalents,
      maxLength: AppConstants.maxPartEquivalentsLength,
    );
    _validateOptionalString(
      errors,
      field: 'specDetail',
      label: 'La especificación técnica',
      value: item.specDetail,
      maxLength: AppConstants.maxPartSpecDetailLength,
    );
    if (!isFiniteInRange(
      item.defaultQuantity,
      AppConstants.minPartQuantity,
      AppConstants.maxPartQuantity,
    )) {
      errors.add(
        const ValidationError(
          field: 'defaultQuantity',
          message: 'La cantidad sugerida debe estar entre 0.01 y 1,000.',
          code: 'out_of_range',
        ),
      );
    }
    _validateRequiredString(
      errors,
      field: 'unitLabel',
      label: 'La unidad',
      value: item.unitLabel,
      maxLength: AppConstants.maxPartUnitLabelLength,
    );
    if (!isFiniteInRange(
      item.referencePricePen,
      0.0,
      AppConstants.maxCatalogPricePen,
    )) {
      errors.add(
        const ValidationError(
          field: 'referencePricePen',
          message: 'El precio referencial debe estar entre S/ 0 y S/ 100,000.',
          code: 'out_of_range',
        ),
      );
    }
    if (item.lastPaidPricePen != null &&
        !isFiniteInRange(
          item.lastPaidPricePen!,
          0.0,
          AppConstants.maxCatalogPricePen,
        )) {
      errors.add(
        const ValidationError(
          field: 'lastPaidPricePen',
          message: 'El último precio pagado debe estar entre S/ 0 y S/ 100,000.',
          code: 'out_of_range',
        ),
      );
    }
    _validateOptionalString(
      errors,
      field: 'preferredBrand',
      label: 'La marca preferida',
      value: item.preferredBrand,
      maxLength: AppConstants.maxPartBrandLength,
    );
    _validateOptionalString(
      errors,
      field: 'buyingTip',
      label: 'La recomendación de compra',
      value: item.buyingTip,
      maxLength: AppConstants.maxPartBuyingTipLength,
    );
    if (item.linkedPlanTemplateKey != null &&
        item.linkedPlanTemplateKey!.trim().isEmpty) {
      errors.add(
        const ValidationError(
          field: 'linkedPlanTemplateKey',
          message: 'La regla vinculada no puede estar vacía.',
          code: 'required',
        ),
      );
    }
    return ValidationResult.fromErrors(errors);
  }

  /// Validates a [CheckItem] ("Por revisar") entry.
  static ValidationResult validateCheckItem(CheckItem item) {
    final List<ValidationError> errors = <ValidationError>[];
    if (!isValidDocId(item.id)) {
      errors.add(
        const ValidationError(
          field: 'id',
          message: 'El identificador de la observación es inválido.',
          code: 'invalid_id',
        ),
      );
    }
    _validateRequiredString(
      errors,
      field: 'title',
      label: 'La descripción',
      value: item.title,
      maxLength: AppConstants.maxCheckItemTitleLength,
    );
    if (item.reportedOdometerKm < AppConstants.minOdometerKm ||
        item.reportedOdometerKm > AppConstants.maxOdometerKm) {
      errors.add(
        const ValidationError(
          field: 'reportedOdometerKm',
          message: 'El odómetro debe estar entre 0 y 2,000,000 km.',
          code: 'out_of_range',
        ),
      );
    }
    _validateOptionalString(
      errors,
      field: 'notes',
      label: 'Las notas',
      value: item.notes,
      maxLength: AppConstants.maxCheckItemNotesLength,
    );
    if (item.resolvedRecordId != null &&
        !isValidDocId(item.resolvedRecordId!)) {
      errors.add(
        const ValidationError(
          field: 'resolvedRecordId',
          message: 'El registro vinculado es inválido.',
          code: 'invalid_id',
        ),
      );
    }
    if (item.isOpen &&
        (item.resolvedRecordId != null || item.resolvedAt != null)) {
      errors.add(
        const ValidationError(
          field: 'status',
          message: 'Una observación pendiente no puede tener datos de resolución.',
          code: 'invariant_violation',
        ),
      );
    }
    if (item.isResolved && item.resolvedAt == null) {
      errors.add(
        const ValidationError(
          field: 'resolvedAt',
          message: 'Una observación resuelta debe incluir la fecha de cierre.',
          code: 'invariant_violation',
        ),
      );
    }
    return ValidationResult.fromErrors(errors);
  }

  /// Validates a [Workshop] directory entry.
  static ValidationResult validateWorkshop(Workshop workshop) {
    final List<ValidationError> errors = <ValidationError>[];
    if (!isValidDocId(workshop.id)) {
      errors.add(
        const ValidationError(
          field: 'id',
          message: 'El identificador del taller es inválido.',
          code: 'invalid_id',
        ),
      );
    }
    _validateRequiredString(
      errors,
      field: 'name',
      label: 'El nombre del taller',
      value: workshop.name,
      maxLength: AppConstants.maxWorkshopNameLength,
    );
    _validateOptionalString(
      errors,
      field: 'district',
      label: 'El distrito',
      value: workshop.district,
      maxLength: AppConstants.maxWorkshopDistrictLength,
    );
    _validateOptionalString(
      errors,
      field: 'address',
      label: 'La dirección',
      value: workshop.address,
      maxLength: AppConstants.maxWorkshopAddressLength,
    );
    _validateOptionalString(
      errors,
      field: 'phone',
      label: 'El teléfono',
      value: workshop.phone,
      maxLength: AppConstants.maxPhoneLength,
    );
    _validateOptionalString(
      errors,
      field: 'whatsapp',
      label: 'El número de WhatsApp',
      value: workshop.whatsapp,
      maxLength: AppConstants.maxPhoneLength,
    );
    if (workshop.specialties.length > AppConstants.maxWorkshopSpecialties) {
      errors.add(
        const ValidationError(
          field: 'specialties',
          message: 'Máximo 10 especialidades por taller.',
          code: 'max_items_exceeded',
        ),
      );
    }
    for (int i = 0; i < workshop.specialties.length; i++) {
      _validateRequiredString(
        errors,
        field: 'specialties[$i]',
        label: 'La especialidad',
        value: workshop.specialties[i],
        maxLength: AppConstants.maxWorkshopSpecialtyLength,
      );
    }
    _validateOptionalString(
      errors,
      field: 'notes',
      label: 'Las notas',
      value: workshop.notes,
      maxLength: AppConstants.maxWorkshopNotesLength,
    );
    return ValidationResult.fromErrors(errors);
  }

  /// Validates a complete [BackupBundle] envelope (v1 or v2), caps, uniqueness,
  /// and all nested entities.
  static ValidationResult validateBackupBundle(BackupBundle bundle) {
    final List<ValidationError> errors = <ValidationError>[];

    if (!AppConstants.supportedBackupSchemaVersions.contains(
      bundle.schemaVersion,
    )) {
      errors.add(
        ValidationError(
          field: 'schemaVersion',
          message:
              'Versión de esquema no soportada (${bundle.schemaVersion}); se requiere versión 1 o ${AppConstants.backupSchemaVersion}.',
          code: 'invalid_enum',
        ),
      );
    }

    if (bundle.app != AppConstants.backupAppIdentifier) {
      errors.add(
        ValidationError(
          field: 'app',
          message:
              'El respaldo pertenece a otra aplicación ("${bundle.app}").',
          code: 'invalid_enum',
        ),
      );
    }

    _appendPrefixed(
      errors,
      validateUserPreferences(bundle.preferences),
      'preferences.',
    );
    _appendPrefixed(errors, validateVehicle(bundle.vehicle), 'vehicle.');

    if (bundle.maintenancePlan.length > maxBackupPlanItems) {
      errors.add(
        const ValidationError(
          field: 'maintenancePlan',
          message:
              'El respaldo supera el límite máximo de $maxBackupPlanItems ítems en el plan.',
          code: 'max_items_exceeded',
        ),
      );
    }

    final Set<String> planIds = <String>{};
    for (int i = 0; i < bundle.maintenancePlan.length; i++) {
      final MaintenancePlanItem item = bundle.maintenancePlan[i];
      if (!planIds.add(item.id)) {
        errors.add(
          ValidationError(
            field: 'maintenancePlan[$i].id',
            message:
                'Identificador duplicado "${item.id}" en el plan de mantenimiento.',
            code: 'duplicate_id',
          ),
        );
      }
      _appendPrefixed(
        errors,
        validatePlanItem(item),
        'maintenancePlan[$i].',
      );
    }

    if (bundle.maintenanceRecords.length > maxBackupRecords) {
      errors.add(
        const ValidationError(
          field: 'maintenanceRecords',
          message:
              'El respaldo supera el límite máximo de $maxBackupRecords registros de mantenimiento.',
          code: 'max_items_exceeded',
        ),
      );
    }

    final Set<String> recordIds = <String>{};
    for (int i = 0; i < bundle.maintenanceRecords.length; i++) {
      final MaintenanceRecord record = bundle.maintenanceRecords[i];
      if (!recordIds.add(record.id)) {
        errors.add(
          ValidationError(
            field: 'maintenanceRecords[$i].id',
            message:
                'Identificador duplicado "${record.id}" en el historial de mantenimientos.',
            code: 'duplicate_id',
          ),
        );
      }
      _appendPrefixed(
        errors,
        validateRecord(record),
        'maintenanceRecords[$i].',
      );
    }

    if (bundle.odometerLogs.length > maxBackupOdometerLogs) {
      errors.add(
        const ValidationError(
          field: 'odometerLogs',
          message:
              'El respaldo supera el límite máximo de $maxBackupOdometerLogs registros de odómetro.',
          code: 'max_items_exceeded',
        ),
      );
    }

    final Set<String> logIds = <String>{};
    for (int i = 0; i < bundle.odometerLogs.length; i++) {
      final OdometerLog log = bundle.odometerLogs[i];
      if (!logIds.add(log.id)) {
        errors.add(
          ValidationError(
            field: 'odometerLogs[$i].id',
            message:
                'Identificador duplicado "${log.id}" en los registros de odómetro.',
            code: 'duplicate_id',
          ),
        );
      }
      _appendPrefixed(
        errors,
        validateOdometerLog(log),
        'odometerLogs[$i].',
      );
    }

    for (int i = 0; i < bundle.fuelLogs.length; i++) {
      _appendPrefixed(
        errors,
        validateFuelLog(bundle.fuelLogs[i]),
        'fuelLogs[$i].',
      );
    }
    for (int i = 0; i < bundle.partCatalog.length; i++) {
      _appendPrefixed(
        errors,
        validateSparePartItem(bundle.partCatalog[i]),
        'partCatalog[$i].',
      );
    }
    for (int i = 0; i < bundle.checkItems.length; i++) {
      _appendPrefixed(
        errors,
        validateCheckItem(bundle.checkItems[i]),
        'checkItems[$i].',
      );
    }
    for (int i = 0; i < bundle.workshops.length; i++) {
      _appendPrefixed(
        errors,
        validateWorkshop(bundle.workshops[i]),
        'workshops[$i].',
      );
    }

    return ValidationResult.fromErrors(errors);
  }

  static void _validateRequiredString(
    List<ValidationError> errors, {
    required String field,
    required String label,
    required String value,
    required int maxLength,
  }) {
    if (value.trim().isEmpty) {
      errors.add(
        ValidationError(
          field: field,
          message: '$label es obligatorio.',
          code: 'required',
        ),
      );
    } else if (value.length > maxLength) {
      errors.add(
        ValidationError(
          field: field,
          message: '$label no puede superar $maxLength caracteres.',
          code: 'max_length_exceeded',
        ),
      );
    }
  }

  static void _validateOptionalString(
    List<ValidationError> errors, {
    required String field,
    required String label,
    required String value,
    required int maxLength,
  }) {
    if (value.length > maxLength) {
      errors.add(
        ValidationError(
          field: field,
          message: '$label no puede superar $maxLength caracteres.',
          code: 'max_length_exceeded',
        ),
      );
    }
  }

  static bool _isMoreThanOneCalendarDayInFuture(DateTime date, DateTime now) {
    final DateTime dateUtc = DateTime.utc(date.year, date.month, date.day);
    final DateTime limitUtc = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).add(const Duration(days: 1));
    return dateUtc.isAfter(limitUtc);
  }

  static void _appendPrefixed(
    List<ValidationError> target,
    ValidationResult nested,
    String prefix,
  ) {
    for (final ValidationError error in nested.errors) {
      target.add(
        ValidationError(
          field: '$prefix${error.field}',
          message: error.message,
          code: error.code,
        ),
      );
    }
  }
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
