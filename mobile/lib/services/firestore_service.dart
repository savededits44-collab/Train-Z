import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import '../core/constants/firestore_collections.dart';
import '../core/errors/app_exceptions.dart';
import '../core/utils/firestore_id_generator.dart';
import '../core/utils/stream_helpers.dart';
import '../shared/models/booking_model.dart';
import '../shared/models/city_model.dart';
import '../shared/models/client_profile_model.dart';
import '../shared/models/notification_model.dart';
import '../shared/models/payment_model.dart';
import '../shared/models/platform_settings_model.dart';
import '../shared/models/review_model.dart';
import '../shared/models/trainer_availability_model.dart';
import '../shared/models/trainer_profile_model.dart';
import '../shared/models/training_plan_model.dart';
import '../shared/models/user_model.dart';
import 'booking_service.dart';
import 'location_service.dart';
import 'review_service.dart';
import 'trainer_availability_service.dart';

/// Core Firestore data access service for TRAIN Z shared features.
class FirestoreService {
  static final FirestoreService _instance = FirestoreService._internal();
  factory FirestoreService() => _instance;
  FirestoreService._internal();

  FirebaseFirestore? _firestoreInstance;
  bool get _isFirebaseActive {
    try {
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  FirebaseFirestore get _firestore {
    try {
      _firestoreInstance ??= FirebaseFirestore.instance;
      return _firestoreInstance!;
    } catch (_) {
      return FirebaseFirestore.instance;
    }
  }

  String? get _currentAuthUid {
    try {
      if (Firebase.apps.isEmpty) return null;
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Training Plans & Packages
  // ───────────────────────────────────────────────────────────────────────────

  /// Streams active platform training packages (used by Standard Trainers and platform default)
  Stream<List<TrainingPlanModel>> streamTrainingPlans() {
    return streamPlatformTrainingPlans();
  }

  /// Streams the 6 predefined TRAIN Z platform packages.
  /// Falls back to [TrainingPlanModel.platformPackages] if the collection has not yet been seeded.
  Stream<List<TrainingPlanModel>> streamPlatformTrainingPlans() {
    if (!_isFirebaseActive) {
      return replayValueStream(TrainingPlanModel.platformPackages);
    }
    try {
      final query = _firestore
          .collection(FirestoreCollections.trainingPlans)
          .where('isActive', isEqualTo: true)
          .where('isApproved', isEqualTo: true)
          .where('isDeleted', isEqualTo: false);
      return createReplayBroadcastStream(() {
        return query.snapshots().map((snap) {
          final plans = snap.docs
              .map((d) => TrainingPlanModel.fromDocument(d))
              .where((p) => p.isPlatformPackage)
              .toList();
          if (plans.isEmpty) {
            return TrainingPlanModel.platformPackages;
          }
          plans.sort((a, b) => a.price.compareTo(b.price));
          return plans;
        }).handleError((_) => TrainingPlanModel.platformPackages);
      });
    } catch (_) {
      return replayValueStream(TrainingPlanModel.platformPackages);
    }
  }

  /// Streams custom training plans created by an Advanced Trainer.
  /// Enforces that only plans approved (isApproved: true) and published (isActive: true)
  /// by TRAIN Z Admin are returned.
  Stream<List<TrainingPlanModel>> streamAdvancedTrainerPlans(String trainerUid) {
    if (!_isFirebaseActive || trainerUid.trim().isEmpty) {
      return replayValueStream(<TrainingPlanModel>[]);
    }
    try {
      final query = _firestore
          .collection(FirestoreCollections.trainingPlans)
          .where('trainerId', isEqualTo: trainerUid)
          .where('isApproved', isEqualTo: true)
          .where('isActive', isEqualTo: true)
          .where('isDeleted', isEqualTo: false);
      return createReplayBroadcastStream(() {
        return query.snapshots().map((snap) {
          final plans = snap.docs.map((d) => TrainingPlanModel.fromDocument(d)).toList();
          plans.sort((a, b) => a.price.compareTo(b.price));
          return plans;
        }).handleError((_) => <TrainingPlanModel>[]);
      });
    } catch (e) {
      return replayValueStream(<TrainingPlanModel>[]);
    }
  }

  /// Category-aware package streaming for a selected trainer:
  /// - Standard Trainer: returns the 6 predefined TRAIN Z platform packages.
  /// - Advanced Trainer: returns only custom plans approved & published for this trainer.
  /// - Professional Trainer: returns empty (Coming Soon).
  Stream<List<TrainingPlanModel>> streamPackagesForTrainer(TrainerDisplayModel? trainer) {
    if (trainer == null) {
      return streamPlatformTrainingPlans();
    }
    switch (trainer.category) {
      case TrainerCategory.trainer:
        return streamPlatformTrainingPlans();
      case TrainerCategory.advancedTrainer:
        return streamAdvancedTrainerPlans(trainer.uid);
      case TrainerCategory.professionalTrainer:
        return replayValueStream(<TrainingPlanModel>[]);
    }
  }

  /// Get single training plan by id
  Future<TrainingPlanModel?> getTrainingPlan(String planId) async {
    if (planId.trim().isEmpty) return null;
    try {
      final doc = await _firestore.collection(FirestoreCollections.trainingPlans).doc(planId).get();
      if (!doc.exists) {
        // Fallback to platform packages list if not in Firestore
        for (final p in TrainingPlanModel.platformPackages) {
          if (p.id == planId) return p;
        }
        return null;
      }
      return TrainingPlanModel.fromDocument(doc);
    } catch (_) {
      for (final p in TrainingPlanModel.platformPackages) {
        if (p.id == planId) return p;
      }
      return null;
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Cities
  // ───────────────────────────────────────────────────────────────────────────

  /// Streams active launch cities
  Stream<List<CityModel>> streamLaunchCities() {
    if (!_isFirebaseActive) return replayValueStream(const <CityModel>[]);
    final query = _firestore
        .collection(FirestoreCollections.cities)
        .where('isActive', isEqualTo: true);
    return createReplayBroadcastStream(() {
      return query
          .snapshots()
          .map((snap) => snap.docs.map((d) => CityModel.fromDocument(d)).toList());
    });
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Trainers (Filtered by Approval & Gender Matching)
  // ───────────────────────────────────────────────────────────────────────────

  /// Streams approved & active trainers matching a client's gender
  /// Requirement 5 & 6:
  /// - Male clients can only see & book Male trainers
  /// - Female clients can only see & book Female trainers
  /// - Only APPROVED and active trainers appear
  Stream<List<TrainerProfileModel>> streamApprovedTrainers({
    required Gender clientGender,
    String? cityId,
  }) {
    if (!_isFirebaseActive) return replayValueStream(const <TrainerProfileModel>[]);
    Query query = _firestore
        .collection(FirestoreCollections.trainerProfiles)
        .where('verificationStatus', isEqualTo: 'APPROVED')
        .where('isActive', isEqualTo: true);

    if (cityId != null && cityId.isNotEmpty) {
      query = query.where('cityId', isEqualTo: cityId);
    }

    return createReplayBroadcastStream(() {
      return query.snapshots().asyncMap((snap) async {
        final List<TrainerProfileModel> list = [];
        for (final doc in snap.docs) {
          final trainer = TrainerProfileModel.fromDocument(doc);
          if (trainer.uid.trim().isEmpty) continue;
          // Verify gender match from users collection (fallback to trainer profile gender)
          Gender? trainerGender = trainer.gender;
          try {
            final userDoc = await _firestore.collection(FirestoreCollections.users).doc(trainer.uid).get();
            if (userDoc.exists) {
              final user = UserModel.fromDocument(userDoc);
              trainerGender = user.gender ?? trainerGender;
            }
          } catch (_) {
            // Keep trainer.gender fallback if user doc read is blocked
          }
          if (trainer.acceptsClientGender(
            clientGender,
            fallbackTrainerGender: trainerGender,
          )) {
            list.add(trainer);
          }
        }
        return list;
      });
    });
  }

  /// Streams approved trainers with full display details for Client Home and Discovery
  /// Enforces:
  /// - Only APPROVED and active trainers
  /// - Strict 1-on-1 gender matching (Male -> Male, Female -> Female)
  /// - Real-time slot availability from Firebase trainer_availability
  /// - Optional launch city filter
  /// - Pagination / limit support
  /// Self-updating & self-arranging stream of verified trainers.
  /// Re-emits and re-sorts automatically whenever either `trainer_profiles` or
  /// `trainer_availability` changes in Firestore.
  Stream<List<TrainerDisplayModel>> streamApprovedTrainersDisplay({
    required Gender clientGender,
    String? cityId,
    int limit = 25,
  }) {
    if (!_isFirebaseActive) return replayValueStream(<TrainerDisplayModel>[]);
    final profileQuery = _firestore
        .collection(FirestoreCollections.trainerProfiles)
        .where('verificationStatus', isEqualTo: 'APPROVED')
        .where('isActive', isEqualTo: true)
        .limit(limit);
    final availQuery = _firestore.collection(FirestoreCollections.trainerAvailability);

    final listeners = <MultiStreamController<List<TrainerDisplayModel>>>{};
    bool hasLatest = false;
    List<TrainerDisplayModel>? latestSorted;
    QuerySnapshot? latestProfileSnap;
    StreamSubscription<QuerySnapshot>? profileSub;
    StreamSubscription<QuerySnapshot>? availSub;
    int emitGeneration = 0;

    void emitData(List<TrainerDisplayModel> sorted) {
      latestSorted = sorted;
      hasLatest = true;
      for (final c in listeners.toList()) {
        if (!c.isClosed) {
          c.add(sorted);
        }
      }
    }

    void emitError(Object err, StackTrace st) {
      for (final c in listeners.toList()) {
        if (!c.isClosed) {
          c.addError(err, st);
        }
      }
    }

    Future<void> rebuildAndEmit() async {
      final snap = latestProfileSnap;
      if (snap == null || listeners.isEmpty) return;
      final gen = ++emitGeneration;
      try {
        final results = await Future.wait(snap.docs.map((doc) async {
          final profile = TrainerProfileModel.fromDocument(doc);
          if (!profile.isActive) return null;

          // Inactive city guard: Never return trainers for inactive cities (Requirement 6)
          if (cityId != null && !LocationService.instance.isCityActive(cityId)) {
            return null;
          }

          // Service city filtering: match cityId if specified
          if (cityId != null &&
              cityId.isNotEmpty &&
              profile.cityId != null &&
              profile.cityId!.isNotEmpty &&
              profile.cityId != cityId) {
            return null;
          }

          if (profile.uid.trim().isEmpty) return null;

          // Fetch user record and availability in parallel
          final userFuture = _firestore
              .collection(FirestoreCollections.users)
              .doc(profile.uid)
              .get()
              .then<DocumentSnapshot?>((doc) => doc)
              .catchError((_) => null);
          final availFuture = _firestore
              .collection(FirestoreCollections.trainerAvailability)
              .where('trainerId', isEqualTo: profile.uid)
              .limit(1)
              .get()
              .catchError((_) => throw Exception('avail_skip'));
          final weeklyFuture = _firestore
              .collection(FirestoreCollections.trainerAvailability)
              .doc('${profile.uid}_weekly')
              .get()
              .then<DocumentSnapshot?>((doc) => doc)
              .catchError((_) => null);

          final userDoc = await userFuture;
          final user = (userDoc != null && userDoc.exists) ? UserModel.fromDocument(userDoc) : null;
          final trainerGender = user?.gender ?? profile.gender;
          // Step 2 Gender Rule: trainer chooses MEN, WOMEN, or ANYONE; legacy trainers stay same-gender only.
          if (!profile.acceptsClientGender(
            clientGender,
            fallbackTrainerGender: trainerGender,
          )) {
            return null;
          }

          final rawData = doc.data() as Map<String, dynamic>? ?? {};
          final gymName = rawData['gymName'] as String?;
          final serviceArea = rawData['serviceArea'] as String? ?? gymName;

          bool hasSlots = true;
          try {
            final availSnap = await availFuture;
            if (availSnap.docs.isNotEmpty) {
              final availModel = TrainerAvailabilityModel.fromDocument(availSnap.docs.first);
              hasSlots = availModel.timeSlots.isEmpty || availModel.timeSlots.any((s) => !s.isBooked);
            }
          } catch (_) {
            hasSlots = true;
          }

          Map<int, List<({int startMin, int endMin})>>? weeklySchedule;
          try {
            final weeklyDoc = await weeklyFuture;
            final weeklyData = weeklyDoc?.data() as Map<String, dynamic>?;
            final rawDays = weeklyData?['days'];
            if (rawDays is List && rawDays.isNotEmpty) {
              final parsed = <int, List<({int startMin, int endMin})>>{};
              for (final item in rawDays) {
                if (item is! Map) continue;
                final dow = (item['dayOfWeek'] as num?)?.toInt();
                final enabled = item['isEnabled'] == true;
                if (dow == null || !enabled) continue;
                final rawWindows = item['windows'];
                final windows = <({int startMin, int endMin})>[];
                if (rawWindows is List) {
                  for (final w in rawWindows) {
                    if (w is! Map) continue;
                    final s = _parseHHmmToMinutes(w['start']?.toString());
                    final e = _parseHHmmToMinutes(w['end']?.toString());
                    if (s >= 0 && e > s) {
                      windows.add((startMin: s, endMin: e));
                    }
                  }
                }
                if (windows.isNotEmpty) {
                  parsed[dow] = windows;
                }
              }
              weeklySchedule = parsed;
            }
          } catch (_) {
            weeklySchedule = null;
          }

          final hasDays = profile.workingDays.isNotEmpty || (weeklySchedule != null && weeklySchedule.isNotEmpty);
          final hasHours = (profile.workingHours ?? '').trim().isNotEmpty || (weeklySchedule != null && weeklySchedule.isNotEmpty);
          if (!hasDays || !hasHours) {
            return null;
          }

          final trainingGoals = (rawData['trainingGoals'] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
              profile.specialties;
          final certs = (rawData['verifiedCertifications'] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
              (rawData['certifications'] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
              <String>[];

          return TrainerDisplayModel(
            profile: profile,
            uid: profile.uid,
            displayName: (user?.displayName?.trim().isNotEmpty == true
                    ? user!.displayName!.trim()
                    : null) ??
                profile.fullName ??
                (rawData['fullName'] as String?) ??
                (rawData['displayName'] as String?) ??
                'Personal Trainer',
            photoUrl: (profile.photoUrl?.trim().isNotEmpty == true
                    ? profile.photoUrl!.trim()
                    : null) ??
                user?.photoUrl,
            gender: trainerGender ?? clientGender,
            email: user?.email,
            phoneNumber: user?.phoneNumber ?? profile.phoneNumber,
            gymName: gymName,
            serviceArea: serviceArea,
            specialties: profile.specialties,
            experienceYears: profile.experienceYears,
            cityId: profile.cityId,
            ratingAvg: profile.ratingAvg,
            totalReviews: profile.totalReviews,
            hourlyRate: profile.hourlyRate,
            hasAvailableSlots: hasSlots,
            trainingGoals: trainingGoals,
            certifications: certs,
            weeklySchedule: weeklySchedule,
          );
        }));

        if (gen != emitGeneration || listeners.isEmpty) return;
        final sorted = results.whereType<TrainerDisplayModel>().toList()
          ..sort((a, b) {
            if (a.hasAvailableSlots != b.hasAvailableSlots) {
              return a.hasAvailableSlots ? -1 : 1;
            }
            final ratingCmp = b.ratingAvg.compareTo(a.ratingAvg);
            if (ratingCmp != 0) return ratingCmp;
            final expCmp = b.experienceYears.compareTo(a.experienceYears);
            if (expCmp != 0) return expCmp;
            return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
          });
        emitData(sorted);
      } catch (err, st) {
        emitError(err, st);
      }
    }

    void ensureUpstream() {
      if (profileSub != null) return;
      profileSub = profileQuery.snapshots().listen(
        (snap) {
          latestProfileSnap = snap;
          rebuildAndEmit();
        },
        onError: emitError,
      );
      // Also react whenever trainer_availability changes so slots/hours auto-update
      availSub = availQuery.snapshots().listen(
        (_) {
          if (latestProfileSnap != null) rebuildAndEmit();
        },
        onError: (_) {},
      );
    }

    Future<void> stopUpstreamIfIdle() async {
      if (listeners.isNotEmpty) return;
      final pSub = profileSub;
      final aSub = availSub;
      profileSub = null;
      availSub = null;
      await pSub?.cancel();
      await aSub?.cancel();
    }

    return Stream<List<TrainerDisplayModel>>.multi((controller) {
      listeners.add(controller);
      if (hasLatest && latestSorted != null) {
        controller.add(latestSorted!);
      }
      ensureUpstream();

      controller.onCancel = () async {
        listeners.remove(controller);
        await stopUpstreamIfIdle();
      };
    });
  }

  /// Get trainer profile
  static int _parseHHmmToMinutes(String? raw) {
    if (raw == null) return -1;
    final parts = raw.trim().split(':');
    if (parts.length != 2) return -1;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return -1;
    return h * 60 + m;
  }

  Future<TrainerProfileModel?> getTrainerProfile(String trainerId) async {
    if (trainerId.trim().isEmpty) return null;
    final doc = await _firestore.collection(FirestoreCollections.trainerProfiles).doc(trainerId).get();
    if (!doc.exists) return null;
    return TrainerProfileModel.fromDocument(doc);
  }

  /// Get client profile (Restricted to authenticated owner or admin)
  Future<ClientProfileModel?> getClientProfile(
    String clientId, {
    GetOptions? options,
  }) async {
    if (clientId.trim().isEmpty) return null;
    final currentUid = _currentAuthUid;
    if (currentUid != null && currentUid.isNotEmpty && currentUid != clientId) {
      return null;
    }
    final doc = await _firestore
        .collection(FirestoreCollections.clientProfiles)
        .doc(clientId)
        .get(options);
    if (!doc.exists) return null;
    return ClientProfileModel.fromDocument(doc);
  }

  /// Stream client profile in real time (Restricted to authenticated owner or admin)
  Stream<ClientProfileModel?> streamClientProfile(String clientId) {
    if (!_isFirebaseActive || clientId.trim().isEmpty) {
      return replayValueStream(null);
    }
    final currentUid = _currentAuthUid;
    if (currentUid != null && currentUid.isNotEmpty && currentUid != clientId) {
      return replayValueStream(null);
    }
    final docRef = _firestore
        .collection(FirestoreCollections.clientProfiles)
        .doc(clientId);
    return createReplayBroadcastStream(() {
      return docRef.snapshots().map((snap) {
        if (!snap.exists || snap.data() == null) return null;
        return ClientProfileModel.fromDocument(snap);
      });
    });
  }

  /// Atomically saves common user info into `users/{uid}` and client-specific info into `client_profiles/{uid}`
  Future<void> saveFullClientProfile({
    required String uid,
    required String displayName,
    required String phoneNumber,
    String? photoUrl,
    Gender? gender,
    int? age,
    required ClientProfileModel profile,
  }) async {
    if (uid.trim().isEmpty) return;
    final batch = _firestore.batch();

    // 1. Update common user information in users collection
    final userRef = _firestore.collection(FirestoreCollections.users).doc(uid);
    final userUpdates = <String, dynamic>{
      'displayName': displayName.trim(),
      'phoneNumber': phoneNumber.trim(),
      if (gender != null) 'gender': gender.toFirestore(),
      'age': ?age,
      'onboarded': true,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (photoUrl != null && photoUrl.isNotEmpty) {
      userUpdates['photoUrl'] = photoUrl;
    }
    batch.update(userRef, userUpdates);

    // 2. Save client-specific information in client_profiles collection
    final profileRef = _firestore.collection(FirestoreCollections.clientProfiles).doc(uid);
    batch.set(profileRef, profile.toMap(), SetOptions(merge: true));

    await batch.commit();
    await _syncClientDetailsToPaidBookings(
      uid: uid,
      clientName: displayName.trim(),
      clientPhone: phoneNumber.trim(),
      clientPhotoUrl: photoUrl,
    );
  }

  /// Propagates updated client contact/identity details ONLY to already-paid
  /// (`CONFIRMED`) bookings so the assigned trainer sees live updates without
  /// ever leaking details onto unpaid bookings.
  Future<void> _syncClientDetailsToPaidBookings({
    required String uid,
    String? clientName,
    String? clientPhone,
    String? clientPhotoUrl,
  }) async {
    try {
      final snap = await _firestore
          .collection(FirestoreCollections.bookings)
          .where('clientId', isEqualTo: uid)
          .where('status', isEqualTo: 'CONFIRMED')
          .get();
      if (snap.docs.isEmpty) return;
      final batch = _firestore.batch();
      final payload = <String, dynamic>{
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (clientName != null && clientName.isNotEmpty) {
        payload['clientName'] = clientName;
      }
      if (clientPhone != null && clientPhone.isNotEmpty) {
        payload['clientPhone'] = clientPhone;
      }
      if (clientPhotoUrl != null && clientPhotoUrl.isNotEmpty) {
        payload['clientPhotoUrl'] = clientPhotoUrl;
      }
      for (final d in snap.docs) {
        batch.update(d.reference, payload);
      }
      await batch.commit();
    } catch (_) {
      // Best-effort live propagation
    }
  }

  /// Atomically persists the 6 required client onboarding details
  /// (name, age, gender, gym name, gym address, workout time) across `users` and `client_profiles`.
  Future<void> saveClientRequiredDetails({
    required String uid,
    required String fullName,
    required int age,
    required Gender gender,
    String? gymName,
    String? gymAddress,
    required String preferredWorkoutTime,
  }) async {
    if (uid.trim().isEmpty) return;
    final cleanName = fullName.trim();
    final cleanGymName = (gymName ?? '').trim();
    final cleanGymAddress = (gymAddress ?? '').trim();
    final cleanWorkoutTime = preferredWorkoutTime.trim();

    final batch = _firestore.batch();

    final userRef = _firestore.collection(FirestoreCollections.users).doc(uid);
    batch.set(
      userRef,
      {
        'uid': uid,
        'displayName': cleanName,
        'displayTitle': 'Athlete - $cleanName',
        'age': age,
        'gender': gender.toFirestore(),
        'onboarded': true,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    final profileRef = _firestore.collection(FirestoreCollections.clientProfiles).doc(uid);
    batch.set(
      profileRef,
      {
        'uid': uid,
        'displayTitle': 'Athlete - $cleanName',
        'age': age,
        if (cleanGymName.isNotEmpty) 'gymName': cleanGymName,
        if (cleanGymAddress.isNotEmpty) 'gymAddress': cleanGymAddress,
        'preferredWorkoutTime': cleanWorkoutTime,
        if (cleanGymName.isNotEmpty) 'privateAddress': cleanGymName,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    await batch.commit();
    await _syncClientDetailsToPaidBookings(
      uid: uid,
      clientName: cleanName,
    );
  }

  /// Persists preselected onboarding preferences (gender / preferred workout time)
  /// without overwriting existing profile fields when a Google client signs up.
  Future<void> saveClientPreselectedPreferences({
    required String uid,
    Gender? gender,
    String? preferredWorkoutTime,
  }) async {
    if (uid.trim().isEmpty) return;
    final cleanTime = (preferredWorkoutTime ?? '').trim();
    if (gender == null && cleanTime.isEmpty) return;

    final batch = _firestore.batch();
    if (gender != null) {
      batch.set(
        _firestore.collection(FirestoreCollections.users).doc(uid),
        {
          'uid': uid,
          'gender': gender.toFirestore(),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    }
    if (cleanTime.isNotEmpty) {
      batch.set(
        _firestore.collection(FirestoreCollections.clientProfiles).doc(uid),
        {
          'uid': uid,
          'preferredWorkoutTime': cleanTime,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    }
    await batch.commit();
  }

  /// Fetches the client profile and checks whether all 6 required fields
  /// (name, age, gender, gym name, gym address, workout time) are saved.
  Future<bool> hasRequiredClientDetails(UserModel user) async {
    final profile = await getClientProfile(user.uid);
    return ClientProfileModel.hasRequiredDetails(user: user, profile: profile);
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Favorite Trainers
  // ───────────────────────────────────────────────────────────────────────────

  /// Toggles whether a trainer is in client's favorites in Firestore.
  /// Returns `true` if trainer is now favorited, `false` if removed.
  Future<bool> toggleFavoriteTrainer({
    required String clientId,
    required String trainerId,
  }) async {
    if (clientId.isEmpty || trainerId.isEmpty) return false;

    final docRef = _firestore.collection(FirestoreCollections.clientProfiles).doc(clientId);
    final docSnap = await docRef.get();

    List<String> favorites = [];
    if (docSnap.exists) {
      final data = docSnap.data() ?? {};
      favorites = (data['favoriteTrainerIds'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [];
    }

    final isFav = favorites.contains(trainerId);
    if (isFav) {
      favorites.remove(trainerId);
      await docRef.set({
        'favoriteTrainerIds': FieldValue.arrayRemove([trainerId]),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return false;
    } else {
      favorites.add(trainerId);
      await docRef.set({
        'favoriteTrainerIds': FieldValue.arrayUnion([trainerId]),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return true;
    }
  }

  /// Streams whether a trainer is favorited by the client.
  Stream<bool> streamIsTrainerFavorite({
    required String clientId,
    required String trainerId,
  }) {
    if (!_isFirebaseActive || clientId.isEmpty || trainerId.isEmpty) {
      return replayValueStream(false);
    }

    final docRef = _firestore
        .collection(FirestoreCollections.clientProfiles)
        .doc(clientId);
    return createReplayBroadcastStream(() {
      return docRef.snapshots().map((snap) {
        if (!snap.exists) return false;
        final data = snap.data() ?? {};
        final favorites = (data['favoriteTrainerIds'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [];
        return favorites.contains(trainerId);
      });
    });
  }

  /// Streams the list of all favorite trainer IDs for a client.
  Stream<List<String>> streamFavoriteTrainerIds(String clientId) {
    if (!_isFirebaseActive || clientId.isEmpty) {
      return replayValueStream(const []);
    }

    final docRef = _firestore
        .collection(FirestoreCollections.clientProfiles)
        .doc(clientId);
    return createReplayBroadcastStream(() {
      return docRef.snapshots().map((snap) {
        if (!snap.exists) return const <String>[];
        final data = snap.data() ?? {};
        return (data['favoriteTrainerIds'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? const <String>[];
      });
    });
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Bookings (With Gender Matching Validation)
  // ───────────────────────────────────────────────────────────────────────────

  /// Validates gender matching before creating booking record
  Future<void> validateGenderMatch({
    required String clientId,
    required String trainerId,
  }) async {
    final clientUserDoc = await _firestore.collection(FirestoreCollections.users).doc(clientId).get();
    final trainerUserDoc = await _firestore.collection(FirestoreCollections.users).doc(trainerId).get();

    if (!clientUserDoc.exists || !trainerUserDoc.exists) {
      throw const AuthException('User record not found for booking validation.');
    }

    final clientGender = Gender.fromFirestore(clientUserDoc.data()?['gender']);
    final trainerProfileDoc = await _firestore
        .collection(FirestoreCollections.trainerProfiles)
        .doc(trainerId)
        .get();
    final trainerProfile = trainerProfileDoc.exists
        ? TrainerProfileModel.fromDocument(trainerProfileDoc)
        : null;
    final trainerGender = Gender.fromFirestore(
      trainerUserDoc.data()?['gender'] ?? trainerProfile?.gender?.toFirestore(),
    );

    if (clientGender == null) {
      throw const GenderMismatchException(
        'Please complete your gender in your profile before booking.',
      );
    }

    final accepts = trainerProfile != null
        ? trainerProfile.acceptsClientGender(
            clientGender,
            fallbackTrainerGender: trainerGender,
          )
        : (trainerGender != null && clientGender == trainerGender);

    if (!accepts) {
      throw const GenderMismatchException(
        'This trainer does not currently accept bookings for your selected gender.',
      );
    }
  }

  static List<BookingModel> _mergeBookingLists(
    List<BookingModel> remote,
    List<BookingModel> local,
  ) {
    final byId = <String, BookingModel>{};
    for (final b in remote) {
      byId[b.id] = b;
    }
    for (final l in local) {
      if (byId.containsKey(l.id)) continue;
      final supersededTemp = l.id.startsWith('book_') &&
          remote.any((r) =>
              r.clientId == l.clientId &&
              r.trainerId == l.trainerId &&
              r.sessionDate.year == l.sessionDate.year &&
              r.sessionDate.month == l.sessionDate.month &&
              r.sessionDate.day == l.sessionDate.day &&
              r.startTime.trim().toUpperCase() == l.startTime.trim().toUpperCase());
      if (!supersededTemp) {
        byId[l.id] = l;
      }
    }
    final merged = byId.values.toList()
      ..sort((a, b) {
        final dateCmp = b.sessionDate.compareTo(a.sessionDate);
        if (dateCmp != 0) return dateCmp;
        final aCreated = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bCreated = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bCreated.compareTo(aCreated);
      });
    return merged;
  }

  /// Streams bookings for a client (Strictly restricted to authenticated client owner).
  /// Merges remote Firestore bookings with active in-session / locally persisted bookings
  /// and uses a single-field query sorted in memory so missing composite indexes never block it.
  Stream<List<BookingModel>> streamClientBookings(String clientId) {
    if (clientId.trim().isEmpty) {
      return replayValueStream(<BookingModel>[]);
    }
    final currentUid = _currentAuthUid;
    if (_isFirebaseActive &&
        currentUid != null &&
        currentUid.isNotEmpty &&
        currentUid != clientId) {
      return replayValueStream(<BookingModel>[]);
    }

    BookingService.instance.ensureLocalBookingsLoaded(clientId);

    final listeners = <MultiStreamController<List<BookingModel>>>{};
    List<BookingModel> latestRemote = const <BookingModel>[];
    List<BookingModel> latestBroadcasts = const <BookingModel>[];
    List<BookingModel> latestDirect = const <BookingModel>[];
    bool hasRemote = !_isFirebaseActive;
    StreamSubscription<QuerySnapshot>? remoteSub;
    StreamSubscription<QuerySnapshot>? broadcastSub;
    StreamSubscription<QuerySnapshot>? directSub;
    StreamSubscription<List<BookingModel>>? localSub;

    List<BookingModel> currentMerged() => _mergeBookingLists(
          [...latestDirect, ...latestBroadcasts, ...latestRemote],
          BookingService.instance.bookingsForClient(clientId),
        );

    void emitMerged() {
      final merged = currentMerged();
      if (!hasRemote && merged.isEmpty) return;
      for (final c in listeners.toList()) {
        if (!c.isClosed) c.add(merged);
      }
    }

    void ensureUpstream() {
      localSub ??= BookingService.instance.stream.listen((_) => emitMerged());
      if (_isFirebaseActive && remoteSub == null) {
        final query = _firestore
            .collection(FirestoreCollections.bookings)
            .where('clientId', isEqualTo: clientId);
        remoteSub = query.snapshots().listen(
          (snap) {
            latestRemote = snap.docs.map((d) => BookingModel.fromDocument(d)).toList();
            hasRemote = true;
            emitMerged();
          },
          onError: (_) {
            hasRemote = true;
            emitMerged();
          },
        );
      }
      if (_isFirebaseActive && broadcastSub == null) {
        final bQuery = _firestore
            .collection(FirestoreCollections.fixedBroadcasts)
            .where('clientId', isEqualTo: clientId);
        broadcastSub = bQuery.snapshots().listen(
          (snap) {
            latestBroadcasts =
                snap.docs.map((d) => BookingModel.fromDocument(d)).toList();
            hasRemote = true;
            emitMerged();
          },
          onError: (_) {
            hasRemote = true;
            emitMerged();
          },
        );
      }
      if (_isFirebaseActive && directSub == null) {
        final dQuery = _firestore
            .collection(FirestoreCollections.directRequests)
            .where('clientId', isEqualTo: clientId);
        directSub = dQuery.snapshots().listen(
          (snap) {
            latestDirect =
                snap.docs.map((d) => BookingModel.fromDocument(d)).toList();
            hasRemote = true;
            emitMerged();
          },
          onError: (_) {
            hasRemote = true;
            emitMerged();
          },
        );
      }
    }

    Future<void> stopUpstreamIfIdle() async {
      if (listeners.isNotEmpty) return;
      final rSub = remoteSub;
      final bSub = broadcastSub;
      final dSub = directSub;
      final lSub = localSub;
      remoteSub = null;
      broadcastSub = null;
      directSub = null;
      localSub = null;
      await rSub?.cancel();
      await bSub?.cancel();
      await dSub?.cancel();
      await lSub?.cancel();
    }

    return Stream<List<BookingModel>>.multi((controller) {
      listeners.add(controller);
      final initial = currentMerged();
      if (hasRemote || initial.isNotEmpty) {
        controller.add(initial);
      }
      ensureUpstream();

      controller.onCancel = () async {
        listeners.remove(controller);
        await stopUpstreamIfIdle();
      };
    });
  }

  /// Streams a single booking document by ID in real time (Restricted to booking participants)
  Stream<BookingModel?> streamBooking(String bookingId) {
    if (bookingId.trim().isEmpty) return replayValueStream(null);
    final currentUid = _currentAuthUid;

    BookingModel? findLocal() {
      for (final b in BookingService.instance.allBookings) {
        if (b.id == bookingId) {
          if (_isFirebaseActive &&
              currentUid != null &&
              currentUid.isNotEmpty &&
              b.clientId != currentUid &&
              b.trainerId != currentUid) {
            return null;
          }
          return b;
        }
      }
      return null;
    }

    final listeners = <MultiStreamController<BookingModel?>>{};
    BookingModel? latestRemote;
    BookingModel? latestBroadcast;
    BookingModel? latestDirect;
    bool hasRemote = !_isFirebaseActive;
    StreamSubscription<DocumentSnapshot>? remoteSub;
    StreamSubscription<DocumentSnapshot>? broadcastSub;
    StreamSubscription<DocumentSnapshot>? directSub;
    StreamSubscription<List<BookingModel>>? localSub;

    BookingModel? currentValue() =>
        latestRemote ?? latestBroadcast ?? latestDirect ?? findLocal();

    void emit() {
      final val = currentValue();
      if (!hasRemote && val == null) return;
      for (final c in listeners.toList()) {
        if (!c.isClosed) c.add(val);
      }
    }

    void ensureUpstream() {
      localSub ??= BookingService.instance.stream.listen((_) => emit());
      if (_isFirebaseActive && remoteSub == null) {
        final docRef = _firestore
            .collection(FirestoreCollections.bookings)
            .doc(bookingId);
        remoteSub = docRef.snapshots().listen(
          (snap) {
            hasRemote = true;
            if (!snap.exists) {
              latestRemote = null;
            } else {
              final booking = BookingModel.fromDocument(snap);
              if (currentUid != null &&
                  currentUid.isNotEmpty &&
                  booking.clientId != currentUid &&
                  booking.trainerId != currentUid) {
                latestRemote = null;
              } else {
                latestRemote = booking;
              }
            }
            emit();
          },
          onError: (_) {
            hasRemote = true;
            emit();
          },
        );
      }
      if (_isFirebaseActive && broadcastSub == null) {
        final bDocRef = _firestore
            .collection(FirestoreCollections.fixedBroadcasts)
            .doc(bookingId);
        broadcastSub = bDocRef.snapshots().listen(
          (snap) {
            hasRemote = true;
            if (!snap.exists) {
              latestBroadcast = null;
            } else {
              final booking = BookingModel.fromDocument(snap);
              if (currentUid != null &&
                  currentUid.isNotEmpty &&
                  booking.clientId != currentUid &&
                  booking.trainerId != currentUid) {
                latestBroadcast = null;
              } else {
                latestBroadcast = booking;
              }
            }
            emit();
          },
          onError: (_) {
            hasRemote = true;
            emit();
          },
        );
      }
      if (_isFirebaseActive && directSub == null) {
        final dDocRef = _firestore
            .collection(FirestoreCollections.directRequests)
            .doc(bookingId);
        directSub = dDocRef.snapshots().listen(
          (snap) {
            hasRemote = true;
            if (!snap.exists) {
              latestDirect = null;
            } else {
              final booking = BookingModel.fromDocument(snap);
              if (currentUid != null &&
                  currentUid.isNotEmpty &&
                  booking.clientId != currentUid &&
                  booking.trainerId != currentUid) {
                latestDirect = null;
              } else {
                latestDirect = booking;
              }
            }
            emit();
          },
          onError: (_) {
            hasRemote = true;
            emit();
          },
        );
      }
    }

    Future<void> stopUpstreamIfIdle() async {
      if (listeners.isNotEmpty) return;
      final rSub = remoteSub;
      final bSub = broadcastSub;
      final dSub = directSub;
      final lSub = localSub;
      remoteSub = null;
      broadcastSub = null;
      directSub = null;
      localSub = null;
      await rSub?.cancel();
      await bSub?.cancel();
      await dSub?.cancel();
      await lSub?.cancel();
    }

    return Stream<BookingModel?>.multi((controller) {
      listeners.add(controller);
      final initial = currentValue();
      if (hasRemote || initial != null) {
        controller.add(initial);
      }
      ensureUpstream();

      controller.onCancel = () async {
        listeners.remove(controller);
        await stopUpstreamIfIdle();
      };
    });
  }

  /// Gets a single booking document by ID (Restricted to booking participants)
  Future<BookingModel?> getBooking(String bookingId) async {
    if (bookingId.trim().isEmpty) return null;
    final currentUid = _currentAuthUid;
    try {
      var doc = await _firestore.collection(FirestoreCollections.bookings).doc(bookingId).get();
      if (!doc.exists) {
        doc = await _firestore
            .collection(FirestoreCollections.fixedBroadcasts)
            .doc(bookingId)
            .get();
      }
      if (!doc.exists) {
        doc = await _firestore
            .collection(FirestoreCollections.directRequests)
            .doc(bookingId)
            .get();
      }
      if (!doc.exists) {
        try {
          final b = BookingService.instance.allBookings.firstWhere((b) => b.id == bookingId);
          if (currentUid != null && currentUid.isNotEmpty) {
            if (b.clientId != currentUid && b.trainerId != currentUid) return null;
          }
          return b;
        } catch (_) {
          return null;
        }
      }
      final booking = BookingModel.fromDocument(doc);
      if (currentUid != null && currentUid.isNotEmpty) {
        if (booking.clientId != currentUid && booking.trainerId != currentUid) return null;
      }
      return booking;
    } catch (_) {
      try {
        final b = BookingService.instance.allBookings.firstWhere((b) => b.id == bookingId);
        if (currentUid != null && currentUid.isNotEmpty) {
          if (b.clientId != currentUid && b.trainerId != currentUid) return null;
        }
        return b;
      } catch (_) {
        return null;
      }
    }
  }

  /// Updates client's selected city and training venue preference in real time
  Future<void> updateClientLocation({
    required String clientId,
    required String cityId,
    String? preferredLocation,
  }) async {
    if (clientId.trim().isEmpty) return;
    final docRef = _firestore.collection(FirestoreCollections.clientProfiles).doc(clientId);
    final updates = <String, dynamic>{
      'preferredCityId': cityId,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (preferredLocation != null && preferredLocation.isNotEmpty) {
      updates['preferredTrainingLocation'] = preferredLocation;
    }
    await docRef.set(updates, SetOptions(merge: true));
  }

  /// Step 1.2: Cancels a booking strictly via `cancelBookingWithCredit` Cloud Function.
  Future<bool> cancelBookingAsClient({
    required String bookingId,
    required String clientId,
  }) async {
    final bookingDoc =
        await _firestore.collection(FirestoreCollections.bookings).doc(bookingId).get();
    if (!bookingDoc.exists) {
      final broadcastRef =
          _firestore.collection(FirestoreCollections.fixedBroadcasts).doc(bookingId);
      final broadcastDoc = await broadcastRef.get();
      if (!broadcastDoc.exists) return false;
      final broadcast = BookingModel.fromDocument(broadcastDoc);
      if (broadcast.isCancelled) return false;
      await broadcastRef.update({
        'status': 'CANCELLED',
        'cancellationReason': 'USER_CANCELLED',
        'cancelledAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      BookingService.instance.addOrUpdateBooking(
        broadcast.copyWith(
          status: BookingStatus.cancelledClientEarly,
          updatedAt: DateTime.now(),
        ),
      );
      return false;
    }

    final booking = BookingModel.fromDocument(bookingDoc);
    if (booking.isCancelled) return false;

    final resp = await FirebaseFunctions.instance
        .httpsCallable('cancelBookingWithCredit')
        .call<Map<String, dynamic>>({'bookingId': bookingId});
    final data = Map<String, dynamic>.from(resp.data);
    final creditReturned = data['creditReturned'] == true ||
        data['returnedCredit'] == true;
    final newStatus = creditReturned
        ? BookingStatus.cancelledClientEarly
        : BookingStatus.cancelledClientLate;

    BookingService.instance.addOrUpdateBooking(
      booking.copyWith(status: newStatus, updatedAt: DateTime.now()),
    );
    return creditReturned;
  }

  /// Step 1.2: Reschedules strictly via `rescheduleBooking` Cloud Function.
  Future<bool> rescheduleBooking({
    required String bookingId,
    required DateTime newSessionDate,
    required String newStartTime,
    required String newEndTime,
    String? newTimeSlotId,
  }) async {
    final bookingRef =
        _firestore.collection(FirestoreCollections.bookings).doc(bookingId);
    final bookingDoc = await bookingRef.get();
    if (!bookingDoc.exists) {
      throw const AuthException('Booking record not found.');
    }

    final booking = BookingModel.fromDocument(bookingDoc);
    if (booking.status != BookingStatus.confirmed &&
        booking.status != BookingStatus.pending) {
      throw Exception('Only confirmed or pending bookings can be rescheduled.');
    }

    await FirebaseFunctions.instance.httpsCallable('rescheduleBooking').call({
      'bookingId': bookingId,
      'newSessionDate': newSessionDate.toIso8601String(),
      'newStartTime': newStartTime,
      'newEndTime': newEndTime,
      'newTimeSlotId': ?newTimeSlotId,
    });

    final updated = booking.copyWith(
      sessionDate: newSessionDate,
      startTime: newStartTime,
      endTime: newEndTime,
      isRescheduled: true,
      rescheduledAt: DateTime.now(),
      previousSessionDate: booking.sessionDate,
      previousStartTime: booking.startTime,
      previousEndTime: booking.endTime,
      status: BookingStatus.confirmed,
      updatedAt: DateTime.now(),
    );
    BookingService.instance.addOrUpdateBooking(updated);
    return true;
  }

  /// Streams bookings for a trainer using a single-field query sorted in memory,
  /// merged with live local bookings so updates always appear immediately.
  Stream<List<BookingModel>> streamTrainerBookings(String trainerId) {
    if (trainerId.trim().isEmpty) {
      return replayValueStream(const <BookingModel>[]);
    }

    final listeners = <MultiStreamController<List<BookingModel>>>{};
    List<BookingModel> latestRemote = const <BookingModel>[];
    List<BookingModel> latestBroadcasts = const <BookingModel>[];
    bool hasRemote = !_isFirebaseActive;
    StreamSubscription<QuerySnapshot>? remoteSub;
    StreamSubscription<QuerySnapshot>? broadcastSub;
    StreamSubscription<List<BookingModel>>? localSub;

    List<BookingModel> currentMerged() => _mergeBookingLists(
          [...latestBroadcasts, ...latestRemote],
          BookingService.instance.bookingsForTrainer(trainerId),
        );

    void emitMerged() {
      final merged = currentMerged();
      if (!hasRemote && merged.isEmpty) return;
      for (final c in listeners.toList()) {
        if (!c.isClosed) c.add(merged);
      }
    }

    void ensureUpstream() {
      localSub ??= BookingService.instance.stream.listen((_) => emitMerged());
      if (_isFirebaseActive && remoteSub == null) {
        final query = _firestore
            .collection(FirestoreCollections.bookings)
            .where('trainerId', isEqualTo: trainerId);
        remoteSub = query.snapshots().listen(
          (snap) {
            latestRemote = snap.docs.map((d) => BookingModel.fromDocument(d)).toList();
            hasRemote = true;
            emitMerged();
          },
          onError: (_) {
            hasRemote = true;
            emitMerged();
          },
        );
      }
      if (_isFirebaseActive && broadcastSub == null) {
        final bQuery = _firestore
            .collection(FirestoreCollections.fixedBroadcasts)
            .where('trainerId', isEqualTo: trainerId);
        broadcastSub = bQuery.snapshots().listen(
          (snap) {
            latestBroadcasts =
                snap.docs.map((d) => BookingModel.fromDocument(d)).toList();
            hasRemote = true;
            emitMerged();
          },
          onError: (_) {
            hasRemote = true;
            emitMerged();
          },
        );
      }
    }

    Future<void> stopUpstreamIfIdle() async {
      if (listeners.isNotEmpty) return;
      final rSub = remoteSub;
      final bSub = broadcastSub;
      final lSub = localSub;
      remoteSub = null;
      broadcastSub = null;
      localSub = null;
      await rSub?.cancel();
      await bSub?.cancel();
      await lSub?.cancel();
    }

    return Stream<List<BookingModel>>.multi((controller) {
      listeners.add(controller);
      final initial = currentMerged();
      if (hasRemote || initial.isNotEmpty) {
        controller.add(initial);
      }
      ensureUpstream();

      controller.onCancel = () async {
        listeners.remove(controller);
        await stopUpstreamIfIdle();
      };
    });
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Booking Reservations & Double-Booking Protection
  // ───────────────────────────────────────────────────────────────────────────

  /// Step 1.2: Reserves a trainer time slot strictly via `reserveBookingSlot` Cloud Function.
  Future<BookingModel> reserveBookingSlot({
    required String clientId,
    required String trainerId,
    required String packageId,
    required DateTime sessionDate,
    required String startTime,
    required String endTime,
    required String trainingLocation,
    String? notes,
    String? clientName,
    String? clientPhone,
    Gender clientGender = Gender.male,
    Gender trainerGender = Gender.male,
  }) async {
    if (isProhibitedTrainingLocation(trainingLocation)) {
      throw const LocationPolicyException(
        'All TRAIN Z personal training sessions take place exclusively at commercial gyms.',
      );
    }

    final resp = await FirebaseFunctions.instance
        .httpsCallable('reserveBookingSlot')
        .call<Map<String, dynamic>>({
      'trainerId': trainerId,
      'packageId': packageId,
      'sessionDate': sessionDate.toIso8601String(),
      'startTime': startTime,
      'endTime': endTime,
      'trainingLocation': trainingLocation,
      'notes': ?notes,
      'clientName': ?clientName,
      'clientPhone': ?clientPhone,
    });
    final data = Map<String, dynamic>.from(resp.data);
    final bookingId = (data['bookingId'] ?? '').toString();
    final created = bookingId.isNotEmpty ? await getBooking(bookingId) : null;
    if (created != null) {
      BookingService.instance.addOrUpdateBooking(created);
      return created;
    }

    final now = DateTime.now();
    final fallback = BookingModel(
      id: bookingId,
      clientId: clientId,
      trainerId: trainerId,
      clientGender: clientGender,
      trainerGender: trainerGender,
      packageId: packageId,
      planId: packageId,
      sessionDate: sessionDate,
      startTime: startTime,
      endTime: endTime,
      status: BookingStatus.reserved,
      paymentStatus: PaymentStatus.pending,
      clientName: clientName,
      clientPhone: clientPhone,
      meetingLocation: trainingLocation,
      locationReference: trainingLocation,
      notes: notes,
      reservedAt: now,
      expiresAt: now.add(const Duration(minutes: 15)),
      createdAt: now,
      updatedAt: now,
    );
    BookingService.instance.addOrUpdateBooking(fallback);
    return fallback;
  }

  /// Step 1.2: Server-verified payment confirmation strictly via `confirmBookingPayment` Cloud Function.
  Future<BookingModel> confirmBookingPayment({
    required String bookingId,
    String? paymentTransactionId,
  }) async {
    await FirebaseFunctions.instance
        .httpsCallable('confirmBookingPayment')
        .call<Map<String, dynamic>>({
      'bookingId': bookingId,
      'paymentTransactionId': ?paymentTransactionId,
    });
    final updated = await getBooking(bookingId);
    if (updated == null) {
      throw const AuthException('Booking record not found.');
    }
    BookingService.instance.addOrUpdateBooking(updated);
    return updated;
  }

  /// Step 1.2: Releases a temporary reservation strictly via `releaseBookingReservation` Cloud Function.
  Future<void> releaseBookingReservation({
    required String bookingId,
    String reason = 'USER_CANCELLED',
  }) async {
    try {
      await FirebaseFunctions.instance
          .httpsCallable('releaseBookingReservation')
          .call({
        'bookingId': bookingId,
        'reason': reason,
      });
    } catch (_) {
      for (final col in [
        FirestoreCollections.fixedBroadcasts,
        FirestoreCollections.directRequests,
      ]) {
        final ref = _firestore.collection(col).doc(bookingId);
        final snap = await ref.get();
        if (snap.exists) {
          await ref.update({
            'status': 'CANCELLED',
            'cancellationReason': reason,
            'cancelledAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
          final updated = BookingModel.fromDocument(await ref.get());
          BookingService.instance.addOrUpdateBooking(updated);
          return;
        }
      }
      rethrow;
    }
    final updated = await getBooking(bookingId);
    if (updated != null) {
      BookingService.instance.addOrUpdateBooking(updated);
    }
  }

  /// Streams available 60-minute time slots for a specific trainer and date,
  /// respecting the trainer's weekly availability, date overrides/blackouts,
  /// confirmed bookings, temporary reservations (slot locks) and past times.
  Stream<List<TimeSlot>> streamSlotsForTrainerDate({
    required String trainerId,
    required DateTime date,
    String? currentClientId,
  }) {
    return TrainerAvailabilityService.instance.streamSlotsForTrainerDate(
      trainerId: trainerId,
      date: date,
      currentClientId: currentClientId,
    );
  }

  /// Checks if a time slot has already elapsed today
  static bool isTimeInPast(String timeStr, DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final targetDate = DateTime(date.year, date.month, date.day);
    if (targetDate.isBefore(today)) return true;
    if (targetDate.isAfter(today)) return false;

    // It's today, check the hour/minute
    final parsed = parseTimeOfDay(timeStr);
    if (parsed == null) return false;
    final slotDateTime = DateTime(now.year, now.month, now.day, parsed.hour, parsed.minute);
    return now.isAfter(slotDateTime);
  }

  /// Parses 12-hour AM/PM string into 24-hour hour & minute
  static ({int hour, int minute})? parseTimeOfDay(String timeStr) {
    try {
      final clean = timeStr.trim().toUpperCase();
      final isPm = clean.contains('PM');
      final isAm = clean.contains('AM');
      final digits = clean.replaceAll(RegExp(r'[^0-9:]'), '');
      final parts = digits.split(':');
      if (parts.isEmpty) return null;
      int hour = int.parse(parts[0]);
      int minute = parts.length > 1 ? int.parse(parts[1]) : 0;
      if (isPm && hour < 12) hour += 12;
      if (isAm && hour == 12) hour = 0;
      return (hour: hour, minute: minute);
    } catch (_) {
      return null;
    }
  }

  /// Helper to compute end time for 60-minute slots
  static String computeSlotEndTime(String start) {
    if (start.contains('06:00 AM')) return '07:00 AM';
    if (start.contains('07:00 AM')) return '08:00 AM';
    if (start.contains('08:30 AM')) return '09:30 AM';
    if (start.contains('10:00 AM')) return '11:00 AM';
    if (start.contains('11:30 AM')) return '12:30 PM';
    if (start.contains('05:00 PM')) return '06:00 PM';
    if (start.contains('06:30 PM')) return '07:30 PM';
    if (start.contains('08:00 PM')) return '09:00 PM';
    return '';
  }

  /// Checks if client address is within trainer's service area or city
  static bool isAddressInTrainerServiceArea({
    required String clientAddress,
    required String trainerServiceArea,
    String? trainerCity,
  }) {
    if (clientAddress.trim().isEmpty) return false;
    if (trainerServiceArea.trim().isEmpty) return true;

    final lowerAddr = clientAddress.toLowerCase();
    final lowerArea = trainerServiceArea.toLowerCase();

    if (trainerCity != null && trainerCity.isNotEmpty) {
      if (lowerAddr.contains(trainerCity.toLowerCase())) return true;
      final cityName = LocationService.instance.getCityName(trainerCity).toLowerCase();
      if (cityName.isNotEmpty && lowerAddr.contains(cityName)) return true;
    }

    final areaKeywords = lowerArea
        .replaceAll(',', ' ')
        .replaceAll('&', ' ')
        .split(' ')
        .map((w) => w.trim())
        .where((w) => w.length > 2);

    for (final kw in areaKeywords) {
      if (lowerAddr.contains(kw)) return true;
    }

    return lowerArea.contains(lowerAddr) || lowerAddr.contains(lowerArea);
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Trainer Availability
  // ───────────────────────────────────────────────────────────────────────────

  /// Streams trainer availability
  Stream<List<TrainerAvailabilityModel>> streamTrainerAvailability(String trainerId) {
    if (!_isFirebaseActive || trainerId.trim().isEmpty) {
      return replayValueStream(const <TrainerAvailabilityModel>[]);
    }
    final query = _firestore
        .collection(FirestoreCollections.trainerAvailability)
        .where('trainerId', isEqualTo: trainerId);
    return createReplayBroadcastStream(() {
      return query
          .snapshots()
          .map((snap) => snap.docs.map((d) => TrainerAvailabilityModel.fromDocument(d)).toList());
    });
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Reviews
  // ───────────────────────────────────────────────────────────────────────────

  /// Streams public reviews for a trainer
  Stream<List<ReviewModel>> streamTrainerReviews(String trainerId) {
    return ReviewService.instance.streamTrainerReviews(trainerId);
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Platform Settings
  // ───────────────────────────────────────────────────────────────────────────

  /// Fetches platform settings
  Future<PlatformSettingsModel> getPlatformSettings() async {
    final doc = await _firestore.collection(FirestoreCollections.platformSettings).doc('general').get();
    if (!doc.exists) {
      return const PlatformSettingsModel();
    }
    return PlatformSettingsModel.fromDocument(doc);
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Notifications
  // ───────────────────────────────────────────────────────────────────────────

  static final Set<String> _locallyReadSparkNotifIds = {};
  static final StreamController<void> _sparkNotifReadSignal =
      StreamController<void>.broadcast();

  /// Streams unread notifications for a user (single-field query sorted in memory),
  /// merged with live Spark fixed-broadcast assignment alerts when Cloud Functions
  /// notifications are unavailable.
  Stream<List<NotificationModel>> streamUserNotifications(String userId) {
    if (!_isFirebaseActive || userId.trim().isEmpty) {
      return replayValueStream(<NotificationModel>[]);
    }

    final listeners = <MultiStreamController<List<NotificationModel>>>{};
    List<NotificationModel> remoteNotifs = const [];
    List<BookingModel> assignedBroadcasts = const [];
    StreamSubscription<QuerySnapshot>? notifSub;
    StreamSubscription<QuerySnapshot>? broadcastSub;
    StreamSubscription<void>? readSub;

    List<NotificationModel> combinedList() {
      final existingAssigned = remoteNotifs
          .where((n) => n.type.toUpperCase() == 'BOOKING_TRAINER_ASSIGNED')
          .map((n) => n.bookingId ?? '')
          .where((id) => id.isNotEmpty)
          .toSet();
      final combined = <NotificationModel>[
        ...remoteNotifs,
        for (final b in assignedBroadcasts)
          if (b.status == BookingStatus.reserved &&
              b.trainerId.trim().isNotEmpty &&
              !existingAssigned.contains(b.id))
            NotificationModel(
              id: 'spark_assigned_${b.id}',
              userId: userId,
              title: 'Coach Assigned! ⚡',
              body:
                  '${b.displayTrainerName} accepted your ${b.resolvedPackageName} booking. Tap to pay and confirm!',
              type: 'BOOKING_TRAINER_ASSIGNED',
              isRead: _locallyReadSparkNotifIds.contains('spark_assigned_${b.id}'),
              data: {
                'bookingId': b.id,
                'relatedId': b.id,
                'trainerId': b.trainerId,
                'trainerName': b.displayTrainerName,
                'status': 'RESERVED',
              },
              createdAt: b.reservedAt ?? b.updatedAt ?? DateTime.now(),
            ),
      ];
      combined.sort((a, b) => (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)));
      return combined;
    }

    void emit() {
      final data = combinedList();
      for (final c in listeners.toList()) {
        if (!c.isClosed) c.add(data);
      }
    }

    void ensureUpstream() {
      notifSub ??= _firestore
          .collection(FirestoreCollections.notifications)
          .where('userId', isEqualTo: userId)
          .snapshots()
          .listen(
        (snap) {
          remoteNotifs = snap.docs.map((d) => NotificationModel.fromDocument(d)).toList();
          emit();
        },
        onError: (_) => emit(),
      );
      broadcastSub ??= _firestore
          .collection(FirestoreCollections.fixedBroadcasts)
          .where('clientId', isEqualTo: userId)
          .snapshots()
          .listen(
        (snap) {
          assignedBroadcasts =
              snap.docs.map((d) => BookingModel.fromDocument(d)).toList();
          emit();
        },
        onError: (_) => emit(),
      );
      readSub ??= _sparkNotifReadSignal.stream.listen((_) => emit());
    }

    Future<void> stopUpstreamIfIdle() async {
      if (listeners.isNotEmpty) return;
      final nSub = notifSub;
      final bSub = broadcastSub;
      final rSub = readSub;
      notifSub = null;
      broadcastSub = null;
      readSub = null;
      await nSub?.cancel();
      await bSub?.cancel();
      await rSub?.cancel();
    }

    return Stream<List<NotificationModel>>.multi((controller) {
      listeners.add(controller);
      controller.add(combinedList());
      ensureUpstream();

      controller.onCancel = () async {
        listeners.remove(controller);
        await stopUpstreamIfIdle();
      };
    });
  }

  /// Marks notification as read
  Future<void> markNotificationRead(String notificationId) async {
    if (notificationId.startsWith('spark_')) {
      _locallyReadSparkNotifIds.add(notificationId);
      _sparkNotifReadSignal.add(null);
      return;
    }
    await _firestore
        .collection(FirestoreCollections.notifications)
        .doc(notificationId)
        .update({'isRead': true});
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Payments & Transaction History
  // ───────────────────────────────────────────────────────────────────────────

  /// Streams payment transaction history for a client (single-field query sorted in memory).
  Stream<List<PaymentModel>> streamClientPayments(String clientId) {
    if (!_isFirebaseActive || clientId.trim().isEmpty) {
      return replayValueStream(<PaymentModel>[]);
    }
    final query = _firestore
        .collection(FirestoreCollections.payments)
        .where('clientId', isEqualTo: clientId);
    return createReplayBroadcastStream(() {
      return query.snapshots().map((snap) {
        final list = snap.docs.map((d) => PaymentModel.fromDocument(d)).toList()
          ..sort((a, b) => (b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0))
              .compareTo(a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0)));
        return list;
      });
    });
  }

  /// Get single payment record by ID
  Future<PaymentModel?> getPayment(String paymentId) async {
    if (paymentId.trim().isEmpty) return null;
    final doc = await _firestore.collection(FirestoreCollections.payments).doc(paymentId).get();
    if (!doc.exists) return null;
    return PaymentModel.fromDocument(doc);
  }

  /// Atomically finalizes a verified payment, allocates session credits,
  /// and confirms any attached booking reservation with idempotency protection.
  Future<PaymentModel> finalizeVerifiedPayment({
    required String paymentDocId,
    required String razorpayPaymentId,
    required String razorpaySignature,
    String? paymentMethod,
  }) async {
    final paymentRef = _firestore.collection(FirestoreCollections.payments).doc(paymentDocId);

    return await _firestore.runTransaction<PaymentModel>((transaction) async {
      final docSnap = await transaction.get(paymentRef);
      if (!docSnap.exists) {
        throw const AuthException('Payment record not found.');
      }

      final payment = PaymentModel.fromDocument(docSnap);

      // Idempotency: Do not grant credits multiple times
      if (payment.isSuccess && payment.creditsGranted) {
        return payment;
      }

      final now = DateTime.now();
      final sessionsCount = payment.sessionsCount ?? 1;

      // 1. Allocate session credits via double-entry transaction
      final creditDocRef = _firestore.collection(FirestoreCollections.sessionCredits).doc(payment.clientId);
      final creditSnap = await transaction.get(creditDocRef);
      final currentCredits = creditSnap.exists
          ? creditSnap.data() ?? {}
          : {'totalPurchased': 0, 'availableBalance': 0};

      final newPurchased = ((currentCredits['totalPurchased'] as num?)?.toInt() ?? 0) + sessionsCount;
      final newAvailable = ((currentCredits['availableBalance'] as num?)?.toInt() ?? 0) + sessionsCount;

      transaction.set(
        creditDocRef,
        {
          'clientId': payment.clientId,
          'totalPurchased': newPurchased,
          'availableBalance': newAvailable,
          'lastUpdated': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );

      final txRef = creditDocRef
          .collection(FirestoreCollections.creditTransactions)
          .doc(FirestoreIdGenerator.creditTransaction());
      transaction.set(txRef, {
        'id': txRef.id,
        'clientId': payment.clientId,
        'type': 'PURCHASE',
        'count': sessionsCount,
        'paymentId': paymentDocId,
        'reason': 'Purchased package: ${payment.displayPackageName} ($sessionsCount sessions)',
        'balanceAfter': newAvailable,
        'timestamp': FieldValue.serverTimestamp(),
      });

      // 2. Activate purchased package record
      final packageDocRef = _firestore
          .collection(FirestoreCollections.purchasedPackages)
          .doc(FirestoreIdGenerator.purchasedPackage());
      final validity = payment.validityDays ?? 30;
      final expiryDate = now.add(Duration(days: validity));

      transaction.set(packageDocRef, {
        'id': packageDocRef.id,
        'clientId': payment.clientId,
        'clientName': 'TRAIN Z Athlete',
        'trainerId': payment.trainerId ?? '',
        'trainerName': payment.trainerName ?? 'Personal Coach',
        'packageId': payment.packageId,
        'packageName': payment.displayPackageName,
        'price': payment.amount,
        'purchaseDate': Timestamp.fromDate(now),
        'startDate': Timestamp.fromDate(now),
        'expiryDate': Timestamp.fromDate(expiryDate),
        'totalDays': validity,
        'totalSessions': sessionsCount,
        'completedSessions': 0,
        'paymentStatus': 'COMPLETED',
        'paymentTransactionId': razorpayPaymentId,
        'status': 'ACTIVE',
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      // 3. Confirm linked booking reservation (if present and not expired)
      if (payment.bookingId != null && payment.bookingId!.isNotEmpty) {
        final bookingRef = _firestore.collection(FirestoreCollections.bookings).doc(payment.bookingId);
        final bookingSnap = await transaction.get(bookingRef);

        if (bookingSnap.exists) {
          final bookingData = bookingSnap.data() ?? {};
          final status = bookingData['status'] as String? ?? '';
          final expiresAt = (bookingData['expiresAt'] as Timestamp?)?.toDate();
          final isExpired = expiresAt != null && expiresAt.isBefore(now);

          if (!isExpired && (status == 'RESERVED' || status == 'PENDING')) {
            transaction.update(bookingRef, {
              'status': 'CONFIRMED',
              'paymentStatus': 'COMPLETED',
              'paymentTransactionId': razorpayPaymentId,
              'packageId': payment.packageId,
              'purchasedPackageId': packageDocRef.id,
              'confirmedAt': Timestamp.fromDate(now),
              'updatedAt': FieldValue.serverTimestamp(),
            });

            final dateStr = (bookingData['sessionDate'] as Timestamp?)?.toDate().toIso8601String().substring(0, 10) ?? '';
            final safeTime = (bookingData['startTime'] as String? ?? '').replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
            final trainerId = bookingData['trainerId'] as String? ?? '';
            if (trainerId.isNotEmpty && dateStr.isNotEmpty) {
              final lockDocId = '${trainerId}_${dateStr}_$safeTime';
              final lockRef = _firestore.collection(FirestoreCollections.slotLocks).doc(lockDocId);
              transaction.set(lockRef, {
                'status': 'CONFIRMED',
                'updatedAt': FieldValue.serverTimestamp(),
              }, SetOptions(merge: true));
            }
          } else if (isExpired && status == 'RESERVED') {
            transaction.update(bookingRef, {
              'status': 'EXPIRED',
              'updatedAt': FieldValue.serverTimestamp(),
            });
          }
        }
      }

      // 4. Update payment record to SUCCESS
      final updated = payment.copyWith(
        status: PaymentStatus.success,
        razorpayPaymentId: razorpayPaymentId,
        razorpaySignature: razorpaySignature,
        paymentMethod: paymentMethod ?? 'ONLINE',
        creditsGranted: true,
        purchasedPackageId: packageDocRef.id,
        verifiedAt: now,
        updatedAt: now,
      );

      transaction.update(paymentRef, {
        'status': 'SUCCESS',
        'razorpayPaymentId': razorpayPaymentId,
        'razorpaySignature': razorpaySignature,
        'paymentMethod': paymentMethod ?? 'ONLINE',
        'creditsGranted': true,
        'purchasedPackageId': packageDocRef.id,
        'verifiedAt': Timestamp.fromDate(now),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      return updated;
    });
  }

  /// Records payment failure or cancellation on the payment document
  Future<void> recordPaymentFailure({
    required String paymentDocId,
    String? errorCode,
    String? errorDescription,
  }) async {
    final paymentRef = _firestore.collection(FirestoreCollections.payments).doc(paymentDocId);
    final paymentSnap = await paymentRef.get();

    await paymentRef.update({
      'status': 'FAILED',
      'errorCode': errorCode ?? 'PAYMENT_CANCELLED_OR_FAILED',
      'errorMessage': errorDescription ?? 'Payment cancelled or failed',
      'updatedAt': FieldValue.serverTimestamp(),
    });

    // Release temporary slot reservation if attached
    if (paymentSnap.exists) {
      final paymentData = paymentSnap.data() ?? {};
      final bookingId = paymentData['bookingId'] as String?;
      if (bookingId != null && bookingId.isNotEmpty) {
        final bookingRef = _firestore.collection(FirestoreCollections.bookings).doc(bookingId);
        final bookingSnap = await bookingRef.get();
        if (bookingSnap.exists) {
          final b = bookingSnap.data() ?? {};
          if (b['status'] == 'RESERVED') {
            await bookingRef.update({
              'status': 'CANCELLED',
              'cancellationReason': 'Payment cancelled or failed during checkout',
              'updatedAt': FieldValue.serverTimestamp(),
            });

            final dateStr = (b['sessionDate'] as Timestamp?)?.toDate().toIso8601String().substring(0, 10) ?? '';
            final safeTime = (b['startTime'] as String? ?? '').replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
            final trainerId = b['trainerId'] as String? ?? '';
            if (trainerId.isNotEmpty && dateStr.isNotEmpty) {
              final lockDocId = '${trainerId}_${dateStr}_$safeTime';
              await _firestore.collection(FirestoreCollections.slotLocks).doc(lockDocId).update({
                'status': 'RELEASED',
                'updatedAt': FieldValue.serverTimestamp(),
              });
            }
          }
        }
      }
    }
  }
}
