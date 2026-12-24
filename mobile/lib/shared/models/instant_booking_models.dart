import 'package:cloud_firestore/cloud_firestore.dart';

/// Platform-configurable Instant Booking settings stored at
/// `platform_settings/instant_booking_config`.
class InstantBookingConfig {
  final int priceRupees;
  final String currency;
  final int expirySeconds;
  final int sirenDurationSeconds;
  final int sessionDurationMinutes;

  const InstantBookingConfig({
    this.priceRupees = 999,
    this.currency = 'INR',
    this.expirySeconds = 120,
    this.sirenDurationSeconds = 60,
    this.sessionDurationMinutes = 60,
  });

  String get formattedPrice => '₹$priceRupees';

  factory InstantBookingConfig.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const InstantBookingConfig();
    int parseInt(String key, int fallback, {int min = 1}) {
      final raw = map[key];
      final val = raw is num ? raw.toInt() : int.tryParse(raw?.toString() ?? '');
      return (val != null && val >= min) ? val : fallback;
    }

    return InstantBookingConfig(
      priceRupees: parseInt('priceRupees', 999),
      currency: (map['currency']?.toString().trim().isNotEmpty ?? false)
          ? map['currency'].toString().trim().toUpperCase()
          : 'INR',
      expirySeconds: parseInt('expirySeconds', 120, min: 30),
      sirenDurationSeconds: parseInt('sirenDurationSeconds', 60, min: 15),
      sessionDurationMinutes: parseInt('sessionDurationMinutes', 60, min: 30),
    );
  }
}

/// Real-time siren alert received by eligible trainers via `booking_requests`.
/// Privacy invariant: contains ONLY `area` and `city` (never exact address or phone).
class InstantBookingAlert {
  final String requestId;
  final String bookingId;
  final String clientId;
  final String clientFirstName;
  final String goal;
  final String area;
  final String city;
  final int priceRupees;
  final int trainerPayoutAmount;
  final double? distanceKm;
  final int sessionDurationMinutes;
  final String notes;
  final String status;
  final DateTime expiresAt;
  final DateTime sirenExpiresAt;

  const InstantBookingAlert({
    required this.requestId,
    required this.bookingId,
    this.clientId = '',
    required this.clientFirstName,
    required this.goal,
    required this.area,
    required this.city,
    required this.priceRupees,
    required this.trainerPayoutAmount,
    this.distanceKm,
    this.sessionDurationMinutes = 60,
    this.notes = '',
    this.status = 'PENDING',
    required this.expiresAt,
    required this.sirenExpiresAt,
  });

  String get areaCity =>
      [area.trim(), city.trim()].where((p) => p.isNotEmpty).join(', ');

  bool get isExpired => !expiresAt.isAfter(DateTime.now());

  bool get isSirenActive => sirenExpiresAt.isAfter(DateTime.now()) && !isExpired;

  int get secondsUntilExpiry =>
      expiresAt.difference(DateTime.now()).inSeconds.clamp(0, 9999);

  int get secondsUntilSirenStop =>
      sirenExpiresAt.difference(DateTime.now()).inSeconds.clamp(0, 9999);

  factory InstantBookingAlert.fromMap(
    Map<String, dynamic> map, {
    required String id,
  }) {
    DateTime parseDt(dynamic val, {required DateTime fallback}) {
      if (val is Timestamp) return val.toDate();
      if (val is String) return DateTime.tryParse(val) ?? fallback;
      return fallback;
    }

    final now = DateTime.now();
    return InstantBookingAlert(
      requestId: id,
      bookingId: (map['bookingId'] ?? map['instantGroupId'] ?? '').toString(),
      clientId: (map['clientId'] ?? '').toString(),
      clientFirstName: (map['clientFirstName'] ?? 'Athlete').toString(),
      goal: (map['goal'] ?? 'Personal Training').toString(),
      area: (map['area'] ?? '').toString(),
      city: (map['city'] ?? '').toString(),
      priceRupees: (map['priceRupees'] as num?)?.toInt() ??
          int.tryParse(map['priceRupees']?.toString() ?? '') ??
          999,
      trainerPayoutAmount: (map['trainerPayoutAmount'] as num?)?.toInt() ??
          int.tryParse(map['trainerPayoutAmount']?.toString() ?? '') ??
          849,
      distanceKm: (map['distanceKm'] as num?)?.toDouble() ??
          double.tryParse(map['distanceKm']?.toString() ?? ''),
      sessionDurationMinutes:
          (map['sessionDurationMinutes'] as num?)?.toInt() ?? 60,
      notes: (map['notes'] ?? '').toString(),
      status: (map['status'] ?? 'PENDING').toString().toUpperCase(),
      expiresAt: parseDt(
        map['expiresAt'] ?? map['expiresAtIso'],
        fallback: now.add(const Duration(seconds: 120)),
      ),
      sirenExpiresAt: parseDt(
        map['sirenExpiresAt'] ?? map['sirenExpiresAtIso'],
        fallback: now.add(const Duration(seconds: 60)),
      ),
    );
  }

  factory InstantBookingAlert.fromDocument(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return InstantBookingAlert.fromMap(data, id: doc.id);
  }
}

/// Client-side status snapshot for an active Instant Booking search.
class InstantBookingStatusSnapshot {
  final String bookingId;
  final String status; // SEARCHING_TRAINER, CONFIRMED, EXPIRED, NO_TRAINER_FOUND, CANCELLED_BY_CLIENT
  final String? refundStatus;
  final String? trainerId;
  final String? trainerName;
  final String? trainerPhotoUrl;
  final String goal;
  final String areaCity;
  final int totalPrice;
  final int notifiedCount;
  final DateTime? expiresAt;
  final bool isExactAddressShared;
  final String? exactAddress;

  const InstantBookingStatusSnapshot({
    required this.bookingId,
    required this.status,
    this.refundStatus,
    this.trainerId,
    this.trainerName,
    this.trainerPhotoUrl,
    required this.goal,
    required this.areaCity,
    required this.totalPrice,
    required this.notifiedCount,
    this.expiresAt,
    this.isExactAddressShared = false,
    this.exactAddress,
  });

  bool get isSearching => status == 'SEARCHING_TRAINER';
  bool get isConfirmed => status == 'CONFIRMED';
  bool get isTerminalFailure =>
      status == 'EXPIRED' ||
      status == 'NO_TRAINER_FOUND' ||
      status == 'CANCELLED_BY_CLIENT';

  int get secondsRemaining {
    if (expiresAt == null) return 0;
    return expiresAt!.difference(DateTime.now()).inSeconds.clamp(0, 9999);
  }

  factory InstantBookingStatusSnapshot.fromMap(
    Map<String, dynamic> data, {
    required String bookingId,
  }) {
    final wl = data['workoutLocation'] is Map
        ? Map<String, dynamic>.from(data['workoutLocation'] as Map)
        : const <String, dynamic>{};
    final area = (wl['area'] ?? data['area'] ?? '').toString().trim();
    final city = (wl['city'] ?? data['city'] ?? '').toString().trim();
    final rawExp = data['expiresAt'];
    DateTime? exp;
    if (rawExp is Timestamp) exp = rawExp.toDate();
    if (rawExp is String) exp = DateTime.tryParse(rawExp);

    return InstantBookingStatusSnapshot(
      bookingId: bookingId,
      status: (data['status'] ?? 'SEARCHING_TRAINER').toString().toUpperCase(),
      refundStatus: data['refundStatus']?.toString(),
      trainerId: (data['trainerId']?.toString().isNotEmpty ?? false)
          ? data['trainerId'].toString()
          : (data['assignedTrainerId']?.toString().isNotEmpty ?? false)
              ? data['assignedTrainerId'].toString()
              : null,
      trainerName: data['trainerName']?.toString(),
      trainerPhotoUrl: data['trainerPhotoUrl']?.toString(),
      goal: (data['goal'] ?? data['workoutType'] ?? 'Personal Training').toString(),
      areaCity: [area, city].where((p) => p.isNotEmpty).join(', '),
      totalPrice: (data['totalPrice'] as num?)?.toInt() ?? 999,
      notifiedCount: (data['notifiedCount'] as num?)?.toInt() ?? 0,
      expiresAt: exp,
      isExactAddressShared:
          wl['isExactShared'] == true || data['isExactAddressShared'] == true,
      exactAddress: data['exactAddress']?.toString(),
    );
  }

  factory InstantBookingStatusSnapshot.fromDocument(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return InstantBookingStatusSnapshot.fromMap(data, bookingId: doc.id);
  }
}

/// Pre-defined Instant Booking workout goal chips.
const List<String> kInstantBookingGoals = [
  'Weight Loss',
  'Muscle Gain',
  'Strength Training',
  'Cardio & HIIT',
  'Yoga & Mobility',
  'General Fitness',
];
