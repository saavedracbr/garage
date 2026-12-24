import 'package:garage/domain/models/enums.dart';

/// Saved Lima workshop or spare parts store entry persisted at
/// `users/{uid}/vehicles/{vehicleId}/workshops/{workshopId}`.
class Workshop {
  /// Exact keys stored inside a Firestore `workshops/{workshopId}` document.
  static const Set<String> firestoreFields = <String>{
    'name',
    'district',
    'address',
    'phone',
    'whatsapp',
    'specialties',
    'isFavorite',
    'notes',
    'createdAt',
    'updatedAt',
  };

  /// Suggested specialty tags for quick filtering in Lima.
  static const List<String> defaultSpecialties = <String>[
    'GLP',
    'Caja AT',
    'Frenos',
    'Motor',
    'Eléctrico',
    'Suspensión',
    'Alineamiento',
    'A/C',
    'Repuestos',
    'CITV',
  ];

  /// Firestore document ID.
  final String id;

  /// Workshop or store name.
  final String name;

  /// District in Lima (e.g., `'Surquillo'`, `'San Borja'`, `'La Victoria'`).
  final String district;

  /// Street address or reference.
  final String address;

  /// Phone number for 1-tap calling.
  final String phone;

  /// Optional WhatsApp number (with or without `+51`).
  final String whatsapp;

  /// Unmodifiable list of specialty tags (max 10).
  final List<String> specialties;

  /// Whether pinned as a favorite.
  final bool isFavorite;

  /// Optional pricing/contact notes.
  final String notes;

  /// Creation timestamp (immutable).
  final DateTime createdAt;

  /// Last update timestamp.
  final DateTime updatedAt;

  /// Creates an immutable [Workshop].
  const Workshop({
    required this.id,
    required this.name,
    this.district = '',
    this.address = '',
    this.phone = '',
    this.whatsapp = '',
    this.specialties = const <String>[],
    this.isFavorite = false,
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
  });

  /// Returns a digits-only WhatsApp number prefixed with `51` for Peru if 9 digits.
  String get normalizedWhatsappDigits {
    final String source = whatsapp.trim().isNotEmpty ? whatsapp : phone;
    final String digits = source.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return '';
    if (digits.length == 9 && digits.startsWith('9')) {
      return '51$digits';
    }
    return digits;
  }

  /// Returns a copy with selectively updated fields.
  Workshop copyWith({
    String? id,
    String? name,
    String? district,
    String? address,
    String? phone,
    String? whatsapp,
    List<String>? specialties,
    bool? isFavorite,
    String? notes,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Workshop(
      id: id ?? this.id,
      name: name ?? this.name,
      district: district ?? this.district,
      address: address ?? this.address,
      phone: phone ?? this.phone,
      whatsapp: whatsapp ?? this.whatsapp,
      specialties: List<String>.unmodifiable(specialties ?? this.specialties),
      isFavorite: isFavorite ?? this.isFavorite,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Serializes to JSON including `'id'` and all 10 Firestore fields.
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'district': district,
      'address': address,
      'phone': phone,
      'whatsapp': whatsapp,
      'specialties': List<String>.from(specialties),
      'isFavorite': isFavorite,
      'notes': notes,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  /// Deserializes from JSON.
  factory Workshop.fromJson(
    Map<String, dynamic> json, {
    String? idOverride,
  }) {
    final Object? rawSpecs = json['specialties'];
    if (rawSpecs is! List) {
      throw const FormatException(
        'Campo "specialties" inválido o faltante (se esperaba lista).',
      );
    }
    final List<String> parsedSpecs = <String>[];
    for (int i = 0; i < rawSpecs.length; i++) {
      final Object? entry = rawSpecs[i];
      if (entry is! String) {
        throw FormatException(
          'Elemento specialties[$i] inválido (se esperaba texto).',
        );
      }
      parsedSpecs.add(entry);
    }
    return Workshop(
      id: idOverride ?? _requireString(json, 'id'),
      name: _requireString(json, 'name'),
      district: _optionalString(json, 'district'),
      address: _optionalString(json, 'address'),
      phone: _optionalString(json, 'phone'),
      whatsapp: _optionalString(json, 'whatsapp'),
      specialties: List<String>.unmodifiable(parsedSpecs),
      isFavorite: _requireBool(json, 'isFavorite'),
      notes: _optionalString(json, 'notes'),
      createdAt: _requireUtcDateTime(json, 'createdAt'),
      updatedAt: _requireUtcDateTime(json, 'updatedAt'),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Workshop &&
        other.id == id &&
        other.name == name &&
        other.district == district &&
        other.address == address &&
        other.phone == phone &&
        other.whatsapp == whatsapp &&
        _listEquals(other.specialties, specialties) &&
        other.isFavorite == isFavorite &&
        other.notes == notes &&
        other.createdAt.toUtc() == createdAt.toUtc() &&
        other.updatedAt.toUtc() == updatedAt.toUtc();
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    district,
    address,
    phone,
    whatsapp,
    Object.hashAll(specialties),
    isFavorite,
    notes,
    createdAt.toUtc(),
    updatedAt.toUtc(),
  );

  @override
  String toString() =>
      'Workshop(id: $id, name: $name, district: $district, isFavorite: $isFavorite)';
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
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
