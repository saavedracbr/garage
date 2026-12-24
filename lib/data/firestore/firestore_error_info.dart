import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:garage/domain/validators/domain_validators.dart';

/// Firestore operation categories recorded in structured [FirestoreErrorInfo].
enum FirestoreOperationType {
  create('create'),
  update('update'),
  delete('delete'),
  list('list'),
  get('get'),
  write('write');

  /// Exact lowercase wire token used in JSON diagnostics.
  final String wireValue;

  const FirestoreOperationType(this.wireValue);
}

/// Strictly non-PII authentication metadata captured alongside Firestore errors.
///
/// PRIVACY: NEVER includes raw email addresses, OAuth tokens, ID tokens,
/// display names, or other personal identifiers.
class FirestoreAuthInfo {
  /// Firebase Auth UID when signed in, or `null` when unauthenticated.
  final String? userId;

  /// Whether a user session was present when the error occurred.
  final bool isSignedIn;

  /// Whether the authenticated account's email is verified.
  final bool emailVerified;

  /// Whether the authenticated session is anonymous.
  final bool isAnonymous;

  /// Optional identity tenant ID.
  final String? tenantId;

  /// Unmodifiable list of linked authentication provider IDs (e.g. `'google.com'`).
  final List<String> providerIds;

  /// Creates an immutable non-PII [FirestoreAuthInfo] snapshot.
  FirestoreAuthInfo({
    required this.userId,
    required this.isSignedIn,
    required this.emailVerified,
    required this.isAnonymous,
    required this.tenantId,
    List<String> providerIds = const <String>[],
  }) : providerIds = List<String>.unmodifiable(providerIds);

  /// Creates an unauthenticated [FirestoreAuthInfo] instance.
  const FirestoreAuthInfo.unauthenticated()
    : userId = null,
      isSignedIn = false,
      emailVerified = false,
      isAnonymous = false,
      tenantId = null,
      providerIds = const <String>[];

  /// Extracts strictly non-PII authentication metadata from a Firebase [User].
  factory FirestoreAuthInfo.fromFirebaseUser(User? user) {
    if (user == null) {
      return const FirestoreAuthInfo.unauthenticated();
    }
    final List<String> providers = <String>[];
    try {
      for (final UserInfo info in user.providerData) {
        final String providerId = info.providerId.trim();
        if (providerId.isNotEmpty && !providers.contains(providerId)) {
          providers.add(providerId);
        }
      }
    } catch (_) {
      // Some test doubles (e.g. MockUser) may not implement providerData.
    }

    String? tenantId;
    try {
      tenantId = user.tenantId;
    } catch (_) {
      // MockUser in firebase_auth_mocks does not implement tenantId.
      tenantId = null;
    }

    return FirestoreAuthInfo(
      userId: user.uid,
      isSignedIn: true,
      emailVerified: user.emailVerified,
      isAnonymous: user.isAnonymous,
      tenantId: tenantId,
      providerIds: providers,
    );
  }

  /// Serializes to a strictly non-PII JSON map.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'userId': userId,
      'isSignedIn': isSignedIn,
      'emailVerified': emailVerified,
      'isAnonymous': isAnonymous,
      'tenantId': tenantId,
      'providerIds': List<String>.from(providerIds),
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is FirestoreAuthInfo &&
        other.userId == userId &&
        other.isSignedIn == isSignedIn &&
        other.emailVerified == emailVerified &&
        other.isAnonymous == isAnonymous &&
        other.tenantId == tenantId &&
        _stringListEquals(other.providerIds, providerIds);
  }

  @override
  int get hashCode => Object.hash(
    userId,
    isSignedIn,
    emailVerified,
    isAnonymous,
    tenantId,
    Object.hashAll(providerIds),
  );

  @override
  String toString() => 'FirestoreAuthInfo(${jsonEncode(toJson())})';
}

/// Structured non-PII error payload captured on Firestore failures.
class FirestoreErrorInfo {
  /// Error message text.
  final String error;

  /// Normalized Firebase or client error code (e.g. `'permission-denied'`).
  final String code;

  /// Operation attempted when the error occurred.
  final FirestoreOperationType operationType;

  /// Relative Firestore document or collection path (e.g. `'users/demo/vehicles'`).
  final String? path;

  /// Strictly non-PII authentication state metadata.
  final FirestoreAuthInfo authInfo;

  /// Creates an immutable [FirestoreErrorInfo].
  const FirestoreErrorInfo({
    required this.error,
    required this.code,
    required this.operationType,
    required this.path,
    required this.authInfo,
  });

  /// Serializes to a JSON-compatible map.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'error': error,
      'code': code,
      'operationType': operationType.wireValue,
      'path': path,
      'authInfo': authInfo.toJson(),
    };
  }

  /// Serializes to a compact JSON string suitable for structured diagnostics.
  String toJsonString() => jsonEncode(toJson());

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is FirestoreErrorInfo &&
        other.error == error &&
        other.code == code &&
        other.operationType == operationType &&
        other.path == path &&
        other.authInfo == authInfo;
  }

  @override
  int get hashCode => Object.hash(error, code, operationType, path, authInfo);

  @override
  String toString() => toJsonString();
}

/// Typed exception thrown by `FirestoreGarageRepository` wrapping a structured
/// [FirestoreErrorInfo] and providing a clean Spanish UX message without
/// exposing internal infrastructure details.
class GarageFirestoreException implements Exception {
  /// Structured non-PII diagnostic details.
  final FirestoreErrorInfo info;

  /// Original underlying error or [FirebaseException].
  final Object cause;

  /// Optional captured stack trace.
  final StackTrace? stackTrace;

  /// Creates a [GarageFirestoreException].
  const GarageFirestoreException({
    required this.info,
    required this.cause,
    this.stackTrace,
  });

  /// Whether this failure represents a security-rules permission denial.
  bool get isPermissionDenied {
    final String normalizedCode = info.code.toLowerCase();
    final String normalizedError = info.error.toLowerCase();
    return normalizedCode == 'permission-denied' ||
        normalizedCode == 'permission_denied' ||
        normalizedError.contains('missing or insufficient permissions');
  }

  /// User-facing Spanish (Perú) error message free of technical stack jargon.
  String get userMessageEs {
    if (isPermissionDenied) {
      return 'No tienes permisos para acceder o guardar estos datos. '
          'Inicia sesión nuevamente con tu cuenta.';
    }
    return switch (info.code.toLowerCase()) {
      'unauthenticated' =>
        'Tu sesión expiró. Vuelve a iniciar sesión para sincronizar tus datos.',
      'unavailable' || 'deadline-exceeded' =>
        'Sin conexión disponible en este momento. Tus cambios se sincronizarán '
            'cuando vuelva la conexión.',
      'not-found' => 'No se encontró el registro solicitado.',
      'invalid-argument' || 'failed-precondition' =>
        'Los datos enviados no son válidos. Revisa los campos e inténtalo '
            'nuevamente.',
      'resource-exhausted' =>
        'Se alcanzó el límite temporal de sincronización. Intenta nuevamente '
            'en unos minutos.',
      _ =>
        'No se pudo completar la operación en este momento. Inténtalo '
            'nuevamente.',
    };
  }

  @override
  String toString() => 'GarageFirestoreException(${info.toJsonString()})';
}

/// Exception thrown by repositories when inputs fail [DomainValidators] checks
/// before any state or persistence mutation is attempted.
class GarageValidationException implements Exception {
  /// Unmodifiable list of domain validation violations.
  final List<ValidationError> errors;

  /// Optional operation context (e.g. `'saveVehicle'`, `'restoreBackup'`).
  final String? context;

  /// Creates a [GarageValidationException] from one or more [errors].
  GarageValidationException(List<ValidationError> errors, {this.context})
    : errors = List<ValidationError>.unmodifiable(errors);

  /// Creates a [GarageValidationException] from an invalid [ValidationResult].
  factory GarageValidationException.fromResult(
    ValidationResult result, {
    String? context,
  }) {
    return GarageValidationException(result.errors, context: context);
  }

  /// Creates a [GarageValidationException] with a single [ValidationError].
  factory GarageValidationException.single(
    ValidationError error, {
    String? context,
  }) {
    return GarageValidationException(<ValidationError>[
      error,
    ], context: context);
  }

  /// Spanish (Perú) summary message for UI display.
  String get userMessageEs {
    if (errors.isEmpty) {
      return 'Hay datos inválidos. Revisa los campos e inténtalo nuevamente.';
    }
    if (errors.length == 1) {
      return errors.first.message;
    }
    return '${errors.first.message} (${errors.length} observaciones).';
  }

  @override
  String toString() {
    final String prefix = context == null
        ? 'GarageValidationException'
        : 'GarageValidationException($context)';
    return '$prefix: ${errors.map((ValidationError e) => '${e.field}: ${e.message}').join('; ')}';
  }
}

/// Builds a strictly non-PII [FirestoreErrorInfo] from [error] and context.
FirestoreErrorInfo buildFirestoreErrorInfo({
  required Object error,
  required FirestoreOperationType operationType,
  String? path,
  FirestoreAuthInfo? authInfo,
  User? currentUser,
}) {
  final String code;
  final String message;

  if (error is FirebaseException) {
    code = error.code.trim().isEmpty ? 'unknown' : error.code;
    message = (error.message != null && error.message!.trim().isNotEmpty)
        ? error.message!
        : error.toString();
  } else {
    code = 'unknown';
    message = error.toString();
  }

  final FirestoreAuthInfo resolvedAuthInfo =
      authInfo ?? FirestoreAuthInfo.fromFirebaseUser(currentUser);

  return FirestoreErrorInfo(
    error: message,
    code: code,
    operationType: operationType,
    path: path,
    authInfo: resolvedAuthInfo,
  );
}

/// Constructs [FirestoreErrorInfo], forwards it to [onErrorLog] if provided,
/// and throws a [GarageFirestoreException].
Never handleFirestoreError({
  required Object error,
  required FirestoreOperationType operationType,
  String? path,
  FirestoreAuthInfo? authInfo,
  User? currentUser,
  StackTrace? stackTrace,
  void Function(FirestoreErrorInfo info)? onErrorLog,
}) {
  if (error is GarageFirestoreException) {
    throw error;
  }
  final FirestoreErrorInfo info = buildFirestoreErrorInfo(
    error: error,
    operationType: operationType,
    path: path,
    authInfo: authInfo,
    currentUser: currentUser,
  );
  onErrorLog?.call(info);
  throw GarageFirestoreException(
    info: info,
    cause: error,
    stackTrace: stackTrace,
  );
}

bool _stringListEquals(List<String> a, List<String> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
