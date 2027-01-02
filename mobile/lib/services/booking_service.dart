import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/config/app_env.dart';
import '../core/config/auth_config.dart';
import '../core/constants/firestore_collections.dart';
import '../core/errors/app_exceptions.dart';
import '../core/utils/stream_helpers.dart';
import '../shared/models/booking_model.dart';
import '../shared/models/user_model.dart';
import 'client_address_service.dart';
import 'client_package_service.dart';
import 'location_service.dart';
import 'notification_service.dart';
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
  StreamSubscription<QuerySnapshot>? _clientBroadcastSub;
  StreamSubscription<QuerySnapshot>? _clientDirectSub;
  StreamSubscription<QuerySnapshot>? _trainerSub;
  StreamSubscription<QuerySnapshot>? _trainerBroadcastSub;
  StreamSubscription<QuerySnapshot>? _trainerDirectSub;
  StreamSubscription<User?>? _authSub;

  final List<BookingModel> _bookings = [];
  final List<BroadcastBookingRequestModel> _localBroadcastRequests = [];
  final Set<String> _loadedLocalClients = {};
  final StreamController<List<BookingModel>> _streamController =
      StreamController<List<BookingModel>>.broadcast();
  final StreamController<List<BroadcastBookingRequestModel>>
      _broadcastStreamController =
      StreamController<List<BroadcastBookingRequestModel>>.broadcast();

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

  String? get _currentAuthUid {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  bool _isMissingCloudFunction(FirebaseFunctionsException e) {
    final code = e.code.trim().toLowerCase();
    final msg = (e.message ?? '').trim().toLowerCase();
    if (code == 'unavailable' || code == 'unimplemented') return true;
    if (code == 'not-found' &&
        !msg.contains('client account') &&
        !msg.contains('package') &&
        !msg.contains('trainer profile') &&
        !msg.contains('booking')) {
      return true;
    }
    return false;
  }

  bool _matchesBroadcastCity({
    required String trainerCityId,
    required String trainerServiceArea,
    required String broadcastCityId,
    required String broadcastCityName,
  }) {
    final tCityId = trainerCityId.trim().toLowerCase();
    final tCityName = tCityId.isNotEmpty
        ? LocationService.instance.getCityName(trainerCityId.trim()).trim().toLowerCase()
        : '';
    final tArea = trainerServiceArea.trim().toLowerCase();
    final bCityId = broadcastCityId.trim().toLowerCase();
    final bCityName = broadcastCityName.trim().toLowerCase();
    final bResolvedName = bCityId.isNotEmpty
        ? LocationService.instance.getCityName(broadcastCityId.trim()).trim().toLowerCase()
        : '';

    if (tCityId.isEmpty && tArea.isEmpty) return true;
    if (bCityId.isEmpty && bCityName.isEmpty) return true;

    final tTokens = <String>{
      if (tCityId.isNotEmpty) tCityId,
      if (tCityName.isNotEmpty) tCityName,
      if (tArea.isNotEmpty) tArea,
    };
    final bTokens = <String>{
      if (bCityId.isNotEmpty) bCityId,
      if (bCityName.isNotEmpty) bCityName,
      if (bResolvedName.isNotEmpty) bResolvedName,
    };

    if (tTokens.isEmpty || bTokens.isEmpty) return true;
    for (final t in tTokens) {
      for (final b in bTokens) {
        if (t == b || t.contains(b) || b.contains(t)) return true;
      }
    }
    return false;
  }

  /// Sends a fire-and-forget server-side FCM push via the Vercel backend so
  /// trainers (siren) and clients ("Booking Confirmed") get notified even when
  /// the app is completely closed/killed.
  void _triggerBookingPushAsync({
    required String type,
    required String bookingId,
  }) {
    if (kIsWeb || bookingId.trim().isEmpty) return;
    unawaited(() async {
      try {
        final baseUrl = await AppEnv.otpApiBaseUrl;
        if (baseUrl.isEmpty) return;
        final user = FirebaseAuth.instance.currentUser;
        if (user == null) return;
        final idToken = await user.getIdToken();
        if (idToken == null || idToken.isEmpty) return;
        String? appCheckToken;
        try {
          appCheckToken = await FirebaseAppCheck.instance
              .getToken(false)
              .timeout(const Duration(seconds: 6));
        } catch (_) {}

        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 10);
        try {
          final uri = Uri.parse('$baseUrl/api/notify-booking');
          final req = await client.postUrl(uri).timeout(const Duration(seconds: 10));
          req.headers.contentType = ContentType.json;
          req.headers.set(HttpHeaders.acceptHeader, 'application/json');
          req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $idToken');
          if (appCheckToken != null && appCheckToken.isNotEmpty) {
            req.headers.set('X-Firebase-AppCheck', appCheckToken);
          }
          req.add(utf8.encode(jsonEncode({
            'type': type,
            'bookingId': bookingId,
          })));
          final resp = await req.close().timeout(const Duration(seconds: 10));
          await resp.drain<void>();
        } finally {
          client.close();
        }
      } catch (e) {
        debugPrint('Booking push notification notice ($type): $e');
      }
    }());
  }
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

  /// Updates `sessionsCompleted` in real time for both Trainer and Client.
  /// Works across `fixed_broadcasts`, `direct_requests`, and `bookings`.
  Future<void> updateSessionsCompleted({
    required String bookingId,
    required int sessionsCompleted,
    int? totalSessions,
  }) async {
    final safeTotal = (totalSessions != null && totalSessions > 0) ? totalSessions : 1;
    final clamped = sessionsCompleted.clamp(0, safeTotal);
    final idx = _bookings.indexWhere((b) => b.id == bookingId);
    if (idx >= 0) {
      _bookings[idx] = _bookings[idx].copyWith(
        sessionsCompleted: clamped,
        updatedAt: DateTime.now(),
      );
      _notify();
      await _persistClientBookings(_bookings[idx].clientId);
    }

    final sparkRef = await _resolveSparkBookingDocRef(bookingId);
    if (sparkRef != null) {
      await sparkRef.update({
        'sessionsCompleted': clamped,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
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

  /// Scoped live stream of bookings for a specific trainer (merges `bookings`, `fixed_broadcasts`, and `direct_requests`)
  Stream<List<BookingModel>> streamBookingsForTrainer(String trainerId) {
    if (trainerId.isEmpty) return replayValueStream([]);
    final firestore = _firestore;
    if (firestore != null) {
      final listeners = <MultiStreamController<List<BookingModel>>>{};
      List<BookingModel> primaryList = const [];
      List<BookingModel> broadcastList = const [];
      List<BookingModel> directList = const [];
      StreamSubscription<QuerySnapshot>? primarySub;
      StreamSubscription<QuerySnapshot>? broadcastSub;
      StreamSubscription<QuerySnapshot>? directSub;
      StreamSubscription<List<BookingModel>>? localSub;

      List<BookingModel> merged() {
        final byId = <String, BookingModel>{};
        for (final b in primaryList) {
          byId[b.id] = b;
        }
        for (final b in broadcastList) {
          byId.putIfAbsent(b.id, () => b);
        }
        for (final b in directList) {
          byId.putIfAbsent(b.id, () => b);
        }
        for (final b in bookingsForTrainer(trainerId)) {
          byId.putIfAbsent(b.id, () => b);
        }
        final list = byId.values.toList()
          ..sort((a, b) => a.sessionDate.compareTo(b.sessionDate));
        return list;
      }

      void emit() {
        final data = merged();
        for (final c in listeners.toList()) {
          if (!c.isClosed) c.add(data);
        }
      }

      void ensureUpstream() {
        localSub ??= _streamController.stream.listen((_) => emit());
        primarySub ??= firestore
            .collection(FirestoreCollections.bookings)
            .where('trainerId', isEqualTo: trainerId)
            .snapshots()
            .listen(
          (snap) {
            primaryList = snap.docs.map((d) => BookingModel.fromDocument(d)).toList();
            emit();
          },
          onError: (err) {
            debugPrint('Notice: Error streaming trainer bookings: $err');
            emit();
          },
        );
        broadcastSub ??= firestore
            .collection(FirestoreCollections.fixedBroadcasts)
            .where('trainerId', isEqualTo: trainerId)
            .snapshots()
            .listen(
          (snap) {
            broadcastList = snap.docs.map((d) => BookingModel.fromDocument(d)).toList();
            emit();
          },
          onError: (err) {
            debugPrint('Notice: Error streaming trainer claimed broadcasts: $err');
            emit();
          },
        );
        directSub ??= firestore
            .collection(FirestoreCollections.directRequests)
            .where('trainerId', isEqualTo: trainerId)
            .snapshots()
            .listen(
          (snap) {
            directList = snap.docs.map((d) => BookingModel.fromDocument(d)).toList();
            emit();
          },
          onError: (err) {
            debugPrint('Notice: Error streaming trainer direct requests: $err');
            emit();
          },
        );
      }

      Future<void> stopUpstreamIfIdle() async {
        if (listeners.isNotEmpty) return;
        final pSub = primarySub;
        final bSub = broadcastSub;
        final dSub = directSub;
        final lSub = localSub;
        primarySub = null;
        broadcastSub = null;
        directSub = null;
        localSub = null;
        await pSub?.cancel();
        await bSub?.cancel();
        await dSub?.cancel();
        await lSub?.cancel();
      }

      return Stream<List<BookingModel>>.multi((controller) {
        listeners.add(controller);
        controller.add(merged());
        ensureUpstream();
        controller.onCancel = () async {
          listeners.remove(controller);
          await stopUpstreamIfIdle();
        };
      });
    }
    return createReplayBroadcastStream(() async* {
      yield bookingsForTrainer(trainerId);
      yield* _streamController.stream.map((_) => bookingsForTrainer(trainerId));
    });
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

      ensureLocalBookingsLoaded(uid);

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

      _clientBroadcastSub = _firestore!
          .collection(FirestoreCollections.fixedBroadcasts)
          .where('clientId', isEqualTo: uid)
          .snapshots()
          .listen(
        _handleSnapshot,
        onError: (err) {
          debugPrint('Notice: BookingService client broadcast notice: $err');
        },
      );

      _clientDirectSub = _firestore!
          .collection(FirestoreCollections.directRequests)
          .where('clientId', isEqualTo: uid)
          .snapshots()
          .listen(
        _handleSnapshot,
        onError: (err) {
          debugPrint('Notice: BookingService client direct notice: $err');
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

      // Scoped Trainer claimed Fixed-Plan broadcasts listener
      _trainerBroadcastSub = _firestore!
          .collection(FirestoreCollections.fixedBroadcasts)
          .where('trainerId', isEqualTo: uid)
          .snapshots()
          .listen(
        _handleSnapshot,
        onError: (err) {
          debugPrint('Notice: BookingService trainer broadcast stream notice: $err');
        },
      );

      // Scoped Trainer Direct Specific Coach requests listener
      _trainerDirectSub = _firestore!
          .collection(FirestoreCollections.directRequests)
          .where('trainerId', isEqualTo: uid)
          .snapshots()
          .listen(
        _handleSnapshot,
        onError: (err) {
          debugPrint('Notice: BookingService trainer direct stream notice: $err');
        },
      );
    } catch (e) {
      debugPrint('Notice: Firestore not connected yet, using live reactive memory stream: $e');
    }
  }

  void _handleSnapshot(QuerySnapshot snapshot) {
    bool changed = false;
    final affectedClients = <String>{};
    for (final change in snapshot.docChanges) {
      final doc = change.doc;
      final item = BookingModel.fromDocument(doc);
      final index = _bookings.indexWhere((b) => b.id == item.id);

      if (change.type == DocumentChangeType.removed) {
        if (index >= 0) {
          affectedClients.add(_bookings[index].clientId);
          _bookings.removeAt(index);
          changed = true;
        }
      } else {
        affectedClients.add(item.clientId);
        // Drop any matching temporary local booking once Firestore doc arrives
        _bookings.removeWhere((b) =>
            b.id != item.id &&
            b.id.startsWith('book_') &&
            _isSameBookingSlot(b, item));
        final refreshedIdx = _bookings.indexWhere((b) => b.id == item.id);
        if (refreshedIdx >= 0) {
          _bookings[refreshedIdx] = item;
          changed = true;
        } else {
          _bookings.insert(0, item);
          changed = true;
        }
      }
    }
    if (changed) {
      _notify();
      for (final cid in affectedClients) {
        if (cid.trim().isNotEmpty) {
          _persistClientBookings(cid);
        }
      }
    }
  }

  static bool _isSameBookingSlot(BookingModel a, BookingModel b) {
    return a.clientId == b.clientId &&
        a.trainerId == b.trainerId &&
        a.sessionDate.year == b.sessionDate.year &&
        a.sessionDate.month == b.sessionDate.month &&
        a.sessionDate.day == b.sessionDate.day &&
        a.startTime.trim().toUpperCase() == b.startTime.trim().toUpperCase();
  }

  static String _localStorageKey(String clientId) =>
      'trainz_local_client_bookings_$clientId';

  /// Restores persisted client bookings from device storage so bookings made
  /// while Cloud Functions are offline/unavailable remain visible in My Bookings.
  Future<void> ensureLocalBookingsLoaded(String clientId) async {
    final trimmed = clientId.trim();
    if (trimmed.isEmpty || _loadedLocalClients.contains(trimmed)) return;
    _loadedLocalClients.add(trimmed);
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_localStorageKey(trimmed));
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      bool added = false;
      for (final entry in decoded) {
        if (entry is! Map) continue;
        final map = Map<String, dynamic>.from(entry);
        final id = (map['id'] ?? '').toString().trim();
        if (id.isEmpty) continue;
        final parsed = BookingModel.fromMap(map, id: id);
        final exists = _bookings.any((b) => b.id == id || _isSameBookingSlot(b, parsed));
        if (!exists) {
          _bookings.add(parsed);
          added = true;
        }
      }
      if (added) {
        _bookings.sort((a, b) => b.sessionDate.compareTo(a.sessionDate));
        _notify();
      }
    } catch (_) {
      // Safe no-op in widget tests without SharedPreferences plugin registered
    }
  }

  Future<void> _persistClientBookings(String clientId) async {
    final trimmed = clientId.trim();
    if (trimmed.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final items = _bookings
          .where((b) => b.clientId == trimmed)
          .take(40)
          .map((b) => b.toLocalJson())
          .toList();
      await prefs.setString(_localStorageKey(trimmed), jsonEncode(items));
    } catch (_) {
      // Safe no-op in unit tests / environments without SharedPreferences
    }
  }

  void _cancelFirestoreSubs() {
    _clientSub?.cancel();
    _clientSub = null;
    _clientBroadcastSub?.cancel();
    _clientBroadcastSub = null;
    _clientDirectSub?.cancel();
    _clientDirectSub = null;
    _trainerSub?.cancel();
    _trainerSub = null;
    _trainerBroadcastSub?.cancel();
    _trainerBroadcastSub = null;
    _trainerDirectSub?.cancel();
    _trainerDirectSub = null;
  }

  /// Clears in-memory bookings and active subscriptions on user sign-out to prevent data leaks
  void clearBookings() {
    _cancelFirestoreSubs();
    _bookings.clear();
    _localBroadcastRequests.clear();
    _loadedLocalClients.clear();
    _notify();
    _broadcastStreamController.add(const []);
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
    _persistClientBookings(booking.clientId);
  }

  /// Reset in-memory bookings for tests
  @visibleForTesting
  void resetForTest() {
    _bookings.clear();
    _localBroadcastRequests.clear();
    _loadedLocalClients.clear();
    _notify();
    _broadcastStreamController.add(const []);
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
    String? packageName,
    int? packagePrice,
    int? sessionsCount,
    int? validityDays,
    String? notes,
    String? trainerId,
    String? trainerName,
    String? trainerPhotoUrl,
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

    final isPayAfterSession = !AuthConfig.onlinePaymentsEnabled;
    final exactFullAddress = usesSavedWorkoutLocation
        ? (workoutLocation['fullAddress'] ?? '').toString().trim()
        : (gymAddress?.trim() ?? '');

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
              if (isPayAfterSession && exactFullAddress.isNotEmpty)
                'fullAddress': exactFullAddress,
              'isExactShared': isPayAfterSession,
            }
          : null,
      exactAddress: isPayAfterSession && exactFullAddress.isNotEmpty
          ? exactFullAddress
          : null,
      meetingLocation: effectiveLocationLabel,
      packageId: packageId,
      planId: packageId,
      packageName: packageName?.trim().isNotEmpty == true ? packageName!.trim() : workoutType.trim(),
      trainerName: trainerName?.trim().isNotEmpty == true ? trainerName!.trim() : null,
      trainerPhotoUrl: trainerPhotoUrl?.trim().isNotEmpty == true ? trainerPhotoUrl!.trim() : null,
      packagePrice: packagePrice,
      sessionsCount: sessionsCount,
      validityDays: validityDays,
      notes: notes?.trim(),
      status: BookingStatus.pending,
      paymentStatus: isPayAfterSession
          ? PaymentStatus.payAfterSession
          : PaymentStatus.pending,
      createdAt: now,
      updatedAt: now,
    );

    // Add to live memory and notify screens immediately
    _bookings.insert(0, booking);
    _notify();
    await _persistClientBookings(booking.clientId);

    // Step 1.2: Direct client writes to `bookings` are blocked by Firestore rules.
    // Route booking creation strictly through the `createBookingRequest` Cloud Function.
    try {
      final resp = await FirebaseFunctions.instance
          .httpsCallable('createBookingRequest')
          .call({
        'trainerId': trainerId,
        'packageId': packageId,
        'sessionDateIso': sessionDate.toIso8601String(),
        'sessionDate': sessionDate.toIso8601String(),
        'startTime': startTime,
        'endTime': endTime,
        'gymName': effectiveLocationLabel,
        'trainingLocation': effectiveLocationLabel,
        if (gymAddress != null && gymAddress.trim().isNotEmpty)
          'gymAddress': gymAddress.trim(),
        if (gymId != null && gymId.trim().isNotEmpty) 'gymId': gymId.trim(),
        'gymLat': ?gymLat,
        'gymLng': ?gymLng,
        'gymMapsUrl': ?gymMapsUrl,
        if (usesSavedWorkoutLocation)
          'clientAddressId': workoutLocation['addressId'],
        if (usesSavedWorkoutLocation)
          'workoutLocation': {
            'addressId': workoutLocation['addressId'],
            'label': workoutLocation['label'],
            'area': workoutLocation['area'],
            'city': workoutLocation['city'],
            'isExactShared': false,
          },
        'workoutType': workoutType.trim(),
        'clientName': clientName.trim(),
        'clientPhone': clientPhone.trim(),
        if (trainerName != null && trainerName.trim().isNotEmpty)
          'trainerName': trainerName.trim(),
        if (trainerPhotoUrl != null && trainerPhotoUrl.trim().isNotEmpty)
          'trainerPhotoUrl': trainerPhotoUrl.trim(),
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      });

      final data = resp.data is Map
          ? Map<String, dynamic>.from(resp.data as Map)
          : const <String, dynamic>{};
      final remoteId = (data['bookingId'] ?? '').toString().trim();
      if (remoteId.isNotEmpty) {
        final synced = booking.copyWith(id: remoteId);
        _bookings.removeWhere((b) => b.id == booking.id || b.id == remoteId);
        _bookings.insert(0, synced);
        _notify();
        await _persistClientBookings(synced.clientId);
        return synced;
      }
    } on FirebaseFunctionsException catch (e) {
      final msg = (e.message ?? '').toLowerCase();
      final isDomainNotFound = e.code == 'not-found' &&
          (msg.contains('client account') ||
              msg.contains('trainer') ||
              msg.contains('package'));
      final isValidationError = e.code == 'invalid-argument' ||
          e.code == 'failed-precondition' ||
          e.code == 'permission-denied' ||
          e.code == 'unauthenticated' ||
          isDomainNotFound;
      if (isValidationError) {
        _bookings.removeWhere((b) => b.id == booking.id);
        _notify();
        await _persistClientBookings(booking.clientId);
        throw AuthException(e.message ?? 'Could not create booking request.');
      }
      // Undeployed Cloud Function (`not-found`/`unimplemented`/`unavailable`): publish Spark direct request
      debugPrint('createBookingRequest Cloud Function unavailable (${e.code}): $e');
    } catch (e) {
      debugPrint('createBookingRequest Cloud Function notice: $e');
    }

    // Spark-plan free live sync for Direct Specific Coach bookings (`direct_requests`):
    // privacy-safe (no client PII or exact address before confirmation).
    final fs = _firestore;
    final authUid = _currentAuthUid;
    final effectiveClientId = booking.clientId;
    final effectiveTrainerId = booking.trainerId.trim();
    if (fs != null &&
        authUid != null &&
        authUid == effectiveClientId &&
        effectiveTrainerId.isNotEmpty) {
      try {
        final directArea = usesSavedWorkoutLocation
            ? (workoutLocation['area'] ?? '').toString().trim()
            : '';
        final directCity = usesSavedWorkoutLocation
            ? (workoutLocation['city'] ?? '').toString().trim()
            : '';
        await fs
            .collection(FirestoreCollections.directRequests)
            .doc(booking.id)
            .set(<String, dynamic>{
          'id': booking.id,
          'clientId': effectiveClientId,
          'trainerId': effectiveTrainerId,
          if (trainerName != null && trainerName.trim().isNotEmpty)
            'trainerName': trainerName.trim(),
          if (trainerPhotoUrl != null && trainerPhotoUrl.trim().isNotEmpty)
            'trainerPhotoUrl': trainerPhotoUrl.trim(),
          'clientGender': clientGender.toFirestore(),
          'trainerGender': trainerGender.toFirestore(),
          'packageId': booking.resolvedPackageId,
          'planId': booking.resolvedPackageId,
          'packageName': booking.resolvedPackageName,
          'packagePrice': booking.packagePrice ?? 500,
          'sessionsCount': booking.resolvedTotalSessions,
          'totalSessions': booking.resolvedTotalSessions,
          'validityDays': booking.resolvedTotalDays,
          'totalPackageDays': booking.resolvedTotalDays,
          'sessionDate': Timestamp.fromDate(sessionDate),
          'startTime': startTime,
          'endTime': endTime,
          'status': 'PENDING',
          'paymentStatus': isPayAfterSession ? 'PAY_AFTER_SESSION' : 'PENDING',
          if (isPayAfterSession) 'paymentMethod': 'PAY_AFTER_SESSION',
          if (isPayAfterSession && clientName.trim().isNotEmpty)
            'clientName': clientName.trim(),
          if (isPayAfterSession && clientPhone.trim().isNotEmpty)
            'clientPhone': clientPhone.trim(),
          if (isPayAfterSession && exactFullAddress.isNotEmpty)
            'exactAddress': exactFullAddress,
          'workoutType': workoutType.trim(),
          if (directArea.isNotEmpty) 'area': directArea,
          if (directCity.isNotEmpty) 'city': directCity,
          'meetingLocation': effectiveLocationLabel,
          'locationReference': effectiveLocationLabel,
          if (usesSavedWorkoutLocation)
            'workoutLocation': <String, dynamic>{
              'addressId': workoutLocation['addressId'],
              'label': isPayAfterSession
                  ? (workoutLocation['label'] ?? 'Workout Address')
                  : 'Workout Area',
              'area': directArea,
              'city': directCity,
              if (isPayAfterSession && exactFullAddress.isNotEmpty)
                'fullAddress': exactFullAddress,
              'isExactShared': isPayAfterSession,
            },
          'trainerTravelDistanceKm': ?trainerTravelDistanceKm,
          'flowType': 'DIRECT_SPECIFIC_COACH',
          if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } catch (e) {
        debugPrint('Spark direct_requests write notice: $e');
      }
    }

    return booking;
  }

  /// Client creates a Fixed-Plan broadcast booking that notifies all approved,
  /// active, gender- & city-matched trainers. First trainer to accept wins.
  Future<BookingModel> createFixedPlanBroadcastBooking({
    required String clientId,
    required String clientName,
    required String clientPhone,
    required Gender clientGender,
    required String packageId,
    required String packageName,
    required int packagePrice,
    required int sessionsCount,
    required int validityDays,
    required DateTime sessionDate,
    required String startTime,
    required String endTime,
    required Map<String, dynamic> workoutLocation,
    String? cityId,
    String? notes,
    List<String> localCandidateTrainerIds = const [],
  }) async {
    final now = DateTime.now();
    final tempId = 'book_${now.millisecondsSinceEpoch}';
    final area = (workoutLocation['area'] ?? '').toString().trim();
    final city = (workoutLocation['city'] ?? '').toString().trim();
    final label = (workoutLocation['label'] ?? '').toString().trim();
    final addressId = (workoutLocation['addressId'] ?? '').toString().trim();
    final publicLocation = [area, city].where((e) => e.isNotEmpty).join(', ');
    final effectiveLocation =
        publicLocation.isNotEmpty ? publicLocation : 'Client Workout Area';

    final isPayAfterSession = !AuthConfig.onlinePaymentsEnabled;
    final exactFullAddress =
        (workoutLocation['fullAddress'] ?? '').toString().trim();

    final sanitizedLocation = <String, dynamic>{
      'addressId': addressId,
      'label': label.isNotEmpty ? label : null,
      'area': area,
      'city': city,
      if (isPayAfterSession && exactFullAddress.isNotEmpty)
        'fullAddress': exactFullAddress,
      'isExactShared': isPayAfterSession,
    };

    var booking = BookingModel(
      id: tempId,
      clientId: clientId,
      trainerId: '',
      clientGender: clientGender,
      trainerGender: clientGender,
      packageId: packageId,
      planId: packageId,
      packageName: packageName,
      packagePrice: packagePrice,
      sessionsCount: sessionsCount,
      validityDays: validityDays,
      sessionDate: sessionDate,
      startTime: startTime,
      endTime: endTime,
      status: BookingStatus.pending,
      paymentStatus: isPayAfterSession
          ? PaymentStatus.payAfterSession
          : PaymentStatus.pending,
      clientName: clientName.trim(),
      clientPhone: clientPhone.trim(),
      workoutType: packageName,
      workoutLocation: sanitizedLocation,
      exactAddress: isPayAfterSession && exactFullAddress.isNotEmpty
          ? exactFullAddress
          : null,
      meetingLocation: effectiveLocation,
      locationReference: effectiveLocation,
      notes: notes?.trim(),
      flowType: 'FIXED_PLAN_BROADCAST',
      notifiedCount: localCandidateTrainerIds.isNotEmpty
          ? localCandidateTrainerIds.length
          : null,
      createdAt: now,
      updatedAt: now,
    );

    _bookings.insert(0, booking);
    _notify();
    await _persistClientBookings(booking.clientId);

    try {
      final resp = await FirebaseFunctions.instance
          .httpsCallable('createFixedPlanBroadcastBooking')
          .call({
        'packageId': packageId,
        'sessionDateIso': sessionDate.toIso8601String(),
        'startTime': startTime,
        'endTime': endTime,
        'workoutLocation': sanitizedLocation,
        'cityId': ?cityId,
        'clientName': clientName.trim(),
        'clientPhone': clientPhone.trim(),
        'clientGender': clientGender.toFirestore(),
        'workoutType': packageName,
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      });

      final data = resp.data is Map
          ? Map<String, dynamic>.from(resp.data as Map)
          : const <String, dynamic>{};
      final remoteId = (data['bookingId'] ?? '').toString().trim();
      final remoteNotifiedCount = (data['notifiedCount'] as num?)?.toInt();

      if (remoteId.isNotEmpty) {
        booking = booking.copyWith(
          id: remoteId,
          notifiedCount: remoteNotifiedCount ?? booking.notifiedCount,
        );
        _bookings.removeWhere((b) => b.id == tempId || b.id == remoteId);
        _bookings.insert(0, booking);
        _notify();
        await _persistClientBookings(booking.clientId);
        return booking;
      }
    } on FirebaseFunctionsException catch (e) {
      if (!_isMissingCloudFunction(e)) {
        _bookings.removeWhere((b) => b.id == tempId);
        _notify();
        await _persistClientBookings(booking.clientId);
        throw AuthException(e.message ?? 'Could not send booking request.');
      }
      debugPrint('createFixedPlanBroadcastBooking CF unavailable (${e.code}): using Spark broadcast');
    } catch (e) {
      debugPrint('createFixedPlanBroadcastBooking CF notice: $e');
    }

    // Spark-plan free live sync: publish a privacy-safe document in `fixed_broadcasts`
    // (zero client PII / exact address pre-payment; atomic transaction claim by 1st trainer).
    final fs = _firestore;
    final authUid = _currentAuthUid;
    if (fs != null && authUid != null && authUid == clientId) {
      try {
        await fs
            .collection(FirestoreCollections.fixedBroadcasts)
            .doc(booking.id)
            .set(<String, dynamic>{
          'id': booking.id,
          'clientId': clientId,
          'trainerId': '',
          'clientGender': clientGender.toFirestore(),
          'trainerGender': clientGender.toFirestore(),
          'packageId': packageId,
          'planId': packageId,
          'packageName': packageName,
          'packagePrice': packagePrice,
          'sessionsCount': sessionsCount,
          'totalSessions': sessionsCount,
          'validityDays': validityDays,
          'totalPackageDays': validityDays,
          'sessionDate': Timestamp.fromDate(sessionDate),
          'startTime': startTime,
          'endTime': endTime,
          'status': 'PENDING',
          'paymentStatus': isPayAfterSession ? 'PAY_AFTER_SESSION' : 'PENDING',
          if (isPayAfterSession) 'paymentMethod': 'PAY_AFTER_SESSION',
          if (isPayAfterSession && clientName.trim().isNotEmpty)
            'clientName': clientName.trim(),
          if (isPayAfterSession && clientPhone.trim().isNotEmpty)
            'clientPhone': clientPhone.trim(),
          if (isPayAfterSession && exactFullAddress.isNotEmpty)
            'exactAddress': exactFullAddress,
          'workoutType': packageName,
          'area': area,
          'city': city,
          if (cityId != null && cityId.trim().isNotEmpty) 'cityId': cityId.trim(),
          'meetingLocation': effectiveLocation,
          'locationReference': effectiveLocation,
          'workoutLocation': <String, dynamic>{
            'addressId': addressId,
            'label': isPayAfterSession && label.isNotEmpty
                ? label
                : 'Workout Area',
            'area': area,
            'city': city,
            if (isPayAfterSession && exactFullAddress.isNotEmpty)
              'fullAddress': exactFullAddress,
            'isExactShared': isPayAfterSession,
          },
          'flowType': 'FIXED_PLAN_BROADCAST',
          'declinedTrainerIds': <String>[],
          'expiresAt': Timestamp.fromDate(now.add(const Duration(minutes: 2))),
          if (localCandidateTrainerIds.isNotEmpty)
            'notifiedCount': localCandidateTrainerIds.length,
          if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
        _triggerBookingPushAsync(
          type: 'BOOKING_CREATED',
          bookingId: booking.id,
        );
      } catch (e) {
        debugPrint('Spark fixed_broadcasts write notice: $e');
      }
    }

    // Populate in-memory trainer broadcast requests when Cloud Function isn't reachable (offline/test mode)
    if (localCandidateTrainerIds.isNotEmpty) {
      for (final tId in localCandidateTrainerIds) {
        _localBroadcastRequests.add(
          BroadcastBookingRequestModel(
            id: '${booking.id}_$tId',
            bookingId: booking.id,
            trainerId: tId,
            clientId: clientId,
            clientName: clientName.trim(),
            clientGender: clientGender.toFirestore(),
            clientPhone: clientPhone.trim(),
            status: 'PENDING',
            packageId: packageId,
            packageName: packageName,
            packagePrice: packagePrice,
            sessionsCount: sessionsCount,
            validityDays: validityDays,
            sessionDate: sessionDate,
            startTime: startTime,
            endTime: endTime,
            area: area,
            city: city,
            exactAddress: isPayAfterSession ? exactFullAddress : '',
            meetingLocation: effectiveLocation,
            notes: notes?.trim() ?? '',
            createdAt: now,
          ),
        );
        try {
          await NotificationService.instance.sendNotification(
            userId: tId,
            title: 'New $packageName Request ⚡',
            body:
                '$startTime - $endTime in $effectiveLocation. First coach to accept gets assigned!',
            type: 'BOOKING_BROADCAST_NEW',
            relatedId: booking.id,
            data: {
              'bookingId': booking.id,
              'area': area,
              'city': city,
              'packageName': packageName,
            },
          );
        } catch (_) {}
      }
      _broadcastStreamController.add(List.unmodifiable(_localBroadcastRequests));
    }

    return booking;
  }

  /// First-to-accept broadcast claim (`action`: `'ACCEPT'` or `'DECLINE'`).
  Future<Map<String, dynamic>> respondFixedPlanBroadcastBooking({
    required String bookingId,
    required String action,
    String? trainerId,
    String? trainerName,
    String? trainerPhotoUrl,
    Gender? trainerGender,
  }) async {
    final upperAction = action.trim().toUpperCase();
    final effectiveTrainerId = () {
      if (trainerId != null && trainerId.trim().isNotEmpty) {
        return trainerId.trim();
      }
      try {
        return FirebaseAuth.instance.currentUser?.uid ?? '';
      } catch (_) {
        return '';
      }
    }();

    try {
      final resp = await FirebaseFunctions.instance
          .httpsCallable('respondFixedPlanBroadcastBooking')
          .call({
        'bookingId': bookingId,
        'action': upperAction,
      });

      final data = resp.data is Map
          ? Map<String, dynamic>.from(resp.data as Map)
          : <String, dynamic>{'success': true, 'bookingId': bookingId};

      if (upperAction == 'DECLINE') {
        _localBroadcastRequests.removeWhere(
          (r) => r.bookingId == bookingId && r.trainerId == effectiveTrainerId,
        );
      } else {
        _localBroadcastRequests.removeWhere((r) => r.bookingId == bookingId);
        final idx = _bookings.indexWhere((b) => b.id == bookingId);
        if (idx >= 0) {
          final resolvedName = (data['trainerName'] ?? trainerName ?? 'Coach').toString();
          final returnedStatus = (data['status'] ?? '').toString().trim().toUpperCase();
          final confirmNow = returnedStatus == 'CONFIRMED' ||
              !AuthConfig.onlinePaymentsEnabled ||
              _bookings[idx].paymentStatus == PaymentStatus.payAfterSession;
          _bookings[idx] = _bookings[idx].copyWith(
            trainerId: effectiveTrainerId,
            trainerName: resolvedName,
            trainerPhotoUrl: trainerPhotoUrl ?? _bookings[idx].trainerPhotoUrl,
            trainerGender: trainerGender ?? _bookings[idx].trainerGender,
            status: confirmNow ? BookingStatus.confirmed : BookingStatus.reserved,
            reservedAt: confirmNow ? null : DateTime.now(),
            expiresAt: confirmNow
                ? null
                : DateTime.now().add(const Duration(minutes: 15)),
            confirmedAt: confirmNow ? DateTime.now() : null,
            updatedAt: DateTime.now(),
          );
          _notify();
        }
      }
      _broadcastStreamController.add(List.unmodifiable(_localBroadcastRequests));
      return data;
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'already-exists') {
        _localBroadcastRequests.removeWhere((r) => r.bookingId == bookingId);
        _broadcastStreamController.add(List.unmodifiable(_localBroadcastRequests));
        throw AuthException(
          e.message ?? 'Another coach already accepted this booking.',
        );
      }
      if (!_isMissingCloudFunction(e)) {
        throw AuthException(e.message ?? 'Could not respond to booking request.');
      }
      debugPrint('respondFixedPlanBroadcastBooking CF unavailable (${e.code}): using Spark transaction');
    } catch (e) {
      if (e is AuthException) rethrow;
      debugPrint('respondFixedPlanBroadcastBooking CF notice: $e');
    }

    // Spark-plan free live sync: atomic transaction claim or decline on `fixed_broadcasts`
    final fs = _firestore;
    final authUid = _currentAuthUid;
    if (fs != null &&
        effectiveTrainerId.isNotEmpty &&
        authUid == effectiveTrainerId) {
      final docRef = fs
          .collection(FirestoreCollections.fixedBroadcasts)
          .doc(bookingId);
      try {
        final preSnap = await docRef.get();
        if (preSnap.exists) {
          if (upperAction == 'DECLINE') {
            await docRef.update({
              'declinedTrainerIds': FieldValue.arrayUnion([effectiveTrainerId]),
              'updatedAt': FieldValue.serverTimestamp(),
            });
            _localBroadcastRequests.removeWhere(
              (r) =>
                  r.bookingId == bookingId &&
                  r.trainerId == effectiveTrainerId,
            );
            _broadcastStreamController.add(
              List.unmodifiable(_localBroadcastRequests),
            );
            return {
              'success': true,
              'bookingId': bookingId,
              'status': 'DECLINED',
            };
          }

          String resolvedName = (trainerName ?? '').trim();
          String? resolvedPhoto = trainerPhotoUrl?.trim();
          Gender resolvedGender =
              trainerGender ?? TrainerProfileService.instance.gender ?? Gender.male;
          String? resolvedPhone;
          if (resolvedName.isEmpty ||
              resolvedPhoto == null ||
              resolvedPhoto.isEmpty) {
            final tProfile = TrainerProfileService.instance;
            if (resolvedName.isEmpty && (tProfile.fullName ?? '').trim().isNotEmpty) {
              resolvedName = tProfile.fullName!.trim();
            }
            if ((resolvedPhoto == null || resolvedPhoto.isEmpty) &&
                (tProfile.photoUrl ?? '').trim().isNotEmpty) {
              resolvedPhoto = tProfile.photoUrl!.trim();
            }
            final profSnap = await fs
                .collection(FirestoreCollections.trainerProfiles)
                .doc(effectiveTrainerId)
                .get();
            final pData = profSnap.data() ?? const <String, dynamic>{};
            if (resolvedName.isEmpty) {
              resolvedName =
                  (pData['fullName'] ?? pData['displayName'] ?? '')
                      .toString()
                      .trim();
            }
            if (resolvedPhoto == null || resolvedPhoto.isEmpty) {
              final rawPhoto = (pData['photoUrl'] ??
                      pData['profilePhotoUrl'] ??
                      pData['avatarUrl'] ??
                      pData['selfieUrl'] ??
                      '')
                  .toString()
                  .trim();
              if (rawPhoto.isNotEmpty) resolvedPhoto = rawPhoto;
            }
            final rawPhone = (pData['phoneNumber'] ??
                    pData['mobileNumber'] ??
                    pData['phone'] ??
                    '')
                .toString()
                .trim();
            if (rawPhone.isNotEmpty) resolvedPhone = rawPhone;
            resolvedGender =
                Gender.fromFirestore(pData['gender']) ?? resolvedGender;
            if (resolvedName.isEmpty ||
                resolvedPhoto == null ||
                resolvedPhoto.isEmpty ||
                resolvedPhone == null ||
                resolvedPhone.isEmpty) {
              try {
                final uSnap = await fs
                    .collection(FirestoreCollections.users)
                    .doc(effectiveTrainerId)
                    .get();
                final uData = uSnap.data() ?? const <String, dynamic>{};
                if (resolvedName.isEmpty) {
                  resolvedName = (uData['displayName'] ?? uData['name'] ?? '')
                      .toString()
                      .trim();
                }
                if (resolvedPhoto == null || resolvedPhoto.isEmpty) {
                  final rawPhoto = (uData['photoUrl'] ?? '').toString().trim();
                  if (rawPhoto.isNotEmpty) resolvedPhoto = rawPhoto;
                }
                if (resolvedPhone == null || resolvedPhone.isEmpty) {
                  final rawPhone = (uData['phoneNumber'] ?? uData['phone'] ?? '')
                      .toString()
                      .trim();
                  if (rawPhone.isNotEmpty) resolvedPhone = rawPhone;
                }
                resolvedGender =
                    Gender.fromFirestore(uData['gender']) ?? resolvedGender;
              } catch (_) {}
            }
          }
          if (resolvedName.isEmpty) resolvedName = 'Personal Coach';

          final now = DateTime.now();
          final expiresAt = now.add(const Duration(minutes: 15));
          final preData = preSnap.data() ?? const <String, dynamic>{};
          final isPayAfterSession =
              (preData['paymentStatus'] ?? '').toString().trim().toUpperCase() ==
                  'PAY_AFTER_SESSION' ||
              !AuthConfig.onlinePaymentsEnabled;
          await fs.runTransaction((tx) async {
            final snap = await tx.get(docRef);
            if (!snap.exists) {
              throw const AuthException('This booking request is no longer available.');
            }
            final data = snap.data() ?? const <String, dynamic>{};
            final currentStatus = (data['status'] ?? '').toString().trim().toUpperCase();
            final currentTrainer = (data['trainerId'] ?? '').toString().trim();
            if (currentStatus == 'EXPIRED') {
              throw const AuthException('This booking request has expired (2 min limit).');
            }
            if (currentStatus != 'PENDING' || currentTrainer.isNotEmpty) {
              throw const AuthException('Another coach already accepted this booking.');
            }
            final rawExpires = data['expiresAt'];
            final rawCreated = data['createdAt'];
            DateTime? docExpiresAt;
            DateTime? docCreatedAt;
            if (rawExpires is Timestamp) docExpiresAt = rawExpires.toDate();
            if (rawCreated is Timestamp) docCreatedAt = rawCreated.toDate();
            final txNow = DateTime.now();
            final isExpiredNow = (docExpiresAt != null && txNow.isAfter(docExpiresAt)) ||
                (docExpiresAt == null &&
                    docCreatedAt != null &&
                    txNow.difference(docCreatedAt) >= const Duration(minutes: 2));
            if (isExpiredNow) {
              tx.update(docRef, {
                'status': 'EXPIRED',
                'updatedAt': FieldValue.serverTimestamp(),
              });
              throw const AuthException('This booking request has expired (2 min limit).');
            }
            final docPayAfter = (data['paymentStatus'] ?? '')
                    .toString()
                    .trim()
                    .toUpperCase() ==
                'PAY_AFTER_SESSION' ||
                !AuthConfig.onlinePaymentsEnabled;
            tx.update(docRef, {
              'status': docPayAfter ? 'CONFIRMED' : 'RESERVED',
              'trainerId': effectiveTrainerId,
              'trainerName': resolvedName,
              if (resolvedPhoto != null && resolvedPhoto.isNotEmpty)
                'trainerPhotoUrl': resolvedPhoto,
              if (resolvedPhone != null && resolvedPhone.isNotEmpty)
                'trainerPhone': resolvedPhone,
              'trainerGender': resolvedGender.toFirestore(),
              if (docPayAfter)
                'confirmedAt': FieldValue.serverTimestamp()
              else ...{
                'reservedAt': FieldValue.serverTimestamp(),
                'expiresAt': Timestamp.fromDate(expiresAt),
              },
              'updatedAt': FieldValue.serverTimestamp(),
            });
          });

          _localBroadcastRequests.removeWhere((r) => r.bookingId == bookingId);
          _broadcastStreamController.add(
            List.unmodifiable(_localBroadcastRequests),
          );
          _triggerBookingPushAsync(
            type: 'BOOKING_ACCEPTED',
            bookingId: bookingId,
          );
          final idx = _bookings.indexWhere((b) => b.id == bookingId);
          if (idx >= 0) {
            _bookings[idx] = _bookings[idx].copyWith(
              trainerId: effectiveTrainerId,
              trainerName: resolvedName,
              trainerPhotoUrl: resolvedPhoto,
              trainerPhone: resolvedPhone,
              trainerGender: resolvedGender,
              status: isPayAfterSession
                  ? BookingStatus.confirmed
                  : BookingStatus.reserved,
              paymentStatus: isPayAfterSession
                  ? PaymentStatus.payAfterSession
                  : PaymentStatus.pending,
              reservedAt: isPayAfterSession ? null : now,
              expiresAt: isPayAfterSession ? null : expiresAt,
              confirmedAt: isPayAfterSession ? now : null,
              updatedAt: now,
            );
            _notify();
          }
          return {
            'success': true,
            'bookingId': bookingId,
            'trainerId': effectiveTrainerId,
            'trainerName': resolvedName,
            'status': isPayAfterSession ? 'CONFIRMED' : 'RESERVED',
          };
        }
      } on FirebaseException catch (e) {
        if (e.code == 'permission-denied' ||
            e.code == 'failed-precondition' ||
            e.code == 'aborted') {
          _localBroadcastRequests.removeWhere((r) => r.bookingId == bookingId);
          _broadcastStreamController.add(
            List.unmodifiable(_localBroadcastRequests),
          );
          throw const AuthException(
            'Another coach already accepted this booking, or your coach profile is pending approval.',
          );
        }
        rethrow;
      }
    }

    // Local / offline first-to-accept fallback for tests or offline preview
    if (upperAction == 'DECLINE') {
      _localBroadcastRequests.removeWhere(
        (r) => r.bookingId == bookingId && r.trainerId == effectiveTrainerId,
      );
      _broadcastStreamController.add(List.unmodifiable(_localBroadcastRequests));
      return {'success': true, 'bookingId': bookingId, 'status': 'DECLINED'};
    }

    final idx = _bookings.indexWhere((b) => b.id == bookingId);
    if (idx >= 0) {
      final existing = _bookings[idx];
      if (existing.status != BookingStatus.pending ||
          existing.trainerId.trim().isNotEmpty) {
        _localBroadcastRequests.removeWhere((r) => r.bookingId == bookingId);
        _broadcastStreamController.add(List.unmodifiable(_localBroadcastRequests));
        throw const AuthException('Another coach already accepted this booking.');
      }
      final now = DateTime.now();
      final resolvedName =
          (trainerName != null && trainerName.trim().isNotEmpty)
              ? trainerName.trim()
              : 'Personal Coach';
      final isPayAfterSession =
          existing.paymentStatus == PaymentStatus.payAfterSession ||
              !AuthConfig.onlinePaymentsEnabled;
      _bookings[idx] = existing.copyWith(
        trainerId: effectiveTrainerId,
        trainerName: resolvedName,
        trainerPhotoUrl: trainerPhotoUrl,
        trainerGender: trainerGender ?? existing.trainerGender,
        status: isPayAfterSession
            ? BookingStatus.confirmed
            : BookingStatus.reserved,
        paymentStatus: isPayAfterSession
            ? PaymentStatus.payAfterSession
            : PaymentStatus.pending,
        reservedAt: isPayAfterSession ? null : now,
        expiresAt: isPayAfterSession ? null : now.add(const Duration(minutes: 15)),
        confirmedAt: isPayAfterSession ? now : null,
        updatedAt: now,
      );
      _notify();
      await _persistClientBookings(existing.clientId);

      try {
        await NotificationService.instance.sendNotification(
          userId: existing.clientId,
          title: isPayAfterSession
              ? 'Coach Assigned & Confirmed!'
              : 'Coach Assigned! ⚡',
          body: isPayAfterSession
              ? '$resolvedName accepted your ${existing.resolvedPackageName} booking. Pay via Cash or UPI directly after your session.'
              : '$resolvedName accepted your ${existing.resolvedPackageName} booking. Tap to pay and confirm!',
          type: 'BOOKING_TRAINER_ASSIGNED',
          relatedId: bookingId,
          data: {
            'bookingId': bookingId,
            'trainerId': effectiveTrainerId,
            'trainerName': resolvedName,
            'status': isPayAfterSession ? 'CONFIRMED' : 'RESERVED',
          },
        );
      } catch (_) {}
      _localBroadcastRequests.removeWhere((r) => r.bookingId == bookingId);
      _broadcastStreamController.add(List.unmodifiable(_localBroadcastRequests));
      return {
        'success': true,
        'bookingId': bookingId,
        'trainerId': effectiveTrainerId,
        'trainerName': resolvedName,
        'status': isPayAfterSession ? 'CONFIRMED' : 'RESERVED',
      };
    }

    _localBroadcastRequests.removeWhere((r) => r.bookingId == bookingId);
    _broadcastStreamController.add(List.unmodifiable(_localBroadcastRequests));
    return {
      'success': true,
      'bookingId': bookingId,
      'trainerId': effectiveTrainerId,
      'trainerName': trainerName ?? 'Personal Coach',
      'status': AuthConfig.onlinePaymentsEnabled ? 'RESERVED' : 'CONFIRMED',
    };
  }

  /// Real-time stream of open Fixed-Plan broadcast requests for a specific trainer.
  /// Privacy-safe: exposes only plan, date/time, and general area/city pre-payment.
  Stream<List<BroadcastBookingRequestModel>> streamTrainerFixedBroadcastRequests(
    String trainerId,
  ) {
    if (trainerId.trim().isEmpty) {
      return replayValueStream(const <BroadcastBookingRequestModel>[]);
    }

    final listeners = <MultiStreamController<List<BroadcastBookingRequestModel>>>{};
    List<BroadcastBookingRequestModel> remotePending = const [];
    List<BroadcastBookingRequestModel> sparkPending = const [];
    StreamSubscription<QuerySnapshot>? remoteSub;
    StreamSubscription<DocumentSnapshot>? profileSub;
    StreamSubscription<QuerySnapshot>? sparkSub;
    StreamSubscription<List<BroadcastBookingRequestModel>>? localSub;
    String? activeSparkQueryKey;

    List<BroadcastBookingRequestModel> mergedRequests() {
      final byId = <String, BroadcastBookingRequestModel>{};
      for (final r in remotePending) {
        byId[r.bookingId.isNotEmpty ? r.bookingId : r.id] = r;
      }
      for (final s in sparkPending) {
        byId.putIfAbsent(s.bookingId.isNotEmpty ? s.bookingId : s.id, () => s);
      }
      for (final l in _localBroadcastRequests) {
        if (l.trainerId == trainerId && l.status == 'PENDING') {
          byId.putIfAbsent(l.bookingId.isNotEmpty ? l.bookingId : l.id, () => l);
        }
      }
      final cutoff = DateTime.now().subtract(const Duration(minutes: 2));
      final list = byId.values
          .where((r) {
            final created = r.createdAt;
            if (created == null) return true;
            return !created.isBefore(cutoff);
          })
          .toList()
        ..sort((a, b) {
          final aTs = a.createdAt ?? a.sessionDate;
          final bTs = b.createdAt ?? b.sessionDate;
          return bTs.compareTo(aTs);
        });
      return list;
    }

    void emit() {
      final data = mergedRequests();
      for (final c in listeners.toList()) {
        if (!c.isClosed) c.add(data);
      }
    }

    Future<void> attachSparkForProfile(Map<String, dynamic>? profileData) async {
      final fs = _firestore;
      if (fs == null || listeners.isEmpty) return;

      final status = (profileData?['verificationStatus'] ?? '').toString().trim().toUpperCase();
      final isActive = profileData?['isActive'] == true;
      if (status != 'APPROVED' || !isActive) {
        await sparkSub?.cancel();
        sparkSub = null;
        activeSparkQueryKey = null;
        if (sparkPending.isNotEmpty) {
          sparkPending = const [];
          emit();
        }
        return;
      }

      String pref = (profileData?['trainsGenderPreference'] ?? '').toString().trim().toUpperCase();
      String genderStr = (profileData?['gender'] ?? '').toString().trim().toUpperCase();
      if (pref.isEmpty && genderStr.isEmpty) {
        try {
          final uDoc = await fs.collection(FirestoreCollections.users).doc(trainerId).get();
          genderStr = (uDoc.data()?['gender'] ?? '').toString().trim().toUpperCase();
        } catch (_) {}
      }

      String? queryGenderFilter;
      if (pref == 'ANYONE') {
        queryGenderFilter = null;
      } else if (pref == 'MEN' || (pref.isEmpty && genderStr == 'MALE')) {
        queryGenderFilter = 'MALE';
      } else if (pref == 'WOMEN' || (pref.isEmpty && genderStr == 'FEMALE')) {
        queryGenderFilter = 'FEMALE';
      } else {
        return;
      }

      final tCityId = (profileData?['cityId'] ?? '').toString().trim();
      final rawAreas = profileData?['serviceAreas'];
      final tArea = <String>[
        if (rawAreas is List) ...rawAreas.map((e) => e.toString().trim()),
        (profileData?['serviceArea'] ?? '').toString().trim(),
      ].where((e) => e.isNotEmpty).join(', ');
      final nextKey = '$queryGenderFilter|$tCityId|$tArea';
      if (sparkSub != null && activeSparkQueryKey == nextKey) return;

      await sparkSub?.cancel();
      sparkSub = null;
      activeSparkQueryKey = nextKey;

      Query<Map<String, dynamic>> sparkQuery = fs
          .collection(FirestoreCollections.fixedBroadcasts)
          .where('status', isEqualTo: 'PENDING')
          .where('trainerId', isEqualTo: '');
      if (queryGenderFilter != null) {
        sparkQuery = sparkQuery.where('clientGender', isEqualTo: queryGenderFilter);
      }

      sparkSub = sparkQuery.snapshots().listen(
        (snap) {
          sparkPending = snap.docs
              .where((d) {
                final m = d.data();
                final declined = m['declinedTrainerIds'];
                if (declined is List && declined.contains(trainerId)) {
                  return false;
                }
                return _matchesBroadcastCity(
                  trainerCityId: tCityId,
                  trainerServiceArea: tArea,
                  broadcastCityId: (m['cityId'] ?? '').toString(),
                  broadcastCityName: (m['city'] ?? '').toString(),
                );
              })
              .map(BroadcastBookingRequestModel.fromDocument)
              .toList();
          emit();
        },
        onError: (_) => emit(),
      );
    }

    void ensureUpstream() {
      localSub ??= _broadcastStreamController.stream.listen((_) => emit());
      final fs = _firestore;
      if (fs != null && remoteSub == null) {
        final query = fs
            .collection(FirestoreCollections.bookingRequests)
            .where('trainerId', isEqualTo: trainerId);
        remoteSub = query.snapshots().listen(
          (snap) {
            remotePending = snap.docs
                .where((d) {
                  final m = d.data();
                  final ft = (m['flowType'] ?? '').toString().toUpperCase();
                  final st = (m['status'] ?? '').toString().toUpperCase();
                  return ft == 'FIXED_PLAN_BROADCAST' && st == 'PENDING';
                })
                .map(BroadcastBookingRequestModel.fromDocument)
                .toList();
            emit();
          },
          onError: (_) => emit(),
        );
      }
      if (fs != null && profileSub == null && _currentAuthUid == trainerId) {
        profileSub = fs
            .collection(FirestoreCollections.trainerProfiles)
            .doc(trainerId)
            .snapshots()
            .listen(
          (profSnap) {
            attachSparkForProfile(profSnap.data());
          },
          onError: (_) {},
        );
      }
    }

    Future<void> stopUpstreamIfIdle() async {
      if (listeners.isNotEmpty) return;
      final rSub = remoteSub;
      final pSub = profileSub;
      final sSub = sparkSub;
      final lSub = localSub;
      remoteSub = null;
      profileSub = null;
      sparkSub = null;
      localSub = null;
      activeSparkQueryKey = null;
      await rSub?.cancel();
      await pSub?.cancel();
      await sSub?.cancel();
      await lSub?.cancel();
    }

    return Stream<List<BroadcastBookingRequestModel>>.multi((controller) {
      listeners.add(controller);
      controller.add(mergedRequests());
      ensureUpstream();

      controller.onCancel = () async {
        listeners.remove(controller);
        await stopUpstreamIfIdle();
      };
    });
  }

  Future<DocumentReference<Map<String, dynamic>>?> _resolveSparkBookingDocRef(
    String bookingId,
  ) async {
    final fs = _firestore;
    if (fs == null || bookingId.trim().isEmpty) return null;
    for (final col in [
      FirestoreCollections.fixedBroadcasts,
      FirestoreCollections.directRequests,
    ]) {
      final ref = fs.collection(col).doc(bookingId);
      final snap = await ref.get();
      if (snap.exists) return ref;
    }
    return null;
  }

  /// Play Store Pay-After-Session confirmation (when online Razorpay gateway is deferred).
  /// Reveals exact address & client details strictly after confirmation (`status = CONFIRMED`).
  Future<BookingModel> confirmBookingPayAfterSession({
    required String bookingId,
  }) async {
    final idx = _bookings.indexWhere((b) => b.id == bookingId);
    BookingModel? current = idx >= 0 ? _bookings[idx] : null;
    final sparkRef = await _resolveSparkBookingDocRef(bookingId);
    if (current == null && sparkRef != null) {
      final snap = await sparkRef.get();
      if (snap.exists) current = BookingModel.fromDocument(snap);
    }
    if (current == null) {
      throw const AuthException('Booking record not found.');
    }

    String resolvedName = (current.clientName ?? '').trim();
    String resolvedPhone = (current.clientPhone ?? '').trim();
    String resolvedExactAddress = (current.exactAddress ?? '').trim();

    final fs = _firestore;
    final authUser = () {
      try {
        return FirebaseAuth.instance.currentUser;
      } catch (_) {
        return null;
      }
    }();
    if (resolvedName.isEmpty && authUser?.displayName?.trim().isNotEmpty == true) {
      resolvedName = authUser!.displayName!.trim();
    }
    if ((resolvedName.isEmpty || resolvedPhone.isEmpty) &&
        fs != null &&
        current.clientId.isNotEmpty) {
      try {
        final uSnap = await fs
            .collection(FirestoreCollections.users)
            .doc(current.clientId)
            .get();
        final uData = uSnap.data() ?? const <String, dynamic>{};
        if (resolvedName.isEmpty) {
          resolvedName = (uData['displayName'] ?? uData['name'] ?? '')
              .toString()
              .trim();
        }
        if (resolvedPhone.isEmpty) {
          resolvedPhone = (uData['phoneNumber'] ?? uData['phone'] ?? '')
              .toString()
              .trim();
        }
      } catch (_) {}
    }

    Map<String, dynamic>? updatedWorkoutLocation = current.workoutLocation != null
        ? Map<String, dynamic>.from(current.workoutLocation!)
        : null;
    final addressId = (updatedWorkoutLocation?['addressId'] ?? '').toString().trim();
    if (resolvedExactAddress.isEmpty && current.clientId.isNotEmpty) {
      try {
        final addr = addressId.isNotEmpty
            ? await ClientAddressService.instance.getAddressById(
                current.clientId,
                addressId,
              )
            : await ClientAddressService.instance.getDefaultAddress(
                current.clientId,
              );
        if (addr != null) {
          resolvedExactAddress = addr.fullAddress;
          updatedWorkoutLocation = {
            ...?updatedWorkoutLocation,
            'addressId': addr.id,
            'label': addr.label,
            'area': addr.area,
            'city': addr.city,
            'fullAddress': addr.fullAddress,
            'isExactShared': true,
          };
        }
      } catch (_) {}
    }
    if (updatedWorkoutLocation != null) {
      updatedWorkoutLocation['isExactShared'] = true;
    }

    final now = DateTime.now();
    final updated = current.copyWith(
      status: BookingStatus.confirmed,
      paymentStatus: PaymentStatus.payAfterSession,
      clientName: resolvedName.isNotEmpty ? resolvedName : current.clientName,
      clientPhone: resolvedPhone.isNotEmpty ? resolvedPhone : current.clientPhone,
      exactAddress:
          resolvedExactAddress.isNotEmpty ? resolvedExactAddress : current.exactAddress,
      workoutLocation: updatedWorkoutLocation ?? current.workoutLocation,
      confirmedAt: now,
      updatedAt: now,
    );

    if (idx >= 0) {
      _bookings[idx] = updated;
    } else {
      _bookings.insert(0, updated);
    }
    _notify();
    await _persistClientBookings(updated.clientId);

    if (sparkRef != null &&
        _currentAuthUid != null &&
        _currentAuthUid == updated.clientId) {
      try {
        await sparkRef.update(<String, dynamic>{
          'status': 'CONFIRMED',
          'paymentStatus': 'PAY_AFTER_SESSION',
          'paymentMethod': 'PAY_AFTER_SESSION',
          'confirmedAt': FieldValue.serverTimestamp(),
          if (resolvedName.isNotEmpty) 'clientName': resolvedName,
          if (resolvedPhone.isNotEmpty) 'clientPhone': resolvedPhone,
          if (resolvedExactAddress.isNotEmpty) 'exactAddress': resolvedExactAddress,
          'workoutLocation': ?updatedWorkoutLocation,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      } catch (e) {
        debugPrint('Spark confirmBookingPayAfterSession update notice: $e');
      }
    }

    if (updated.trainerId.isNotEmpty) {
      try {
        await NotificationService.instance.sendNotification(
          userId: updated.trainerId,
          title: 'Booking Confirmed!',
          body:
              '${updated.displayClientName} confirmed your ${updated.resolvedPackageName} session (Pay After Session). Full address is now unlocked.',
          type: 'BOOKING_CONFIRMED',
          relatedId: updated.id,
        );
      } catch (_) {}
    }

    return updated;
  }

  /// Trainer accepts a booking in real-time via `trainerAcceptBookingRequest` Cloud Function.
  Future<void> acceptBooking(String bookingId) async {
    final index = _bookings.indexWhere((b) => b.id == bookingId);
    final now = DateTime.now();
    final expiresAt = now.add(const Duration(minutes: 15));

    if (index >= 0) {
      final current = _bookings[index];
      final shouldConfirmImmediately =
          current.paymentStatus == PaymentStatus.completed ||
              current.paymentStatus == PaymentStatus.payAfterSession ||
              !AuthConfig.onlinePaymentsEnabled;
      final updated = current.copyWith(
        status: shouldConfirmImmediately
            ? BookingStatus.confirmed
            : BookingStatus.reserved,
        paymentStatus: shouldConfirmImmediately
            ? (current.paymentStatus == PaymentStatus.completed
                ? PaymentStatus.completed
                : PaymentStatus.payAfterSession)
            : PaymentStatus.pending,
        reservedAt: shouldConfirmImmediately ? null : now,
        expiresAt: shouldConfirmImmediately ? null : expiresAt,
        confirmedAt: shouldConfirmImmediately ? now : null,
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
      try {
        final sparkRef = await _resolveSparkBookingDocRef(bookingId);
        if (sparkRef != null) {
          final snap = await sparkRef.get();
          final isPayAfterSession = ((snap.data()?['paymentStatus']) ?? '')
                  .toString()
                  .trim()
                  .toUpperCase() ==
              'PAY_AFTER_SESSION' ||
              !AuthConfig.onlinePaymentsEnabled;
          await sparkRef.update(
            isPayAfterSession
                ? {
                    'status': 'CONFIRMED',
                    'confirmedAt': FieldValue.serverTimestamp(),
                    'updatedAt': FieldValue.serverTimestamp(),
                  }
                : {
                    'status': 'RESERVED',
                    'paymentStatus': 'PENDING',
                    'reservedAt': FieldValue.serverTimestamp(),
                    'expiresAt': Timestamp.fromDate(expiresAt),
                    'updatedAt': FieldValue.serverTimestamp(),
                  },
          );
        }
      } catch (err) {
        debugPrint('Spark direct_requests accept notice: $err');
      }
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
      try {
        final sparkRef = await _resolveSparkBookingDocRef(bookingId);
        if (sparkRef != null) {
          await sparkRef.update({
            'status': 'REJECTED',
            'cancellationReason': (reason != null && reason.trim().isNotEmpty)
                ? 'Declined by coach: ${reason.trim()}'
                : 'Declined by coach',
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
      } catch (err) {
        debugPrint('Spark direct_requests reject notice: $err');
      }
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

    // Step 1.2: Direct writes to `bookings` are blocked; update Spark doc cleanly if present.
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
      try {
        final sparkRef = await _resolveSparkBookingDocRef(bookingId);
        if (sparkRef != null) {
          await sparkRef.update({
            'status': 'COMPLETED',
            'completedAt': FieldValue.serverTimestamp(),
            'completedBy': booking.trainerId,
            'sessionsCompleted': currentCompleted + 1,
            if (sessionNotes != null && sessionNotes.trim().isNotEmpty)
              'notes': updated.notes,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
      } catch (err) {
        debugPrint('Spark booking complete notice: $err');
      }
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
    BookingStatus? previousStatus;
    if (index >= 0) {
      final current = _bookings[index];
      previousStatus = current.status;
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
      try {
        final sparkRef = await _resolveSparkBookingDocRef(bookingId);
        if (sparkRef != null) {
          final sparkStatus = isTrainer
              ? 'CANCELLED_TRAINER'
              : (previousStatus == BookingStatus.confirmed
                  ? 'CANCELLED_CLIENT_EARLY'
                  : 'CANCELLED');
          await sparkRef.update({
            'status': sparkStatus,
            'cancellationReason': reason?.trim().isNotEmpty == true
                ? reason!.trim()
                : (isTrainer ? 'TRAINER_CANCELLED' : 'USER_CANCELLED'),
            'cancelledAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
        }
      } catch (err) {
        debugPrint('Spark booking cancel notice: $err');
      }
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _cancelFirestoreSubs();
    _streamController.close();
    _broadcastStreamController.close();
    super.dispose();
  }
}
