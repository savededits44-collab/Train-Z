import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import '../core/constants/firestore_collections.dart';
import '../core/utils/stream_helpers.dart';
import '../shared/models/flexible_booking_models.dart';

/// Server-backed service for the flexible multi-date booking flow.
/// All sensitive operations (matching, slot holds, accept/decline, payments,
/// refunds, session completion, reviews) execute strictly in Cloud Functions.
/// Firestore is used only for real-time read streams.
class FlexibleBookingService extends ChangeNotifier {
  FlexibleBookingService._internal();
  static final FlexibleBookingService instance = FlexibleBookingService._internal();

  FirebaseFunctions get _functions => FirebaseFunctions.instance;
  FirebaseFirestore get _firestore => FirebaseFirestore.instance;

  Future<Map<String, dynamic>> _call(
    String name,
    Map<String, dynamic> payload,
  ) async {
    final callable = _functions.httpsCallable(name);
    final result = await callable.call(payload);
    final data = result.data;
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return <String, dynamic>{};
  }

  /// Searches approved trainers free on ALL selected date+slot pairs.
  /// Never filters by gym — any trainer can train at any gym.
  Future<List<MatchedTrainerModel>> searchMatchingTrainers({
    required String goal,
    required List<FlexibleDateSlot> dates,
    required int minBudget,
    required int maxBudget,
    String? cityId,
    double? gymLat,
    double? gymLng,
  }) async {
    final data = await _call('searchMatchingTrainers', {
      'goal': goal,
      'dates': dates.map((d) => d.toJson()).toList(),
      'minBudget': minBudget,
      'maxBudget': maxBudget,
      'cityId': ?cityId,
      'gymLat': ?gymLat,
      'gymLng': ?gymLng,
    });
    final list = data['trainers'] as List<dynamic>? ?? const [];
    return list
        .map((e) => MatchedTrainerModel.fromMap(e as Map))
        .toList();
  }

  /// Creates either a DIRECT request (1 trainer) or QUICK_MATCH request (top 3–5).
  Future<Map<String, dynamic>> createBookingRequest({
    required String mode, // 'DIRECT' | 'QUICK_MATCH'
    String? trainerId,
    List<String>? trainerIds,
    required String goal,
    String? gymId,
    required String gymName,
    String? gymArea,
    required String gymAddress,
    double? gymLat,
    double? gymLng,
    String? cityId,
    required List<FlexibleDateSlot> dates,
    required int minBudget,
    required int maxBudget,
    String? notes,
  }) async {
    return await _call('createFlexibleBookingRequest', {
      'mode': mode,
      'trainerId': ?trainerId,
      'trainerIds': ?trainerIds,
      'goal': goal,
      'gymId': ?gymId,
      'gymName': gymName,
      'gymArea': ?gymArea,
      'gymAddress': gymAddress,
      'gymLat': ?gymLat,
      'gymLng': ?gymLng,
      'cityId': ?cityId,
      'dates': dates.map((d) => d.toJson()).toList(),
      'minBudget': minBudget,
      'maxBudget': maxBudget,
      'notes': ?notes,
    });
  }

  /// Trainer responds ACCEPT or DECLINE inside a Firestore transaction on the server.
  Future<Map<String, dynamic>> respondToRequest({
    required String requestId,
    required String action, // 'ACCEPT' | 'DECLINE'
    String? reason,
  }) async {
    return await _call('respondToBookingRequest', {
      'requestId': requestId,
      'action': action,
      'reason': ?reason,
    });
  }

  /// Creates an authoritative Razorpay order for an accepted flexible booking.
  Future<Map<String, dynamic>> createRazorpayOrder({
    required String bookingId,
  }) async {
    return await _call('createBookingRazorpayOrder', {
      'bookingId': bookingId,
    });
  }

  /// Strictly verifies Razorpay HMAC signature in Cloud Functions (zero client trust).
  Future<Map<String, dynamic>> verifyRazorpayPayment({
    required String paymentDocId,
    required String razorpayOrderId,
    required String razorpayPaymentId,
    required String razorpaySignature,
    String? paymentMethod,
  }) async {
    return await _call('verifyBookingRazorpayPayment', {
      'paymentDocId': paymentDocId,
      'razorpayOrderId': razorpayOrderId,
      'razorpayPaymentId': razorpayPaymentId,
      'razorpaySignature': razorpaySignature,
      'paymentMethod': ?paymentMethod,
    });
  }

  /// Cancels an unpaid booking or a single confirmed session per policy (24h full refund).
  Future<Map<String, dynamic>> cancelSession({
    required String bookingId,
    String? sessionId,
    String? reason,
  }) async {
    return await _call('cancelFlexibleBookingSession', {
      'bookingId': bookingId,
      'sessionId': ?sessionId,
      'reason': ?reason,
    });
  }

  /// Trainer marks an individual confirmed session complete (starts 24h auto-confirm timer).
  Future<Map<String, dynamic>> markSessionCompleteByTrainer({
    required String bookingId,
    required String sessionId,
  }) async {
    return await _call('markFlexibleSessionCompletedByTrainer', {
      'bookingId': bookingId,
      'sessionId': sessionId,
    });
  }

  /// Client confirms session completion (immediately marks trainer earning PAYABLE).
  Future<Map<String, dynamic>> confirmSessionByClient({
    required String bookingId,
    required String sessionId,
  }) async {
    return await _call('confirmFlexibleSessionCompletionByClient', {
      'bookingId': bookingId,
      'sessionId': sessionId,
    });
  }

  /// Client submits a verified rating & review for a completed session.
  Future<Map<String, dynamic>> submitReview({
    required String bookingId,
    required String sessionId,
    required double rating,
    required String comment,
  }) async {
    return await _call('submitFlexibleSessionReview', {
      'bookingId': bookingId,
      'sessionId': sessionId,
      'rating': rating,
      'comment': comment,
    });
  }

  // ── Real-time Read Streams ─────────────────────────────────────────────────

  Stream<FlexibleBookingModel?> streamBooking(String bookingId) {
    if (bookingId.trim().isEmpty) return replayValueStream(null);
    final docRef = _firestore
        .collection(FirestoreCollections.bookings)
        .doc(bookingId);
    return createReplayBroadcastStream(() {
      return docRef
          .snapshots()
          .map((doc) => doc.exists ? FlexibleBookingModel.fromDocument(doc) : null);
    });
  }

  Stream<List<FlexibleBookingModel>> streamClientFlexibleBookings(String clientId) {
    if (clientId.trim().isEmpty) return replayValueStream(const []);
    final query = _firestore
        .collection(FirestoreCollections.bookings)
        .where('clientId', isEqualTo: clientId);
    return createReplayBroadcastStream(() {
      return query.snapshots().map((snap) {
        final list = snap.docs
            .where((d) => (d.data()['flowType'] == 'FLEXIBLE_MULTI_DATE'))
            .map((d) => FlexibleBookingModel.fromDocument(d))
            .toList();
        list.sort((a, b) => (b.createdAt ?? DateTime(2000)).compareTo(a.createdAt ?? DateTime(2000)));
        return list;
      });
    });
  }

  Stream<List<BookingSessionModel>> streamBookingSessions(String bookingId) {
    if (bookingId.trim().isEmpty) return replayValueStream(const []);
    final query = _firestore
        .collection(FirestoreCollections.bookings)
        .doc(bookingId)
        .collection(FirestoreCollections.bookingSessions)
        .orderBy('date');
    return createReplayBroadcastStream(() {
      return query.snapshots().map((snap) =>
          snap.docs.map((d) => BookingSessionModel.fromDocument(d)).toList());
    });
  }

  Stream<List<BookingRequestModel>> streamTrainerRequests(String trainerId) {
    if (trainerId.trim().isEmpty) return replayValueStream(const []);
    final query = _firestore
        .collection(FirestoreCollections.bookingRequests)
        .where('trainerId', isEqualTo: trainerId);
    return createReplayBroadcastStream(() {
      return query.snapshots().map((snap) {
        final list = snap.docs
            .map((d) => BookingRequestModel.fromDocument(d))
            .toList();
        list.sort((a, b) => (b.createdAt ?? DateTime(2000)).compareTo(a.createdAt ?? DateTime(2000)));
        return list;
      });
    });
  }

  Stream<List<FlexibleEarningItem>> streamTrainerFlexibleEarnings(String trainerId) {
    if (trainerId.trim().isEmpty) return replayValueStream(const []);
    final query = _firestore
        .collection(FirestoreCollections.trainerEarnings)
        .where('trainerId', isEqualTo: trainerId);
    return createReplayBroadcastStream(() {
      return query.snapshots().map((snap) => snap.docs
          .where((d) => d.data()['flowType'] == 'FLEXIBLE_MULTI_DATE')
          .map((d) => FlexibleEarningItem.fromDocument(d))
          .toList());
    });
  }
}
