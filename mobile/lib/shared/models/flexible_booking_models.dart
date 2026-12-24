import 'package:cloud_firestore/cloud_firestore.dart';

/// A single selected training date + 60-minute (or longer) time window.
class FlexibleDateSlot {
  final String date; // YYYY-MM-DD
  final String startTime; // 24h "HH:mm"
  final String endTime; // 24h "HH:mm"

  const FlexibleDateSlot({
    required this.date,
    required this.startTime,
    required this.endTime,
  });

  Map<String, dynamic> toJson() => {
        'date': date,
        'startTime': startTime,
        'endTime': endTime,
      };

  factory FlexibleDateSlot.fromMap(Map<String, dynamic> map) {
    return FlexibleDateSlot(
      date: map['date']?.toString() ?? '',
      startTime: map['startTime']?.toString() ?? '07:00',
      endTime: map['endTime']?.toString() ?? '08:00',
    );
  }

  static String format24hTo12h(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length != 2) return hhmm;
    final h = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    final period = h >= 12 ? 'PM' : 'AM';
    final displayH = h == 0 ? 12 : (h > 12 ? h - 12 : h);
    return '$displayH:${m.toString().padLeft(2, '0')} $period';
  }

  String get displayTimeRange =>
      '${format24hTo12h(startTime)} – ${format24hTo12h(endTime)}';

  String get displayDate {
    final parts = date.split('-');
    if (parts.length != 3) return date;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return date;
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '$d ${months[(m - 1).clamp(0, 11)]} $y';
  }
}

/// Result returned by `searchMatchingTrainers` Cloud Function.
class MatchedTrainerModel {
  final String trainerId;
  final String displayName;
  final String? photoUrl;
  final List<String> specialties;
  final double experienceYears;
  final double ratingAvg;
  final int totalReviews;
  final int pricePerSession;
  final int totalPrice;
  final int sessionsCount;
  final String? bio;
  final String? cityId;
  final double? distanceKm;
  final double rankingScore;

  const MatchedTrainerModel({
    required this.trainerId,
    required this.displayName,
    this.photoUrl,
    this.specialties = const [],
    required this.experienceYears,
    required this.ratingAvg,
    required this.totalReviews,
    required this.pricePerSession,
    required this.totalPrice,
    required this.sessionsCount,
    this.bio,
    this.cityId,
    this.distanceKm,
    this.rankingScore = 0,
  });

  factory MatchedTrainerModel.fromMap(Map<dynamic, dynamic> map) {
    return MatchedTrainerModel(
      trainerId: map['trainerId']?.toString() ?? '',
      displayName: map['displayName']?.toString() ?? 'Personal Trainer',
      photoUrl: map['photoUrl'] as String?,
      specialties: (map['specialties'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      experienceYears: (map['experienceYears'] as num?)?.toDouble() ?? 0,
      ratingAvg: (map['ratingAvg'] as num?)?.toDouble() ?? 5.0,
      totalReviews: (map['totalReviews'] as num?)?.toInt() ?? 0,
      pricePerSession: (map['pricePerSession'] as num?)?.toInt() ?? 500,
      totalPrice: (map['totalPrice'] as num?)?.toInt() ?? 500,
      sessionsCount: (map['sessionsCount'] as num?)?.toInt() ?? 1,
      bio: map['bio'] as String?,
      cityId: map['cityId'] as String?,
      distanceKm: (map['distanceKm'] as num?)?.toDouble(),
      rankingScore: (map['rankingScore'] as num?)?.toDouble() ?? 0,
    );
  }

  String get primarySpecialty =>
      specialties.isNotEmpty ? specialties.first : 'Personal Training';

  String get experienceText =>
      '${experienceYears % 1 == 0 ? experienceYears.toInt() : experienceYears.toStringAsFixed(1)}+ yrs';
}

/// Parent flexible multi-date booking (`bookings/{bookingId}`).
class FlexibleBookingModel {
  final String id;
  final String bookingMode; // DIRECT | QUICK_MATCH
  final String status; // PENDING | ACCEPTED_AWAITING_PAYMENT | CONFIRMED | DECLINED | EXPIRED | COMPLETED | CANCELLED
  final String paymentStatus; // UNPAID | PAID
  final String clientId;
  final String clientName;
  final String trainerId;
  final String? trainerName;
  final String? trainerPhotoUrl;
  final String goal;
  final String gymName;
  final String? gymArea;
  final String gymAddress;
  final List<FlexibleDateSlot> requestedSlots;
  final int sessionsCount;
  final int completedSessionsCount;
  final int cancelledSessionsCount;
  final int? pricePerSession;
  final int? totalPrice;
  final int estimatedMinTotal;
  final int estimatedMaxTotal;
  final String currency;
  final String? notes;
  final DateTime? requestExpiresAt;
  final DateTime? paymentDueAt;
  final DateTime? createdAt;
  final String? cancellationReason;

  const FlexibleBookingModel({
    required this.id,
    required this.bookingMode,
    required this.status,
    required this.paymentStatus,
    required this.clientId,
    required this.clientName,
    required this.trainerId,
    this.trainerName,
    this.trainerPhotoUrl,
    required this.goal,
    required this.gymName,
    this.gymArea,
    required this.gymAddress,
    this.requestedSlots = const [],
    required this.sessionsCount,
    this.completedSessionsCount = 0,
    this.cancelledSessionsCount = 0,
    this.pricePerSession,
    this.totalPrice,
    this.estimatedMinTotal = 0,
    this.estimatedMaxTotal = 0,
    this.currency = 'INR',
    this.notes,
    this.requestExpiresAt,
    this.paymentDueAt,
    this.createdAt,
    this.cancellationReason,
  });

  static DateTime? _parseTs(dynamic val) {
    if (val is Timestamp) return val.toDate();
    if (val is String) return DateTime.tryParse(val);
    return null;
  }

  factory FlexibleBookingModel.fromDocument(DocumentSnapshot doc) {
    final map = doc.data() as Map<String, dynamic>? ?? {};
    final slots = (map['requestedSlots'] as List<dynamic>?)
            ?.map((e) => FlexibleDateSlot.fromMap(Map<String, dynamic>.from(e as Map)))
            .toList() ??
        const [];
    return FlexibleBookingModel(
      id: doc.id,
      bookingMode: map['bookingMode']?.toString() ?? 'DIRECT',
      status: map['status']?.toString() ?? 'PENDING',
      paymentStatus: map['paymentStatus']?.toString() ?? 'UNPAID',
      clientId: map['clientId']?.toString() ?? '',
      clientName: map['clientName']?.toString() ?? 'Athlete',
      trainerId: map['trainerId']?.toString() ?? '',
      trainerName: map['trainerName'] as String?,
      trainerPhotoUrl: map['trainerPhotoUrl'] as String?,
      goal: map['goal']?.toString() ?? map['workoutType']?.toString() ?? '',
      gymName: map['gymName']?.toString() ?? '',
      gymArea: map['gymArea'] as String?,
      gymAddress: map['gymAddress']?.toString() ?? '',
      requestedSlots: slots,
      sessionsCount: (map['sessionsCount'] as num?)?.toInt() ?? slots.length,
      completedSessionsCount: (map['completedSessionsCount'] as num?)?.toInt() ?? 0,
      cancelledSessionsCount: (map['cancelledSessionsCount'] as num?)?.toInt() ?? 0,
      pricePerSession: (map['pricePerSession'] as num?)?.toInt(),
      totalPrice: (map['totalPrice'] as num?)?.toInt(),
      estimatedMinTotal: (map['estimatedMinTotal'] as num?)?.toInt() ?? 0,
      estimatedMaxTotal: (map['estimatedMaxTotal'] as num?)?.toInt() ?? 0,
      currency: map['currency']?.toString() ?? 'INR',
      notes: map['notes'] as String?,
      requestExpiresAt: _parseTs(map['requestExpiresAt']),
      paymentDueAt: _parseTs(map['paymentDueAt']),
      createdAt: _parseTs(map['createdAt']),
      cancellationReason: map['cancellationReason'] as String?,
    );
  }

  String get statusLabel {
    switch (status) {
      case 'PENDING':
        return 'Pending';
      case 'ACCEPTED_AWAITING_PAYMENT':
        return 'Accepted · Pay Now';
      case 'CONFIRMED':
        return 'Confirmed';
      case 'DECLINED':
        return 'Declined';
      case 'EXPIRED':
        return 'Expired';
      case 'COMPLETED':
        return 'Completed';
      case 'CANCELLED':
        return 'Cancelled';
      default:
        return status;
    }
  }
}

/// Individual session doc (`bookings/{bookingId}/sessions/{sessionId}`).
class BookingSessionModel {
  final String id;
  final String bookingId;
  final String clientId;
  final String trainerId;
  final String date;
  final String startTime;
  final String endTime;
  final DateTime? sessionDate;
  final String status; // PENDING | ACCEPTED_AWAITING_PAYMENT | CONFIRMED | TRAINER_MARKED_COMPLETE | COMPLETED | CANCELLED | DECLINED | EXPIRED
  final String paymentStatus;
  final int? unitPrice;
  final String gymName;
  final String? gymArea;
  final String gymAddress;
  final int? refundAmount;
  final String? refundStatus;
  final bool reviewSubmitted;
  final DateTime? autoConfirmAt;

  const BookingSessionModel({
    required this.id,
    required this.bookingId,
    required this.clientId,
    required this.trainerId,
    required this.date,
    required this.startTime,
    required this.endTime,
    this.sessionDate,
    required this.status,
    required this.paymentStatus,
    this.unitPrice,
    required this.gymName,
    this.gymArea,
    required this.gymAddress,
    this.refundAmount,
    this.refundStatus,
    this.reviewSubmitted = false,
    this.autoConfirmAt,
  });

  factory BookingSessionModel.fromDocument(DocumentSnapshot doc) {
    final map = doc.data() as Map<String, dynamic>? ?? {};
    return BookingSessionModel(
      id: doc.id,
      bookingId: map['bookingId']?.toString() ?? '',
      clientId: map['clientId']?.toString() ?? '',
      trainerId: map['trainerId']?.toString() ?? '',
      date: map['date']?.toString() ?? '',
      startTime: map['startTime']?.toString() ?? '07:00',
      endTime: map['endTime']?.toString() ?? '08:00',
      sessionDate: FlexibleBookingModel._parseTs(map['sessionDate']),
      status: map['status']?.toString() ?? 'PENDING',
      paymentStatus: map['paymentStatus']?.toString() ?? 'UNPAID',
      unitPrice: (map['unitPrice'] as num?)?.toInt(),
      gymName: map['gymName']?.toString() ?? '',
      gymArea: map['gymArea'] as String?,
      gymAddress: map['gymAddress']?.toString() ?? '',
      refundAmount: (map['refundAmount'] as num?)?.toInt(),
      refundStatus: map['refundStatus'] as String?,
      reviewSubmitted: map['reviewSubmitted'] as bool? ?? false,
      autoConfirmAt: FlexibleBookingModel._parseTs(map['autoConfirmAt']),
    );
  }

  FlexibleDateSlot get slot => FlexibleDateSlot(
        date: date,
        startTime: startTime,
        endTime: endTime,
      );

  String get statusLabel {
    switch (status) {
      case 'PENDING':
        return 'Pending';
      case 'ACCEPTED_AWAITING_PAYMENT':
        return 'Awaiting Payment';
      case 'CONFIRMED':
        return 'Confirmed';
      case 'TRAINER_MARKED_COMPLETE':
        return 'Confirm Completion';
      case 'COMPLETED':
        return 'Completed';
      case 'CANCELLED':
        return 'Cancelled';
      case 'DECLINED':
        return 'Declined';
      case 'EXPIRED':
        return 'Expired';
      default:
        return status;
    }
  }
}

/// Trainer inbox request (`booking_requests/{requestId}`).
class BookingRequestModel {
  final String id;
  final String bookingId;
  final String bookingMode;
  final String trainerId;
  final String clientId;
  final String clientName;
  final String? clientPhotoUrl;
  final String goal;
  final String gymName;
  final String? gymArea;
  final String gymAddress;
  final double? distanceKm;
  final List<FlexibleDateSlot> dates;
  final int sessionsCount;
  final int pricePerSession;
  final int totalPrice;
  final int platformFeeAmount;
  final int trainerEarnings;
  final String status; // PENDING | ACCEPTED | DECLINED | EXPIRED | CANCELLED_OTHER_ACCEPTED | CANCELLED
  final String? notes;
  final DateTime? expiresAt;
  final DateTime? createdAt;

  const BookingRequestModel({
    required this.id,
    required this.bookingId,
    required this.bookingMode,
    required this.trainerId,
    required this.clientId,
    required this.clientName,
    this.clientPhotoUrl,
    required this.goal,
    required this.gymName,
    this.gymArea,
    required this.gymAddress,
    this.distanceKm,
    this.dates = const [],
    required this.sessionsCount,
    required this.pricePerSession,
    required this.totalPrice,
    required this.platformFeeAmount,
    required this.trainerEarnings,
    required this.status,
    this.notes,
    this.expiresAt,
    this.createdAt,
  });

  factory BookingRequestModel.fromDocument(DocumentSnapshot doc) {
    final map = doc.data() as Map<String, dynamic>? ?? {};
    final dates = (map['dates'] as List<dynamic>?)
            ?.map((e) => FlexibleDateSlot.fromMap(Map<String, dynamic>.from(e as Map)))
            .toList() ??
        const [];
    return BookingRequestModel(
      id: doc.id,
      bookingId: map['bookingId']?.toString() ?? '',
      bookingMode: map['bookingMode']?.toString() ?? 'DIRECT',
      trainerId: map['trainerId']?.toString() ?? '',
      clientId: map['clientId']?.toString() ?? '',
      clientName: map['clientName']?.toString() ?? 'Athlete',
      clientPhotoUrl: map['clientPhotoUrl'] as String?,
      goal: map['goal']?.toString() ?? '',
      gymName: map['gymName']?.toString() ?? '',
      gymArea: map['gymArea'] as String?,
      gymAddress: map['gymAddress']?.toString() ?? '',
      distanceKm: (map['distanceKm'] as num?)?.toDouble(),
      dates: dates,
      sessionsCount: (map['sessionsCount'] as num?)?.toInt() ?? dates.length,
      pricePerSession: (map['pricePerSession'] as num?)?.toInt() ?? 0,
      totalPrice: (map['totalPrice'] as num?)?.toInt() ?? 0,
      platformFeeAmount: (map['platformFeeAmount'] as num?)?.toInt() ?? 0,
      trainerEarnings: (map['trainerEarnings'] as num?)?.toInt() ?? 0,
      status: map['status']?.toString() ?? 'PENDING',
      notes: map['notes'] as String?,
      expiresAt: FlexibleBookingModel._parseTs(map['expiresAt']),
      createdAt: FlexibleBookingModel._parseTs(map['createdAt']),
    );
  }

  bool get isExpired =>
      expiresAt != null && expiresAt!.isBefore(DateTime.now());
}

/// Payable trainer earning row (`trainer_earnings/{earningId}`).
class FlexibleEarningItem {
  final String id;
  final String bookingId;
  final String sessionId;
  final String clientName;
  final String dateKey;
  final int grossAmount;
  final int platformFeeAmount;
  final int netPayoutAmount;
  final String status; // PAYABLE | PAID

  const FlexibleEarningItem({
    required this.id,
    required this.bookingId,
    required this.sessionId,
    required this.clientName,
    required this.dateKey,
    required this.grossAmount,
    required this.platformFeeAmount,
    required this.netPayoutAmount,
    required this.status,
  });

  factory FlexibleEarningItem.fromDocument(DocumentSnapshot doc) {
    final map = doc.data() as Map<String, dynamic>? ?? {};
    return FlexibleEarningItem(
      id: doc.id,
      bookingId: map['bookingId']?.toString() ?? '',
      sessionId: map['sessionId']?.toString() ?? '',
      clientName: map['clientName']?.toString() ?? 'Athlete',
      dateKey: map['dateKey']?.toString() ?? '',
      grossAmount: (map['grossAmount'] as num?)?.toInt() ?? 0,
      platformFeeAmount: (map['platformFeeAmount'] as num?)?.toInt() ?? 0,
      netPayoutAmount: (map['netPayoutAmount'] as num?)?.toInt() ?? 0,
      status: map['status']?.toString() ?? 'PAYABLE',
    );
  }
}
