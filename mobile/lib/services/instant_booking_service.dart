import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../core/constants/firestore_collections.dart';
import '../core/utils/stream_helpers.dart';
import '../shared/models/client_address_model.dart';
import '../shared/models/instant_booking_models.dart';
import '../shared/models/trainer_profile_model.dart';

/// Order details returned by `createInstantBookingOrder` (live backend mode).
class InstantBookingOrder {
  final String orderId;
  final int amountPaise;
  final String currency;
  final String keyId;
  final String paymentDocId;
  final String receiptNumber;
  final int priceRupees;
  final int expirySeconds;
  final int sirenDurationSeconds;
  final String area;
  final String city;

  const InstantBookingOrder({
    required this.orderId,
    required this.amountPaise,
    required this.currency,
    required this.keyId,
    required this.paymentDocId,
    required this.receiptNumber,
    required this.priceRupees,
    required this.expirySeconds,
    required this.sirenDurationSeconds,
    required this.area,
    required this.city,
  });

  factory InstantBookingOrder.fromMap(Map<dynamic, dynamic> map) {
    return InstantBookingOrder(
      orderId: (map['orderId'] ?? '').toString(),
      amountPaise: (map['amount'] as num?)?.toInt() ?? 0,
      currency: (map['currency'] ?? 'INR').toString(),
      keyId: (map['keyId'] ?? '').toString(),
      paymentDocId: (map['paymentDocId'] ?? '').toString(),
      receiptNumber: (map['receiptNumber'] ?? '').toString(),
      priceRupees: (map['priceRupees'] as num?)?.toInt() ?? 999,
      expirySeconds: (map['expirySeconds'] as num?)?.toInt() ?? 120,
      sirenDurationSeconds: (map['sirenDurationSeconds'] as num?)?.toInt() ?? 60,
      area: (map['area'] ?? '').toString(),
      city: (map['city'] ?? '').toString(),
    );
  }
}

/// Service powering Instant Booking dispatch, accept/decline, and expiry/cancellation.
///
/// When [useDirectFirestoreMode] is `true`, no payment gateway or undeployed
/// Cloud Functions are required—real-time bidirectional signaling uses
/// `conversations` (flagged `isInstantBookingAlert: true` and hidden from the
/// Messages tab), `users/{uid}/settings/instant_active`, and `bookings`, all of
/// which are already permitted by the live published Firestore rules (even when
/// `notifications` creation is locked to Cloud Functions). Flip to `false` once
/// the Razorpay Cloud Functions are deployed.
class InstantBookingService {
  static final InstantBookingService instance = InstantBookingService._internal();
  factory InstantBookingService() => instance;
  InstantBookingService._internal();

  /// Toggle for pre-gateway direct real-time mode (no Cloud Functions needed).
  /// Step 1.2: Always route Instant Booking through Cloud Functions so pricing,
  /// booking creation, payment verification, and trainer alerts cannot be spoofed.
  static const bool useDirectFirestoreMode = false;

  static const String _activeStateDocId = 'instant_active';

  static String _alertDocId(String bookingId, String trainerId) =>
      'instant_${bookingId}_$trainerId';

  FirebaseFirestore? get _firestore {
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  FirebaseFunctions get _functions => FirebaseFunctions.instance;

  DocumentReference<Map<String, dynamic>> _activeStateRef(String clientId) =>
      _firestore!
          .collection(FirestoreCollections.users)
          .doc(clientId)
          .collection(FirestoreCollections.userSettings)
          .doc(_activeStateDocId);

  Future<InstantBookingConfig> fetchConfig() async {
    final fs = _firestore;
    if (fs == null) return const InstantBookingConfig();
    try {
      final snap = await fs
          .collection(FirestoreCollections.platformSettings)
          .doc('instant_booking_config')
          .get();
      return InstantBookingConfig.fromMap(snap.data());
    } catch (e) {
      debugPrint('InstantBookingService config fallback: $e');
      return const InstantBookingConfig();
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Direct Real-Time Mode (No Payment Gateway / No Undeployed Cloud Functions)
  // ───────────────────────────────────────────────────────────────────────────

  bool _citiesMatch(String clientCity, String trainerCity) {
    String norm(String v) => v
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\bcity\b'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final c = norm(clientCity);
    final t = norm(trainerCity);
    if (c.isEmpty || t.isEmpty) return false;
    return c == t || t.contains(c) || c.contains(t);
  }

  /// Broadcasts a real-time Instant Booking alert directly through Firestore
  /// (treating payment as completed for pre-gateway mode).
  Future<String> startDirectInstantBooking({
    required ClientAddressModel address,
    required String goal,
    String notes = '',
  }) async {
    final fs = _firestore;
    final user = FirebaseAuth.instance.currentUser;
    if (fs == null || user == null) {
      throw StateError('Please sign in to create an Instant Booking.');
    }

    final clientId = user.uid;
    final config = await fetchConfig();

    final userSnap =
        await fs.collection(FirestoreCollections.users).doc(clientId).get();
    final userData = userSnap.data() ?? const <String, dynamic>{};
    final clientGender =
        (userData['gender'] ?? 'MALE').toString().trim().toUpperCase();
    final clientName =
        (userData['displayName'] ?? user.displayName ?? 'TRAIN Z Athlete')
            .toString()
            .trim();
    final clientFirstName =
        clientName.isNotEmpty ? clientName.split(' ').first : 'Athlete';
    final clientPhone =
        (userData['phoneNumber'] ?? user.phoneNumber ?? '').toString().trim();

    // Query approved, active trainers (matches existing live Firestore rule).
    final trainersSnap = await fs
        .collection(FirestoreCollections.trainerProfiles)
        .where('verificationStatus', isEqualTo: 'APPROVED')
        .where('isActive', isEqualTo: true)
        .get();

    final notified = <Map<String, dynamic>>[];
    for (final doc in trainersSnap.docs) {
      if (doc.id == clientId) continue;
      final t = doc.data();

      // Same-gender matching
      final trainerGender = (t['gender'] ?? '').toString().trim().toUpperCase();
      if (clientGender.isNotEmpty &&
          trainerGender.isNotEmpty &&
          clientGender != trainerGender) {
        continue;
      }

      // City matching (if trainer has a city set)
      final trainerCity =
          (t['city'] ?? t['cityId'] ?? t['primaryCity'] ?? '').toString();
      if (address.city.trim().isNotEmpty &&
          trainerCity.trim().isNotEmpty &&
          !_citiesMatch(address.city, trainerCity)) {
        continue;
      }

      // Travel radius matching (if both coords exist)
      double? distanceKm;
      final tLat = (t['latitude'] as num?)?.toDouble() ??
          (t['lat'] as num?)?.toDouble();
      final tLng = (t['longitude'] as num?)?.toDouble() ??
          (t['lng'] as num?)?.toDouble();
      final radiusKm = (t['travelRadiusKm'] as num?)?.toDouble() ?? 15.0;
      if (tLat != null && tLng != null && tLat != 0 && tLng != 0) {
        distanceKm = double.parse(
          calculateHaversineDistanceKm(
            tLat,
            tLng,
            address.latitude,
            address.longitude,
          ).toStringAsFixed(1),
        );
        if (radiusKm > 0 && distanceKm > radiusKm) {
          continue;
        }
      }

      notified.add({
        'trainerId': doc.id,
        'distanceKm': distanceKm,
      });
    }

    final now = DateTime.now();
    final bookingId = 'inst_${now.millisecondsSinceEpoch}';
    final expiresAt = now.add(Duration(seconds: config.expirySeconds));
    final sirenExpiresAt =
        now.add(Duration(seconds: config.sirenDurationSeconds));
    final payoutAmount = (config.priceRupees * 0.85).round();
    final initialStatus =
        notified.isNotEmpty ? 'SEARCHING_TRAINER' : 'NO_TRAINER_FOUND';
    final notifiedIds = notified.map((e) => e['trainerId'] as String).toList();

    final batch = fs.batch();

    // 1. Save client's private active Instant Booking state (`users/{uid}/settings`).
    batch.set(_activeStateRef(clientId), {
      'bookingId': bookingId,
      'status': initialStatus,
      'refundStatus': notified.isEmpty ? 'PROCESSED' : null,
      'clientId': clientId,
      'clientName': clientName,
      'clientPhone': clientPhone,
      'clientGender': clientGender,
      'goal': goal.trim(),
      'notes': notes.trim(),
      'totalPrice': config.priceRupees,
      'trainerPayoutAmount': payoutAmount,
      'currency': config.currency,
      'sessionDurationMinutes': config.sessionDurationMinutes,
      'addressId': address.id,
      'addressLabel': address.label,
      'area': address.area,
      'city': address.city,
      'exactAddress': address.fullAddress,
      'isExactAddressShared': false,
      'notifiedTrainerIds': notifiedIds,
      'notifiedCount': notifiedIds.length,
      'assignedTrainerId': null,
      'trainerName': null,
      'trainerPhotoUrl': null,
      'paymentStatus': 'COMPLETED',
      'paymentMethod': 'DIRECT_NO_GATEWAY',
      'expiresAt': Timestamp.fromDate(expiresAt),
      'sirenExpiresAt': Timestamp.fromDate(sirenExpiresAt),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    // 2. Broadcast siren alert docs via `conversations` (bidirectional, allowed by
    //    both HEAD & hardened Firestore rules, hidden from the Messages inbox via
    //    `isInstantBookingAlert: true`). Strict privacy: ONLY area & city included.
    for (final entry in notified) {
      final trainerId = entry['trainerId'] as String;
      final docId = _alertDocId(bookingId, trainerId);
      final convRef =
          fs.collection(FirestoreCollections.conversations).doc(docId);
      batch.set(convRef, {
        'id': docId,
        'bookingId': '', // passes live conversations create rule
        'clientId': clientId,
        'trainerId': trainerId,
        'isInstantBookingAlert': true,
        'instantStatus': 'PENDING',
        'instantBookingId': bookingId,
        'clientUnreadCount': 0,
        'trainerUnreadCount': 0,
        'instantData': {
          'bookingId': bookingId,
          'instantGroupId': bookingId,
          'clientId': clientId,
          'clientFirstName': clientFirstName,
          'goal': goal.trim(),
          'area': address.area.trim(),
          'city': address.city.trim(),
          'priceRupees': config.priceRupees,
          'trainerPayoutAmount': payoutAmount,
          'distanceKm': entry['distanceKm'],
          'sessionDurationMinutes': config.sessionDurationMinutes,
          'notes': notes.trim(),
          'expiresAtIso': expiresAt.toIso8601String(),
          'sirenExpiresAtIso': sirenExpiresAt.toIso8601String(),
        },
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    await batch.commit();
    return bookingId;
  }

  /// Called on the client status screen when the first trainer accepts in direct mode.
  /// Creates the real `bookings/{bookingId}` doc, unlocks exact address for the winner,
  /// and cancels all other trainers' sirens immediately.
  Future<void> _finalizeDirectMatch({
    required String clientId,
    required String bookingId,
    required Map<String, dynamic> alertDoc,
  }) async {
    final fs = _firestore;
    if (fs == null) return;

    final trainerId = (alertDoc['trainerId'] ?? '').toString().trim();
    if (trainerId.isEmpty) return;

    final stateRef = _activeStateRef(clientId);
    final stateSnap = await stateRef.get();
    final state = stateSnap.data();
    if (state == null) return;
    if (state['bookingId'] != bookingId || state['status'] != 'SEARCHING_TRAINER') {
      return;
    }

    final trainerName = (alertDoc['instantAcceptedByName'] ?? 'Coach').toString();
    final trainerPhotoUrl = alertDoc['instantAcceptedByPhoto']?.toString();
    final trainerGender =
        (alertDoc['instantAcceptedByGender'] ?? state['clientGender'] ?? 'MALE')
            .toString()
            .trim()
            .toUpperCase();
    final exactAddress = (state['exactAddress'] ?? '').toString().trim();
    final area = (state['area'] ?? '').toString().trim();
    final city = (state['city'] ?? '').toString().trim();
    final goal = (state['goal'] ?? 'Personal Training').toString();
    final price = (state['totalPrice'] as num?)?.toInt() ?? 999;
    final notifiedIds = List<String>.from(state['notifiedTrainerIds'] ?? const []);
    final now = DateTime.now();

    final batch = fs.batch();

    // Update client's live state to CONFIRMED immediately.
    batch.update(stateRef, {
      'status': 'CONFIRMED',
      'assignedTrainerId': trainerId,
      'trainerId': trainerId,
      'trainerName': trainerName,
      'trainerPhotoUrl': trainerPhotoUrl,
      'isExactAddressShared': true,
      'updatedAt': FieldValue.serverTimestamp(),
    });

    // Create real booking doc (`bookings/{bookingId}`). Uses `bookingMode: 'INSTANT'`
    // so it remains compatible even if `flowType == 'INSTANT'` is locked down later.
    final bookingRef = fs.collection(FirestoreCollections.bookings).doc(bookingId);
    batch.set(bookingRef, {
      'id': bookingId,
      'bookingMode': 'INSTANT',
      'clientId': clientId,
      'clientName': state['clientName'] ?? 'TRAIN Z Athlete',
      'clientPhone': state['clientPhone'] ?? '',
      'clientGender': state['clientGender'] ?? trainerGender,
      'trainerId': trainerId,
      'trainerName': trainerName,
      'trainerPhotoUrl': trainerPhotoUrl,
      'trainerGender': trainerGender,
      'goal': goal,
      'workoutType': goal,
      'notes': state['notes'] ?? '',
      'sessionDate': Timestamp.fromDate(now),
      'startTime': 'NOW (within 60 min)',
      'endTime': '${state['sessionDurationMinutes'] ?? 60} min',
      'status': 'CONFIRMED',
      'paymentStatus': 'COMPLETED',
      'paymentMethod': 'DIRECT_NO_GATEWAY',
      'isSimulatedPayment': true,
      'packagePrice': price,
      'totalPrice': price,
      'sessionsCount': 1,
      'totalSessions': 1,
      'meetingLocation': exactAddress.isNotEmpty ? exactAddress : '$area, $city',
      'exactAddress': exactAddress,
      'workoutLocation': {
        'addressId': state['addressId'] ?? '',
        'label': state['addressLabel'] ?? 'Home',
        'area': area,
        'city': city,
        'fullAddress': exactAddress,
        'isExactShared': true,
      },
      'confirmedAt': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    // Unlock exact address on the winning trainer's alert doc.
    batch.update(
      fs
          .collection(FirestoreCollections.conversations)
          .doc(_alertDocId(bookingId, trainerId)),
      {
        'instantStatus': 'CONFIRMED',
        'instantExactAddress': exactAddress,
        'updatedAt': FieldValue.serverTimestamp(),
      },
    );

    // Cancel all other trainers' sirens immediately.
    for (final otherId in notifiedIds) {
      if (otherId == trainerId) continue;
      batch.update(
        fs
            .collection(FirestoreCollections.conversations)
            .doc(_alertDocId(bookingId, otherId)),
        {
          'instantStatus': 'TAKEN_BY_OTHER',
          'updatedAt': FieldValue.serverTimestamp(),
        },
      );
    }

    await batch.commit();
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Live Backend Cloud Functions Mode (used when useDirectFirestoreMode = false)
  // ───────────────────────────────────────────────────────────────────────────

  Future<InstantBookingOrder> createOrder({
    required String addressId,
    required String goal,
    String notes = '',
  }) async {
    final callable = _functions.httpsCallable('createInstantBookingOrder');
    final res = await callable.call({
      'addressId': addressId,
      'goal': goal,
      'notes': notes.trim(),
    });
    final data = res.data is Map ? res.data as Map : const {};
    return InstantBookingOrder.fromMap(data);
  }

  Future<String> verifyAndBroadcast({
    required String paymentDocId,
    required String razorpayOrderId,
    required String razorpayPaymentId,
    required String razorpaySignature,
    String paymentMethod = 'ONLINE',
  }) async {
    final callable =
        _functions.httpsCallable('verifyAndBroadcastInstantBooking');
    final res = await callable.call({
      'paymentDocId': paymentDocId,
      'razorpayOrderId': razorpayOrderId,
      'razorpayPaymentId': razorpayPaymentId,
      'razorpaySignature': razorpaySignature,
      'paymentMethod': paymentMethod,
    });
    final data = res.data is Map ? res.data as Map : const {};
    return (data['bookingId'] ?? '').toString();
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Shared Operations (auto-routed by useDirectFirestoreMode)
  // ───────────────────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> respondToAlert({
    required String bookingId,
    required bool accept,
    String clientId = '',
    String requestNotificationId = '',
  }) async {
    if (!useDirectFirestoreMode) {
      final callable = _functions.httpsCallable('respondToInstantBooking');
      final res = await callable.call({
        'bookingId': bookingId,
        'action': accept ? 'ACCEPT' : 'DECLINE',
      });
      return res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : const {};
    }

    final fs = _firestore;
    final user = FirebaseAuth.instance.currentUser;
    if (fs == null || user == null) {
      throw StateError('Trainer must be signed in.');
    }

    final docId = requestNotificationId.trim().isNotEmpty
        ? requestNotificationId.trim()
        : _alertDocId(bookingId, user.uid);
    final convRef = fs.collection(FirestoreCollections.conversations).doc(docId);

    if (!accept) {
      await convRef.update({
        'instantStatus': 'DECLINED',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return const {'success': true, 'status': 'DECLINED'};
    }

    final tSnap = await fs
        .collection(FirestoreCollections.trainerProfiles)
        .doc(user.uid)
        .get();
    final tData = tSnap.data() ?? const <String, dynamic>{};
    final trainerName = (tData['displayName'] ??
            tData['fullName'] ??
            user.displayName ??
            'Coach')
        .toString();
    final trainerPhotoUrl = tData['photoUrl']?.toString();
    final trainerGender =
        (tData['gender'] ?? 'MALE').toString().trim().toUpperCase();

    final current = await convRef.get();
    final currentStatus = (current.data()?['instantStatus'] ?? '').toString();
    if (currentStatus != 'PENDING') {
      throw StateError('Another trainer has already accepted this booking.');
    }

    await convRef.update({
      'instantStatus': 'ACCEPTED',
      'instantAcceptedByName': trainerName,
      'instantAcceptedByPhoto': trainerPhotoUrl,
      'instantAcceptedByGender': trainerGender,
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return {'success': true, 'status': 'ACCEPTED', 'bookingId': bookingId};
  }

  Future<Map<String, dynamic>> cancelOrExpire({
    required String bookingId,
    bool expired = false,
  }) async {
    if (!useDirectFirestoreMode) {
      final callable = _functions.httpsCallable('cancelOrExpireInstantBooking');
      final res = await callable.call({
        'bookingId': bookingId,
        'reason': expired ? 'EXPIRED' : 'CANCELLED_BY_CLIENT',
      });
      return res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : const {};
    }

    final fs = _firestore;
    final user = FirebaseAuth.instance.currentUser;
    if (fs == null || user == null) return const {};

    final ref = _activeStateRef(user.uid);
    final snap = await ref.get();
    final data = snap.data();
    if (data == null || data['bookingId'] != bookingId) return const {};
    if (data['status'] != 'SEARCHING_TRAINER') {
      return {'success': true, 'status': data['status']};
    }

    final nextStatus = expired ? 'EXPIRED' : 'CANCELLED_BY_CLIENT';
    final alertStatus = expired ? 'EXPIRED' : 'CANCELLED';
    final notifiedIds = List<String>.from(data['notifiedTrainerIds'] ?? const []);
    final batch = fs.batch();

    batch.update(ref, {
      'status': nextStatus,
      'refundStatus': 'PROCESSED',
      'updatedAt': FieldValue.serverTimestamp(),
    });

    for (final tid in notifiedIds) {
      batch.update(
        fs
            .collection(FirestoreCollections.conversations)
            .doc(_alertDocId(bookingId, tid)),
        {
          'instantStatus': alertStatus,
          'updatedAt': FieldValue.serverTimestamp(),
        },
      );
    }

    await batch.commit();
    return {'success': true, 'status': nextStatus, 'refundStatus': 'PROCESSED'};
  }

  /// Client real-time status stream.
  Stream<InstantBookingStatusSnapshot?> streamBookingStatus(String bookingId) {
    final fs = _firestore;
    if (fs == null || bookingId.trim().isEmpty) return replayValueStream(null);

    if (!useDirectFirestoreMode) {
      final docRef = fs
          .collection(FirestoreCollections.bookings)
          .doc(bookingId);
      return createReplayBroadcastStream(() {
        return docRef.snapshots().map((snap) => snap.exists
            ? InstantBookingStatusSnapshot.fromDocument(snap)
            : null);
      });
    }

    final clientId = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (clientId.isEmpty) return replayValueStream(null);

    return createReplayBroadcastStream(() {
      late StreamController<InstantBookingStatusSnapshot?> controller;
      StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? stateSub;
      StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? replySub;
      bool finalizing = false;

      controller = StreamController<InstantBookingStatusSnapshot?>(
        onListen: () {
          stateSub = _activeStateRef(clientId).snapshots().listen(
            (snap) {
              if (controller.isClosed) return;
              final data = snap.data();
              if (data == null || data['bookingId'] != bookingId) {
                controller.add(null);
                return;
              }
              controller.add(
                InstantBookingStatusSnapshot.fromMap(data, bookingId: bookingId),
              );
            },
            onError: (Object err, StackTrace st) {
              if (!controller.isClosed) controller.addError(err, st);
            },
          );

          // Watch trainer replies on `conversations` where `clientId == uid` (single-field query).
          replySub = fs
              .collection(FirestoreCollections.conversations)
              .where('clientId', isEqualTo: clientId)
              .snapshots()
              .listen((snap) async {
            if (finalizing) return;
            final accepts = snap.docs.where((d) {
              final m = d.data();
              return m['isInstantBookingAlert'] == true &&
                  m['instantBookingId'] == bookingId &&
                  m['instantStatus'] == 'ACCEPTED';
            }).toList();
            if (accepts.isEmpty) return;

            accepts.sort((a, b) {
              final ta = a.data()['updatedAt'];
              final tb = b.data()['updatedAt'];
              final da = ta is Timestamp ? ta.toDate() : DateTime.now();
              final db = tb is Timestamp ? tb.toDate() : DateTime.now();
              return da.compareTo(db);
            });

            final winnerDoc = accepts.first.data();
            finalizing = true;
            try {
              await _finalizeDirectMatch(
                clientId: clientId,
                bookingId: bookingId,
                alertDoc: winnerDoc,
              );
            } catch (e) {
              debugPrint('Direct instant match finalize error: $e');
              finalizing = false;
            }
          });
        },
        onCancel: () async {
          await stateSub?.cancel();
          await replySub?.cancel();
        },
      );

      return controller.stream;
    });
  }

  /// Trainer real-time listener for incoming pending Instant Booking siren alerts.
  Stream<List<InstantBookingAlert>> streamTrainerPendingAlerts(String trainerId) {
    final fs = _firestore;
    if (fs == null || trainerId.trim().isEmpty) return replayValueStream(const []);

    if (!useDirectFirestoreMode) {
      final query = fs
          .collection(FirestoreCollections.bookingRequests)
          .where('trainerId', isEqualTo: trainerId)
          .where('flowType', isEqualTo: 'INSTANT')
          .where('status', isEqualTo: 'PENDING');
      return createReplayBroadcastStream(() {
        return query.snapshots().map((snap) {
          final now = DateTime.now();
          final list = snap.docs
              .map((d) => InstantBookingAlert.fromDocument(d))
              .where((a) => a.expiresAt.isAfter(now))
              .toList();
          list.sort((a, b) => a.expiresAt.compareTo(b.expiresAt));
          return list;
        });
      });
    }

    // Single-field equality query on `conversations` (no composite index needed).
    final query = fs
        .collection(FirestoreCollections.conversations)
        .where('trainerId', isEqualTo: trainerId);
    return createReplayBroadcastStream(() {
      return query.snapshots().map((snap) {
        final now = DateTime.now();
        final active = <InstantBookingAlert>[];

        for (final doc in snap.docs) {
          final m = doc.data();
          if (m['isInstantBookingAlert'] != true) continue;
          if (m['instantStatus'] != 'PENDING') continue;

          final payload = m['instantData'] is Map
              ? Map<String, dynamic>.from(m['instantData'] as Map)
              : const <String, dynamic>{};
          final alert = InstantBookingAlert.fromMap(payload, id: doc.id);
          if (alert.bookingId.isNotEmpty && alert.expiresAt.isAfter(now)) {
            active.add(alert);
          }
        }

        active.sort((a, b) => a.expiresAt.compareTo(b.expiresAt));
        return active;
      });
    });
  }
}
