import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import '../core/constants/firestore_collections.dart';
import '../core/errors/app_exceptions.dart';

/// Secure Firebase Storage service handling profile pictures and private trainer documents.
class StorageService {
  static final StorageService _instance = StorageService._internal();
  factory StorageService() => _instance;
  static StorageService get instance => _instance;
  StorageService._internal();

  final FirebaseStorage _storage = FirebaseStorage.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static const int maxProfileImageBytes = 5 * 1024 * 1024; // 5 MB
  static const int maxDocumentBytes = 15 * 1024 * 1024;    // 15 MB

  // ───────────────────────────────────────────────────────────────────────────
  // Profile Pictures
  // ───────────────────────────────────────────────────────────────────────────

  /// Uploads user profile photo to: profile_pictures/{userId}/{fileName}
  /// Accessible publicly to authenticated users.
  Future<String> uploadProfilePicture({
    required String userId,
    required File file,
    void Function(double progress)? onProgress,
    bool syncToFirestore = true,
  }) async {
    final rawBytes = await file.readAsBytes();
    final bytes = rawBytes.length;
    if (bytes > maxProfileImageBytes) {
      throw const StorageException(
        'Profile photo exceeds the 5MB size limit.',
        code: 'FILE_TOO_LARGE',
      );
    }

    final ext = file.path.split('.').last.toLowerCase();
    final safeExt = ['jpg', 'jpeg', 'png', 'webp'].contains(ext) ? ext : 'jpg';
    final mime = _resolveImageMime(safeExt);

    String downloadUrl;
    try {
      final fileName = 'avatar_${DateTime.now().millisecondsSinceEpoch}.$safeExt';
      final ref = _storage
          .ref()
          .child('${FirestoreCollections.storageProfilePictures}/$userId/$fileName');

      final metadata = SettableMetadata(
        contentType: mime,
        customMetadata: {'userId': userId},
      );

      final uploadTask = ref.putData(rawBytes, metadata);

      if (onProgress != null) {
        uploadTask.snapshotEvents.listen((event) {
          if (event.totalBytes > 0) {
            final progress =
                (event.bytesTransferred / event.totalBytes).clamp(0.0, 1.0);
            onProgress(progress);
          }
        });
      }

      final snapshot = await uploadTask;
      downloadUrl = await snapshot.ref.getDownloadURL();
    } on FirebaseException catch (e) {
      final msg = (e.message ?? '').toLowerCase();
      final missingBucket =
          e.code == 'object-not-found' ||
          e.code == 'bucket-not-found' ||
          e.code == 'unimplemented' ||
          e.code == 'unknown' ||
          msg.contains('no object exists') ||
          msg.contains('not found') ||
          msg.contains('404');
      if (!missingBucket) rethrow;

      downloadUrl = await _buildInlinePhotoDataUrl(
        rawBytes,
        fallbackMime: mime,
      );
      onProgress?.call(1.0);
    }

    // Sync photoUrl to users document and trainer_profiles document
    if (syncToFirestore && userId.trim().isNotEmpty) {
      final batch = _firestore.batch();
      final userRef = _firestore.collection(FirestoreCollections.users).doc(userId);
      batch.set(userRef, {
        'photoUrl': downloadUrl,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      final trainerRef = _firestore.collection(FirestoreCollections.trainerProfiles).doc(userId);
      batch.set(trainerRef, {
        'photoUrl': downloadUrl,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      await batch.commit();
    }

    return downloadUrl;
  }

  Future<String> _buildInlinePhotoDataUrl(
    Uint8List rawBytes, {
    required String fallbackMime,
  }) async {
    var payload = rawBytes;
    var mime = fallbackMime;

    if (payload.length > 350 * 1024) {
      try {
        final codec = await ui.instantiateImageCodec(
          rawBytes,
          targetWidth: 240,
        );
        final frame = await codec.getNextFrame();
        final byteData = await frame.image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (byteData != null) {
          payload = byteData.buffer.asUint8List();
          mime = 'image/png';
        }
      } catch (_) {}
    }

    return 'data:$mime;base64,${base64Encode(payload)}';
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Private Trainer Documents (Certifications & ID Verifications)
  // ───────────────────────────────────────────────────────────────────────────

  /// Uploads trainer certification document to:
  /// trainer_documents/{trainerId}/certifications/{fileName}
  /// Strictly restricted: readable ONLY by the trainer owner and ADMIN.
  Future<String> uploadTrainerCertification({
    required String trainerId,
    required File file,
    required String certificateTitle,
  }) async {
    final bytes = await file.length();
    if (bytes > maxDocumentBytes) {
      throw const StorageException(
        'Certification document exceeds the 15MB size limit.',
        code: 'FILE_TOO_LARGE',
      );
    }

    final ext = file.path.split('.').last.toLowerCase();
    final sanitizedTitle = certificateTitle.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final fileName = '${sanitizedTitle}_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final storagePath = 'trainer_documents/$trainerId/certifications/$fileName';
    final ref = _storage.ref().child(storagePath);

    final metadata = SettableMetadata(
      contentType: _resolveDocMime(ext),
      customMetadata: {
        'trainerId': trainerId,
        'docType': 'CERTIFICATION',
        'title': certificateTitle,
      },
    );

    final uploadTask = await ref.putFile(file, metadata);
    final downloadUrl = await uploadTask.ref.getDownloadURL();

    // Append to trainer_profiles certificationDocuments array
    if (trainerId.trim().isNotEmpty) {
      await _firestore.collection(FirestoreCollections.trainerProfiles).doc(trainerId).update({
        'certificationDocuments': FieldValue.arrayUnion([downloadUrl]),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    return downloadUrl;
  }

  /// Uploads trainer verification proof (Govt ID, CPR, Degree) to:
  /// trainer_documents/{trainerId}/verifications/{fileName}
  /// Strictly restricted: readable ONLY by the trainer owner and ADMIN.
  Future<String> uploadTrainerVerificationDoc({
    required String trainerId,
    required File file,
    required String docType, // e.g. 'GOVT_ID', 'CPR_AED', 'DEGREE'
  }) async {
    final bytes = await file.length();
    if (bytes > maxDocumentBytes) {
      throw const StorageException(
        'Verification document exceeds the 15MB size limit.',
        code: 'FILE_TOO_LARGE',
      );
    }

    final ext = file.path.split('.').last.toLowerCase();
    final fileName = '${docType}_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final storagePath = 'trainer_documents/$trainerId/verifications/$fileName';
    final ref = _storage.ref().child(storagePath);

    final metadata = SettableMetadata(
      contentType: _resolveDocMime(ext),
      customMetadata: {
        'trainerId': trainerId,
        'docType': docType,
      },
    );

    final uploadTask = await ref.putFile(file, metadata);
    final downloadUrl = await uploadTask.ref.getDownloadURL();

    // Append to trainer_profiles verificationDocuments array
    if (trainerId.trim().isNotEmpty) {
      await _firestore.collection(FirestoreCollections.trainerProfiles).doc(trainerId).update({
        'verificationDocuments': FieldValue.arrayUnion([downloadUrl]),
        'verificationStatus': 'PENDING', // Reset/Set to pending review on new document upload
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    return downloadUrl;
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Client Support Ticket Attachments (Screenshots & Documents)
  // ───────────────────────────────────────────────────────────────────────────

  /// Uploads support complaint screenshot or document to:
  /// support_attachments/{clientId}/{ticketId}/{fileName}
  /// Step 1.4: Single per-user path — readable/writable ONLY by the owner and ADMIN.
  Future<String> uploadSupportAttachment({
    required String ticketId,
    required String clientId,
    required File file,
  }) async {
    final bytes = await file.length();
    if (bytes > 5 * 1024 * 1024) {
      throw const StorageException(
        'Attachment exceeds the 5MB size limit.',
        code: 'FILE_TOO_LARGE',
      );
    }

    final ext = file.path.split('.').last.toLowerCase();
    if (!['jpg', 'jpeg', 'png', 'webp', 'pdf'].contains(ext)) {
      throw const StorageException(
        'Invalid attachment type. Only JPG, PNG, WebP, and PDF documents are allowed.',
        code: 'INVALID_FILE_TYPE',
      );
    }

    final fileName = 'attach_${DateTime.now().millisecondsSinceEpoch}.$ext';
    final storagePath =
        '${FirestoreCollections.storageSupportAttachments}/$clientId/$ticketId/$fileName';
    final ref = _storage.ref().child(storagePath);

    final metadata = SettableMetadata(
      contentType: _resolveDocMime(ext),
      customMetadata: {
        'ticketId': ticketId,
        'clientId': clientId,
      },
    );

    final uploadTask = await ref.putFile(file, metadata);
    return await uploadTask.ref.getDownloadURL();
  }

  // ───────────────────────────────────────────────────────────────────────────
  // MIME type helpers
  // ───────────────────────────────────────────────────────────────────────────

  String _resolveImageMime(String ext) {
    switch (ext) {
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'jpg':
      case 'jpeg':
      default:
        return 'image/jpeg';
    }
  }

  String _resolveDocMime(String ext) {
    if (ext == 'pdf') return 'application/pdf';
    return _resolveImageMime(ext);
  }
}

