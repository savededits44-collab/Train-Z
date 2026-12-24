import 'package:cloud_firestore/cloud_firestore.dart';
import 'city_model.dart';

/// Saved client workout address stored at `users/{uid}/addresses/{addressId}`.
///
/// Privacy contract:
/// - Readable & writable strictly by the owning client (`uid`) and trusted backend.
/// - Trainers can never read this subcollection directly.
/// - Pre-payment booking views display only [publicAreaCity].
class ClientAddressModel {
  final String id;
  final String label; // 'Home' or custom label (e.g. 'Office', 'Studio')
  final String flatNo;
  final String building;
  final String area;
  final String city;
  final String pincode; // Strictly 6 digits
  final String? landmark; // Optional
  final GeoPoint location;
  final bool isDefault;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const ClientAddressModel({
    required this.id,
    required this.label,
    required this.flatNo,
    required this.building,
    required this.area,
    required this.city,
    required this.pincode,
    this.landmark,
    required this.location,
    this.isDefault = false,
    this.createdAt,
    this.updatedAt,
  });

  double get latitude => location.latitude;
  double get longitude => location.longitude;

  /// Safe summary visible to trainers before payment confirmation.
  String get publicAreaCity {
    final parts = [area.trim(), city.trim()].where((e) => e.isNotEmpty).toList();
    return parts.join(', ');
  }

  /// Complete exact address shared with the assigned trainer only after payment.
  String get fullAddress {
    final parts = <String>[
      if (flatNo.trim().isNotEmpty) flatNo.trim(),
      if (building.trim().isNotEmpty) building.trim(),
      if (area.trim().isNotEmpty) area.trim(),
      if (landmark != null && landmark!.trim().isNotEmpty) 'Near ${landmark!.trim()}',
      if (city.trim().isNotEmpty) city.trim(),
    ];
    final base = parts.join(', ');
    return pincode.trim().isNotEmpty ? '$base - ${pincode.trim()}' : base;
  }

  bool get isHomeLabel => label.trim().toLowerCase() == 'home';

  /// Serialization for Firestore document write (`create` sets `createdAt`).
  Map<String, dynamic> toMap({bool isNew = false}) {
    final cleanLandmark = landmark?.trim() ?? '';
    return {
      'label': label.trim(),
      'flatNo': flatNo.trim(),
      'building': building.trim(),
      'area': area.trim(),
      'city': city.trim(),
      'pincode': pincode.trim(),
      'landmark': cleanLandmark,
      'location': location,
      'isDefault': isDefault,
      if (isNew)
        'createdAt': createdAt != null
            ? Timestamp.fromDate(createdAt!)
            : FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  /// Minimal pre-payment projection written onto bookings for trainers.
  Map<String, dynamic> toPublicBookingMap() {
    return {
      'addressId': id,
      'label': label.trim(),
      'area': area.trim(),
      'city': city.trim(),
      'isExactShared': false,
    };
  }

  factory ClientAddressModel.fromMap(
    Map<String, dynamic> map, {
    required String id,
  }) {
    DateTime? parseTs(dynamic val) {
      if (val is Timestamp) return val.toDate();
      if (val is String) return DateTime.tryParse(val);
      return null;
    }

    GeoPoint parseGeo(dynamic val) {
      if (val is GeoPoint) return val;
      if (val is Map) {
        final lat = (val['latitude'] as num?)?.toDouble() ?? 18.5204;
        final lng = (val['longitude'] as num?)?.toDouble() ?? 73.8567;
        return GeoPoint(lat, lng);
      }
      return const GeoPoint(18.5204, 73.8567);
    }

    final rawLandmark = (map['landmark'] ?? '').toString().trim();
    return ClientAddressModel(
      id: id,
      label: (map['label'] ?? 'Home').toString().trim(),
      flatNo: (map['flatNo'] ?? '').toString().trim(),
      building: (map['building'] ?? '').toString().trim(),
      area: (map['area'] ?? '').toString().trim(),
      city: (map['city'] ?? '').toString().trim(),
      pincode: (map['pincode'] ?? '').toString().trim(),
      landmark: rawLandmark.isEmpty ? null : rawLandmark,
      location: parseGeo(map['location']),
      isDefault: map['isDefault'] == true,
      createdAt: parseTs(map['createdAt']),
      updatedAt: parseTs(map['updatedAt']),
    );
  }

  factory ClientAddressModel.fromDocument(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return ClientAddressModel.fromMap(data, id: doc.id);
  }

  ClientAddressModel copyWith({
    String? id,
    String? label,
    String? flatNo,
    String? building,
    String? area,
    String? city,
    String? pincode,
    String? landmark,
    GeoPoint? location,
    bool? isDefault,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ClientAddressModel(
      id: id ?? this.id,
      label: label ?? this.label,
      flatNo: flatNo ?? this.flatNo,
      building: building ?? this.building,
      area: area ?? this.area,
      city: city ?? this.city,
      pincode: pincode ?? this.pincode,
      landmark: landmark ?? this.landmark,
      location: location ?? this.location,
      isDefault: isDefault ?? this.isDefault,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Pure Validation Helpers
  // ───────────────────────────────────────────────────────────────────────────

  static const String outOfServiceAreaMessage = 'We are not in your area yet';

  static String? validateFlatNo(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return 'Flat / House no. is required.';
    if (trimmed.length > 60) return 'Flat / House no. is too long.';
    return null;
  }

  static String? validateBuilding(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return 'Building / Society is required.';
    if (trimmed.length < 2) return 'Enter a valid building or society name.';
    if (trimmed.length > 100) return 'Building / Society name is too long.';
    return null;
  }

  static String? validateArea(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return 'Area is required.';
    if (trimmed.length < 2) return 'Enter a valid area or locality.';
    return null;
  }

  static String? validateCity(
    String? value, {
    List<CityModel>? activeCities,
  }) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return 'City is required.';
    if (trimmed.length < 2) return 'Enter a valid city name.';
    if (activeCities != null && !isCityInServiceArea(trimmed, activeCities)) {
      return outOfServiceAreaMessage;
    }
    return null;
  }

  static String? validatePincode(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return 'PIN code is required.';
    if (!RegExp(r'^\d{6}$').hasMatch(trimmed)) {
      return 'Enter a valid 6-digit PIN code.';
    }
    return null;
  }

  static String? validateCustomLabel(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) return 'Enter a name for this location.';
    if (trimmed.length < 2) return 'Name must be at least 2 characters.';
    if (trimmed.length > 30) return 'Name must be 30 characters or fewer.';
    return null;
  }

  /// Checks whether [city] matches any active service city (handles district aliases like "Pune City").
  static bool isCityInServiceArea(String city, List<CityModel> activeCities) {
    final normalized = city.trim().toLowerCase();
    if (normalized.isEmpty) return false;
    return activeCities.any((c) {
      if (!c.isActive) return false;
      final activeName = c.name.trim().toLowerCase();
      if (normalized == activeName) return true;
      // Accept common geocoder variants like "Pune City" or "Pune Division"
      return normalized.startsWith('$activeName ') ||
          normalized.endsWith(' $activeName');
    });
  }

  /// Ensures strictly one default address exists in [addresses].
  /// Returns the normalized list (pure helper for unit tests & UI).
  static List<ClientAddressModel> normalizeSingleDefault(
    List<ClientAddressModel> addresses, {
    String? preferredDefaultId,
  }) {
    if (addresses.isEmpty) return const [];
    String targetId = preferredDefaultId ?? '';
    if (targetId.isEmpty || !addresses.any((a) => a.id == targetId)) {
      final existingDefault = addresses.where((a) => a.isDefault).toList();
      targetId = existingDefault.isNotEmpty
          ? existingDefault.first.id
          : addresses.first.id;
    }
    return addresses
        .map((a) => a.copyWith(isDefault: a.id == targetId))
        .toList();
  }
}
