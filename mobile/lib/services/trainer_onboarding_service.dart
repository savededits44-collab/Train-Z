import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import '../core/constants/firestore_collections.dart';
import '../core/utils/stream_helpers.dart';

/// Owner-only private trainer record (`trainer_private/{uid}`).
class TrainerPrivateData {
  final String? phoneNumber;
  final String? idProofPath;
  final List<String> certificationPaths;
  final String? adminReviewNotes;
  final String? rejectionReason;
  final String? changesRequestedNotes;
  final String? suspensionReason;
  final bool hasPendingChanges;

  const TrainerPrivateData({
    this.phoneNumber,
    this.idProofPath,
    this.certificationPaths = const [],
    this.adminReviewNotes,
    this.rejectionReason,
    this.changesRequestedNotes,
    this.suspensionReason,
    this.hasPendingChanges = false,
  });

  factory TrainerPrivateData.fromDocument(DocumentSnapshot doc) {
    final map = doc.data() as Map<String, dynamic>? ?? {};
    return TrainerPrivateData(
      phoneNumber: map['phoneNumber'] as String?,
      idProofPath: map['idProofPath'] as String?,
      certificationPaths: (map['certificationPaths'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      adminReviewNotes: map['adminReviewNotes'] as String?,
      rejectionReason: map['rejectionReason'] as String?,
      changesRequestedNotes: map['changesRequestedNotes'] as String?,
      suspensionReason: map['suspensionReason'] as String?,
      hasPendingChanges: map['pendingChanges'] != null,
    );
  }
}

/// Service powering the trainer onboarding draft, private document uploads,
/// versioned submission, and real-time `trainer_private` status syncing.
class TrainerOnboardingService extends ChangeNotifier {
  TrainerOnboardingService._internal();
  static final TrainerOnboardingService instance =
      TrainerOnboardingService._internal();

  FirebaseFunctions get _functions => FirebaseFunctions.instance;
  FirebaseFirestore get _firestore => FirebaseFirestore.instance;
  FirebaseStorage get _storage => FirebaseStorage.instance;

  /// Uploads an ID proof file to the strictly private Storage path.
  Future<String> uploadIdProof({
    required String trainerId,
    required File file,
  }) async {
    final ext = file.path.split('.').last.toLowerCase();
    final path =
        'trainer_documents/$trainerId/id_proof/id_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final ref = _storage.ref().child(path);
    await ref.putFile(file);
    return path;
  }

  /// Uploads a certification file to the strictly private Storage path.
  Future<String> uploadCertification({
    required String trainerId,
    required File file,
  }) async {
    final ext = file.path.split('.').last.toLowerCase();
    final path =
        'trainer_documents/$trainerId/certifications/cert_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final ref = _storage.ref().child(path);
    await ref.putFile(file);
    return path;
  }

  /// Saves onboarding fields as a DRAFT (or applies live edits when APPROVED).
  /// Certification/ID changes while APPROVED are queued in `pendingChanges`.
  Future<Map<String, dynamic>> saveDraft({
    String? displayName,
    String? photoUrl,
    String? phoneNumber,
    String? cityId,
    String? bio,
    List<String>? specialties,
    double? experienceYears,
    int? hourlyRate,
    String? idProofPath,
    List<String>? certificationPaths,
    List<String>? workingDays,
    String? workingHours,
    String? gender,
    String? trainsGenderPreference,
    Map<String, String>? bankDetails,
  }) async {
    final callable = _functions.httpsCallable('saveTrainerDraft');
    final res = await callable.call({
      'displayName': ?displayName,
      'photoUrl': ?photoUrl,
      'phoneNumber': ?phoneNumber,
      'cityId': ?cityId,
      'bio': ?bio,
      'specialties': ?specialties,
      'experienceYears': ?experienceYears,
      'hourlyRate': ?hourlyRate,
      'idProofPath': ?idProofPath,
      'certificationPaths': ?certificationPaths,
      'workingDays': ?workingDays,
      'workingHours': ?workingHours,
      'gender': ?gender,
      'trainsGenderPreference': ?trainsGenderPreference,
      'bankDetails': ?bankDetails,
    });
    return Map<String, dynamic>.from(res.data as Map? ?? {});
  }

  /// Submits (or resubmits) the completed trainer application for Super Admin review.
  Future<Map<String, dynamic>> submitApplication() async {
    final callable = _functions.httpsCallable('submitApplication');
    final res = await callable.call();
    return Map<String, dynamic>.from(res.data as Map? ?? {});
  }

  /// Streams the authenticated trainer's private metadata (reasons, notes, pendingChanges).
  Stream<TrainerPrivateData?> streamPrivateData(String trainerId) {
    if (trainerId.trim().isEmpty) return replayValueStream(null);
    try {
      final docRef = _firestore
          .collection(FirestoreCollections.trainerPrivate)
          .doc(trainerId);
      return createReplayBroadcastStream(() {
        return docRef
            .snapshots()
            .map((doc) => doc.exists ? TrainerPrivateData.fromDocument(doc) : null);
      });
    } catch (_) {
      return replayValueStream(null);
    }
  }

  /// Streams public status for live client/trainer sync.
  Stream<DocumentSnapshot> streamTrainerPublicDoc(String trainerId) {
    final docRef = _firestore
        .collection(FirestoreCollections.trainerProfiles)
        .doc(trainerId);
    return createReplayBroadcastStream(() => docRef.snapshots());
  }
}
