import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../core/constants/firestore_collections.dart';
import '../core/errors/app_exceptions.dart';
import '../shared/models/booking_model.dart';
import '../shared/models/user_model.dart';
import 'client_package_service.dart';
import 'trainer_profile_service.dart';

/// Singleton service providing real-time, live booking synchronization
/// between Clients and Trainers.
class BookingService extends ChangeNotifier {
  static final BookingService _instance = BookingService._internal();
  static BookingService get instance => _instance;

  FirebaseFirestore? _firestoreInstance;
  FirebaseFirestore? get _firestore {
    try {
      _firestoreInstance ??= FirebaseFirestore.instance;
      return _firestoreInstance;
    } catch (_) {
      return null;
    }
  }
  StreamSubscription<QuerySnapshot>? _clientSub;
  StreamSubscription<QuerySnapshot>? _trainerSub;
  StreamSubscription<User?>? _authSub;

  final List<BookingModel> _bookings = [];
  final StreamController<List<BookingModel>> _streamController =
      StreamController<List<BookingModel>>.broadcast();

  BookingService._internal() {
    _initFirestoreListener();
    _initAuthListener();
  }

  void _initAuthListener() {
    try {
      _authSub = FirebaseAuth.instance.authStateChanges().listen((user) {
        if (user != null) {
          _initFirestoreListener();
        } else {
          clearBookings();
        }
      });
    } catch (e) {
      debugPrint('Notice: FirebaseAuth not active in tests: $e');
    }
  }

  Stream<List<BookingModel>> get stream => _streamController.stream;
  Stream<List<BookingModel>> get streamBookings => _streamController.stream;
  List<BookingModel> get allBookings => List.unmodifiable(_bookings);

  List<BookingModel> get pendingBookings => _bookings.where((b) {
        if (b.status == BookingStatus.pending) return true;
        if (b.status == BookingStatus.reserved && !b.isReservationExpired) return true;
        return false;
      }).toList();

  List<BookingModel> get confirmedBookings =>
      _bookings.where((b) => b.status == BookingStatus.confirmed).toList();

  /// Scoped query helpers for a specific trainer strictly isolating trainer data
  List<BookingModel> bookingsForTrainer(String trainerId) {
    if (trainerId.isEmpty) return const [];
    return _bookings.where((b) => b.trainerId == trainerId).toList();
  }

  List<BookingModel> pendingBookingsForTrainer(String trainerId) {
    if (trainerId.isEmpty) return const [];
    return _bookings.where((b) {
      if (b.trainerId != trainerId) return false;
      if (b.status == BookingStatus.pending) return true;
      if (b.status == BookingStatus.reserved && !b.isReservationExpired) return true;
      return false;
    }).toList();
  }

  List<BookingModel> confirmedBookingsForTrainer(String trainerId) {
    if (trainerId.isEmpty) return const [];
    return _bookings.where((b) => b.trainerId == trainerId && b.status == BookingStatus.confirmed).toList();
  }

  List<BookingModel> upcomingBookingsForTrainer(String trainerId) {
    if (trainerId.isEmpty) return const [];
    final now = DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day);
    final list = _bookings.where((b) =>
      b.trainerId == trainerId &&
      b.status == BookingStatus.confirmed &&
      !b.sessionDate.isBefore(startOfToday)
    ).toList();
    list.sort((a, b) => a.sessionDate.compareTo(b.sessionDate));
    return list;
  }

  /// Scoped query helpers for a specific client
  List<BookingModel> bookingsForClient(String clientId) {
    if (clientId.isEmpty) return const [];
    return _bookings.where((b) => b.clientId == clientId).toList();
  }

  List<BookingModel> pendingBookingsForClient(String clientId) {
    if (clientId.isEmpty) return const [];
    return _bookings.where((b) => b.clientId == clientId && b.status == BookingStatus.pending).toList();
  }

  List<BookingModel> reservedBookingsForClient(String clientId) {
    if (clientId.isEmpty) return const [];
    return _bookings.where((b) => b.clientId == clientId && b.status == BookingStatus.reserved && !b.isReservationExpired).toList();
  }

  List<BookingModel> todaySessionsForTrainer(String trainerId) {
    if (trainerId.isEmpty) return const [];
    final now = DateTime.now();
    return _bookings.where((b) {
      if (b.trainerId != trainerId) return false;
      if (b.status != BookingStatus.confirmed && b.status != BookingStatus.completed) return false;
      return b.sessionDate.year == now.year &&
             b.sessionDate.month == now.month &&
             b.sessionDate.day == now.day;
    }).toList();
  }

  List<BookingModel> completedBookingsForTrainer(String trainerId) {
    if (trainerId.isEmpty) return const [];
    final list = _bookings.where((b) => b.trainerId == trainerId && b.status == BookingStatus.completed).toList();
    list.sort((a, b) => b.sessionDate.compareTo(a.sessionDate));
    return list;
  }

  List<BookingModel> cancelledBookingsForTrainer(String trainerId) {
    if (trainerId.isEmpty) return const [];
    final list = _bookings.where((b) => b.trainerId == trainerId && b.isCancelled).toList();
    list.sort((a, b) => b.sessionDate.compareTo(a.sessionDate));
    return list;
  }

  /// Scoped live stream of bookings for a specific trainer
  Stream<List<BookingModel>> streamBookingsForTrainer(String trainerId) {
    if (trainerId.isEmpty) return Stream.value([]);
    final firestore = _firestore;
    if (firestore != null) {
      return firestore
          .collection(FirestoreCollections.bookings)
          .where('trainerId', isEqualTo: trainerId)
          .snapshots()
          .map((snapshot) {
        final list = snapshot.docs.map((doc) => BookingModel.fromDocument(doc)).toList();
        list.sort((a, b) => a.sessionDate.compareTo(b.sessionDate));
        return list;
      }).handleError((err) {
        debugPrint('Notice: Error streaming trainer bookings: $err');
        return bookingsForTrainer(trainerId);
      });
    }
    return _streamController.stream.map((_) => bookingsForTrainer(trainerId));
  }

  int activeClientsCountForTrainer(String trainerId) {
    if (trainerId.isEmpty) return 0;
    final relevant = _bookings.where((b) =>
      b.trainerId == trainerId &&
      (b.status == BookingStatus.confirmed || b.status == BookingStatus.completed)
    );
    return relevant.map((b) => b.clientId.isNotEmpty ? b.clientId : b.displayClientName).toSet().length;
  }

  int earningsForTrainer(String trainerId) {
    if (trainerId.isEmpty) return 0;
    final sessions = _bookings.where((b) =>
      b.trainerId == trainerId &&
      (b.status == BookingStatus.confirmed || b.status == BookingStatus.completed)
    );
    int total = 0;
    for (final s in sessions) {
      if (s.packagePrice != null && s.packagePrice! > 0) {
        if (s.totalSessions != null && s.totalSessions! > 0) {
          final sessionRate = (s.packagePrice! / s.totalSessions!).round();
          total += (s.sessionsCompleted ?? 1) * sessionRate;
        } else {
          total += s.packagePrice!;
        }
      } else {
        total += TrainerProfileService.instance.hourlyRate;
      }
    }
    return total;
  }

  /// Confirmed or completed sessions scheduled for today
  List<BookingModel> get todayConfirmedBookings {
    final now = DateTime.now();
    return _bookings.where((b) {
      if (b.status != BookingStatus.confirmed && b.status != BookingStatus.completed) {
        return false;
      }
      return b.sessionDate.year == now.year &&
             b.sessionDate.month == now.month &&
             b.sessionDate.day == now.day;
    }).toList();
  }

  /// Real-time today's income earned from today's confirmed/completed sessions
  int get todaysIncome {
    final rate = TrainerProfileService.instance.hourlyRate;
    return todayConfirmedBookings.length * rate;
  }

  List<BookingModel> get historyBookings => _bookings
      .where((b) =>
          b.status == BookingStatus.completed ||
          b.status == BookingStatus.rejected ||
          b.status == BookingStatus.cancelledClientEarly ||
          b.status == BookingStatus.cancelledClientLate ||
          b.status == BookingStatus.cancelledTrainer)
      .toList();

  void _initFirestoreListener() {
    if (_firestore == null) return;
    _cancelFirestoreSubs();
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        clearBookings();
        return;
      }
      final uid = user.uid;
      if (uid.isEmpty) return;

      // Scoped Client bookings listener (satisfies rule: resource.data.clientId == request.auth.uid)
      _clientSub = _firestore!
          .collection(FirestoreCollections.bookings)
          .where('clientId', isEqualTo: uid)
          .snapshots()
          .listen(
        _handleSnapshot,
        onError: (err) {
          debugPrint('Notice: BookingService client stream notice: $err');
        },
      );

      // Scoped Trainer bookings listener (satisfies rule: resource.data.trainerId == request.auth.uid)
      _trainerSub = _firestore!
          .collection(FirestoreCollections.bookings)
          .where('trainerId', isEqualTo: uid)
          .snapshots()
          .listen(
        _handleSnapshot,
        onError: (err) {
          debugPrint('Notice: BookingService trainer stream notice: $err');
        },
      );
    } catch (e) {
      debugPrint('Notice: Firestore not connected yet, using live reactive memory stream: $e');
    }
  }

  void _handleSnapshot(QuerySnapshot snapshot) {
    bool changed = false;
    for (final change in snapshot.docChanges) {
      final doc = change.doc;
      final item = BookingModel.fromDocument(doc);
      final index = _bookings.indexWhere((b) => b.id == item.id);

      if (change.type == DocumentChangeType.removed) {
        if (index >= 0) {
          _bookings.removeAt(index);
          changed = true;
        }
      } else {
        if (index >= 0) {
          _bookings[index] = item;
          changed = true;
        } else {
          _bookings.insert(0, item);
          changed = true;
        }
      }
    }
    if (changed) {
      _notify();
    }
  }

  void _cancelFirestoreSubs() {
    _clientSub?.cancel();
    _clientSub = null;
    _trainerSub?.cancel();
    _trainerSub = null;
  }

  /// Clears in-memory bookings and active subscriptions on user sign-out to prevent data leaks
  void clearBookings() {
    _cancelFirestoreSubs();
    _bookings.clear();
    _notify();
  }

  /// Add or update booking in real-time memory and broadcast to all trainer screens immediately
  void addOrUpdateBooking(BookingModel booking) {
    final index = _bookings.indexWhere((b) => b.id == booking.id);
    if (index >= 0) {
      _bookings[index] = booking;
    } else {
      _bookings.insert(0, booking);
    }
    _notify();
  }

  /// Reset in-memory bookings for tests
  @visibleForTesting
  void resetForTest() {
    _bookings.clear();
    _notify();
  }

  void _notify() {
    _streamController.add(List.unmodifiable(_bookings));
    notifyListeners();
  }

  /// Client creates a new booking request in real-time
  Future<BookingModel> createBookingRequest({
    required String clientName,
    required String clientPhone,
    required DateTime sessionDate,
    required String startTime,
    required String endTime,
    required String workoutType,
    required String meetingLocation,
    String? gymId,
    String? gymName,
    String? gymAddress,
    double? gymLat,
    double? gymLng,
    String? gymMapsUrl,
    double? trainerTravelDistanceKm,
    Map<String, dynamic>? workoutLocation,
    String? packageId,
    int? packagePrice,
    int? sessionsCount,
    int? validityDays,
    String? notes,
    String? trainerId,
    String? clientId,
    Gender clientGender = Gender.male,
    Gender trainerGender = Gender.male,
  }) async {
    final usesSavedWorkoutLocation = workoutLocation != null &&
        (workoutLocation['addressId']?.toString().trim().isNotEmpty ?? false);

    if (!usesSavedWorkoutLocation &&
        (isProhibitedTrainingLocation(meetingLocation) ||
            (gymName != null && isProhibitedTrainingLocation(gymName)) ||
            (gymAddress != null && isProhibitedTrainingLocation(gymAddress)))) {
      throw const LocationPolicyException(
        'All TRAIN Z personal training sessions take place exclusively at commercial gyms.',
      );
    }

    final now = DateTime.now();
    final newId = 'book_${now.millisecondsSinceEpoch}';
    final publicAreaCity = usesSavedWorkoutLocation
        ? [
            (workoutLocation['area'] ?? '').toString().trim(),
            (workoutLocation['city'] ?? '').toString().trim(),
          ].where((e) => e.isNotEmpty).join(', ')
        : '';
    final effectiveLocationLabel = usesSavedWorkoutLocation
        ? (publicAreaCity.isNotEmpty ? publicAreaCity : meetingLocation.trim())
        : ((gymName != null && gymName.trim().isNotEmpty)
            ? gymName.trim()
            : meetingLocation.trim());

    final booking = BookingModel(
      id: newId,
      clientId: clientId ?? 'client_${now.millisecondsSinceEpoch}',
      trainerId: trainerId ?? 'trainer_active',
      clientGender: clientGender,
      trainerGender: trainerGender,
      clientName: clientName.trim(),
      clientPhone: clientPhone.trim(),
      workoutType: workoutType.trim(),
      sessionDate: sessionDate,
      startTime: startTime,
      endTime: endTime,
      gymId: usesSavedWorkoutLocation ? null : gymId,
      gymName: usesSavedWorkoutLocation ? null : effectiveLocationLabel,
      gymAddress: usesSavedWorkoutLocation ? null : gymAddress?.trim(),
      // Do not persist exact coordinates on the booking doc before payment confirmation.
      gymLat: usesSavedWorkoutLocation ? null : gymLat,
      gymLng: usesSavedWorkoutLocation ? null : gymLng,
      gymMapsUrl: usesSavedWorkoutLocation ? null : gymMapsUrl,
      trainerTravelDistanceKm: trainerTravelDistanceKm,
      workoutLocation: usesSavedWorkoutLocation
          ? {
              'addressId': workoutLocation['addressId'],
              'label': workoutLocation['label'],
              'area': workoutLocation['area'],
              'city': workoutLocation['city'],
              'isExactShared': false,
            }
          : null,
      meetingLocation: effectiveLocationLabel,
      packageId: packageId,
      planId: packageId,
      packagePrice: packagePrice,
      sessionsCount: sessionsCount,
      validityDays: validityDays,
      notes: notes?.trim(),
      status: BookingStatus.pending,
      paymentStatus: PaymentStatus.pending,
      createdAt: now,
      updatedAt: now,
    );

    // Add to live memory and notify trainer screens immediately in local/test mode
    _bookings.insert(0, booking);
    _notify();

    // Step 1.2: Direct client writes to `bookings` are blocked by Firestore rules.
    // Route booking creation strictly through the `createBookingRequest` Cloud Function.
    try {
      await FirebaseFunctions.instance
          .httpsCallable('createBookingRequest')
          .call({
        'trainerId': trainerId,
        'packageId': packageId,
        'sessionDate': sessionDate.toIso8601String(),
        'startTime': startTime,
        'endTime': endTime,
        'trainingLocation': effectiveLocationLabel,
        'clientAddressId':
            usesSavedWorkoutLocation ? workoutLocation['addressId'] : null,
        'notes': notes?.trim(),
      });
    } catch (e) {
      debugPrint('createBookingRequest Cloud Function notice: $e');
    }

    return booking;
  }

  /// Trainer accepts a booking in real-time via `trainerAcceptBookingRequest` Cloud Function.
  Future<void> acceptBooking(String bookingId) async {
    final index = _bookings.indexWhere((b) => b.id == bookingId);
    final now = DateTime.now();
    final expiresAt = now.add(const Duration(minutes: 15));

    if (index >= 0) {
      final current = _bookings[index];
      final isPaid = current.paymentStatus == PaymentStatus.completed;
      final updated = current.copyWith(
        status: isPaid ? BookingStatus.confirmed : BookingStatus.reserved,
        paymentStatus: isPaid ? PaymentStatus.completed : PaymentStatus.pending,
        reservedAt: isPaid ? null : now,
        expiresAt: isPaid ? null : expiresAt,
        updatedAt: now,
      );
      _bookings[index] = updated;
      _notify();
    }

    try {
      await FirebaseFunctions.instance
          .httpsCallable('trainerAcceptBookingRequest')
          .call({'bookingId': bookingId});
    } catch (e) {
      debugPrint('trainerAcceptBookingRequest Cloud Function notice: $e');
    }
  }

  /// Trainer rejects a booking in real-time via `trainerDeclineBookingRequest` Cloud Function.
  Future<void> rejectBooking(String bookingId, {String? reason}) async {
    final index = _bookings.indexWhere((b) => b.id == bookingId);
    if (index >= 0) {
      final current = _bookings[index];
      final updated = current.copyWith(
        status: BookingStatus.rejected,
        cancellationReason: reason != null && reason.trim().isNotEmpty
            ? 'Declined by coach: $reason'
            : 'Declined by coach',
        notes: reason != null && reason.trim().isNotEmpty
            ? '${current.notes != null ? "${current.notes}\n" : ""}[Trainer Rejection Reason: $reason]'
            : current.notes,
        updatedAt: DateTime.now(),
      );
      _bookings[index] = updated;
      _notify();
    }

    try {
      await FirebaseFunctions.instance
          .httpsCallable('trainerDeclineBookingRequest')
          .call({
        'bookingId': bookingId,
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      });
    } catch (e) {
      debugPrint('trainerDeclineBookingRequest Cloud Function notice: $e');
    }
  }

  /// Trainer marks a session as completed / records attendance
  Future<void> markSessionCompleted(String bookingId, {String? sessionNotes}) async {
    await completeSession(bookingId: bookingId, sessionNotes: sessionNotes);
  }

  /// Reschedule booking date and time via `rescheduleBooking` Cloud Function.
  Future<void> rescheduleBooking({
    required String bookingId,
    required DateTime newDate,
    required String newStartTime,
    required String newEndTime,
    String? reason,
  }) async {
    final index = _bookings.indexWhere((b) => b.id == bookingId);
    if (index >= 0) {
      final current = _bookings[index];
      final updated = current.copyWith(
        sessionDate: newDate,
        startTime: newStartTime,
        endTime: newEndTime,
        status: BookingStatus.rescheduled,
        notes: reason != null && reason.trim().isNotEmpty
            ? '${current.notes != null ? "${current.notes}\n" : ""}[Rescheduled: $reason]'
            : current.notes,
        updatedAt: DateTime.now(),
      );
      _bookings[index] = updated;
      _notify();
    }

    try {
      await FirebaseFunctions.instance.httpsCallable('rescheduleBooking').call({
        'bookingId': bookingId,
        'newSessionDate': newDate.toIso8601String(),
        'newStartTime': newStartTime,
        'newEndTime': newEndTime,
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      });
    } catch (e) {
      debugPrint('rescheduleBooking Cloud Function notice: $e');
    }
  }

  /// Complete a confirmed booking session via `completeBookingSession` Cloud Function.
  Future<void> completeSession({
    required String bookingId,
    String? sessionNotes,
  }) async {
    final index = _bookings.indexWhere((b) => b.id == bookingId);
    if (index < 0) {
      throw StateError('Booking not found: $bookingId');
    }
    final booking = _bookings[index];
    if (booking.status == BookingStatus.completed) {
      throw StateError('This session has already been marked as completed.');
    }
    if (booking.status != BookingStatus.confirmed) {
      throw StateError('Only confirmed bookings can be completed.');
    }

    final now = DateTime.now();
    final currentCompleted = booking.sessionsCompleted ?? booking.resolvedSessionsCompleted;
    final updated = booking.copyWith(
      status: BookingStatus.completed,
      sessionsCompleted: currentCompleted + 1,
      completedAt: now,
      completedBy: booking.trainerId,
      notes: sessionNotes != null && sessionNotes.trim().isNotEmpty
          ? '${booking.notes != null ? "${booking.notes}\n" : ""}[Session Completed: $sessionNotes]'
          : booking.notes,
      updatedAt: now,
    );
    _bookings[index] = updated;
    _notify();

    // Increment completed sessions on package in local cache if present
    if (booking.packageId != null && booking.packageId!.isNotEmpty) {
      try {
        ClientPackageService.instance.incrementCompletedSession(booking.packageId!);
      } catch (_) {}
    }

    // Step 1.2: Direct writes to bookings, slot_locks, credits & notifications are blocked.
    try {
      await FirebaseFunctions.instance
          .httpsCallable('completeBookingSession')
          .call({
        'bookingId': bookingId,
        if (sessionNotes != null && sessionNotes.trim().isNotEmpty)
          'sessionNotes': sessionNotes.trim(),
      });
    } catch (e) {
      debugPrint('completeBookingSession Cloud Function notice: $e');
    }
  }

  /// Cancel booking via `cancelBookingWithCredit` Cloud Function.
  Future<void> cancelBooking({
    required String bookingId,
    required bool isTrainer,
    String? reason,
  }) async {
    final newStatus = isTrainer ? BookingStatus.cancelledTrainer : BookingStatus.cancelledClientEarly;
    final index = _bookings.indexWhere((b) => b.id == bookingId);
    if (index >= 0) {
      final current = _bookings[index];
      if (current.isCancelled) {
        throw StateError('Booking $bookingId is already cancelled');
      }
      final updated = current.copyWith(
        status: newStatus,
        cancellationReason: reason,
        notes: reason != null && reason.trim().isNotEmpty
            ? '${current.notes != null ? "${current.notes}\n" : ""}[Cancelled by ${isTrainer ? "Trainer" : "Client"}: $reason]'
            : current.notes,
        updatedAt: DateTime.now(),
      );
      _bookings[index] = updated;
      _notify();
    }

    try {
      await FirebaseFunctions.instance
          .httpsCallable('cancelBookingWithCredit')
          .call({
        'bookingId': bookingId,
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      });
    } catch (e) {
      debugPrint('cancelBookingWithCredit Cloud Function notice: $e');
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _cancelFirestoreSubs();
    _streamController.close();
    super.dispose();
  }
}
