import 'package:garage/domain/models/enums.dart';

/// Metadata reference for a receipt photo or legal PDF stored in Firebase
/// Cloud Storage under `users/{uid}/vehicles/{vehicleId}/attachments/`.
class AttachmentRef {
  /// Exact wire keys matching `firebase-blueprint.json` and `firestore.rules`.
  static const Set<String> wireFields = <String>{
    'id',
    'name',
    'storagePath',
    'mimeType',
    'sizeBytes',
    'label',
    'uploadedAt',
  };

  /// Unique attachment identifier (`^[a-zA-Z0-9_-]{1,64}$`).
  final String id;

  /// Sanitized file name (`1..120` chars).
  final String name;

  /// Cloud Storage object path scoped strictly under the owner's vehicle folder.
  final String storagePath;

  /// MIME type (`image/jpeg`, `image/png`, `image/webp`, `application/pdf`).
  final String mimeType;

  /// File size in bytes (`1..10485760`).
  final int sizeBytes;

  /// Optional short user label (e.g., `'Boleta taller'`, `'SOAT 2026'`).
  final String label;

  /// Upload UTC timestamp.
  final DateTime uploadedAt;

  /// Creates an immutable [AttachmentRef].
  const AttachmentRef({
    required this.id,
    required this.name,
    required this.storagePath,
    required this.mimeType,
    required this.sizeBytes,
    this.label = '',
    required this.uploadedAt,
  });

  /// Whether this attachment is an image (`jpeg`, `png`, or `webp`).
  bool get isImage => mimeType.startsWith('image/');

  /// Whether this attachment is a PDF document.
  bool get isPdf => mimeType == 'application/pdf';

  /// Human-readable file size (`KB` or `MB`).
  String get formattedSize {
    if (sizeBytes < 1024 * 1024) {
      final double kb = sizeBytes / 1024.0;
      return '${kb.toStringAsFixed(kb < 10 ? 1 : 0)} KB';
    }
    return '${(sizeBytes / (1024.0 * 1024.0)).toStringAsFixed(1)} MB';
  }

  /// Returns a copy with selectively updated fields.
  AttachmentRef copyWith({
    String? id,
    String? name,
    String? storagePath,
    String? mimeType,
    int? sizeBytes,
    String? label,
    DateTime? uploadedAt,
  }) {
    return AttachmentRef(
      id: id ?? this.id,
      name: name ?? this.name,
      storagePath: storagePath ?? this.storagePath,
      mimeType: mimeType ?? this.mimeType,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      label: label ?? this.label,
      uploadedAt: uploadedAt ?? this.uploadedAt,
    );
  }

  /// Serializes to JSON using exact [wireFields].
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'storagePath': storagePath,
      'mimeType': mimeType,
      'sizeBytes': sizeBytes,
      'label': label,
      'uploadedAt': uploadedAt.toUtc().toIso8601String(),
    };
  }

  /// Deserializes from JSON.
  factory AttachmentRef.fromJson(Map<String, dynamic> json) {
    return AttachmentRef(
      id: _requireString(json, 'id'),
      name: _requireString(json, 'name'),
      storagePath: _requireString(json, 'storagePath'),
      mimeType: _requireString(json, 'mimeType'),
      sizeBytes: _requireInt(json, 'sizeBytes'),
      label: _optionalString(json, 'label'),
      uploadedAt: _requireUtcDateTime(json, 'uploadedAt'),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AttachmentRef &&
        other.id == id &&
        other.name == name &&
        other.storagePath == storagePath &&
        other.mimeType == mimeType &&
        other.sizeBytes == sizeBytes &&
        other.label == label &&
        other.uploadedAt.toUtc() == uploadedAt.toUtc();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    storagePath,
    mimeType,
    sizeBytes,
    label,
    uploadedAt.toUtc(),
  );

  @override
  String toString() =>
      'AttachmentRef(id: $id, name: $name, mimeType: $mimeType, sizeBytes: $sizeBytes)';
}

String _requireString(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value is String) return value;
  throw FormatException('Campo "$key" inválido o faltante (se esperaba texto).');
}

String _optionalString(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value == null) return '';
  if (value is String) return value;
  throw FormatException('Campo "$key" inválido (se esperaba texto).');
}

int _requireInt(Map<String, dynamic> json, String key) {
  final Object? value = json[key];
  if (value is int) return value;
  throw FormatException('Campo "$key" inválido o faltante (se esperaba entero).');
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
