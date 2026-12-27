import 'dart:async';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../core/constants/firestore_collections.dart';
import '../core/errors/app_exceptions.dart';
import '../core/utils/validators.dart';
import '../shared/models/trainer_profile_model.dart';
import '../shared/models/user_model.dart';
import 'booking_service.dart';
import 'client_settings_service.dart';
import 'credit_service.dart';
import 'email_otp_service.dart';
import 'notification_service.dart';
import 'review_service.dart';
import 'support_service.dart';

/// Single, unified authentication service for TRAIN Z (both Clients and Trainers).
/// Roles and permissions are strictly decoupled from public authentication tokens.
class AuthService {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  static AuthService get instance => _instance;
  AuthService._internal();

  FirebaseAuth? _authInstance;
  FirebaseAuth get _auth {
    _authInstance ??= FirebaseAuth.instance;
    return _authInstance!;
  }

  FirebaseFirestore? _firestoreInstance;
  FirebaseFirestore get _firestore {
    _firestoreInstance ??= FirebaseFirestore.instance;
    return _firestoreInstance!;
  }

  final GoogleSignIn _googleSignIn = GoogleSignIn();

  User? get currentUser {
    try {
      return _auth.currentUser;
    } catch (_) {
      return null;
    }
  }

  UserRole? _cachedRole;
  UserRole? get currentRole => _cachedRole;
  bool _cachedEmailVerified = false;

  Stream<User?> get authStateChanges {
    try {
      return _auth.authStateChanges();
    } catch (_) {
      return Stream.value(null);
    }
  }

  /// Checks if current authenticated user has verified their email address
  /// (via Firebase Auth, Google OAuth, or Brevo OTP verification in Firestore).
  bool get isEmailVerified {
    try {
      final user = _auth.currentUser;
      if (user == null) return false;
      final isGoogle = user.providerData.any((p) => p.providerId == 'google.com');
      return user.emailVerified || isGoogle || _cachedEmailVerified;
    } catch (_) {
      return false;
    }
  }

  /// Stream of current typed UserModel from Firestore
  Stream<UserModel?> get currentUserProfileStream {
    try {
      final uid = currentUser?.uid;
      if (uid == null || uid.trim().isEmpty) return Stream.value(null);
      return _firestore
          .collection(FirestoreCollections.users)
          .doc(uid)
          .snapshots()
          .map((snapshot) {
        if (!snapshot.exists || snapshot.data() == null) return null;
        return UserModel.fromDocument(snapshot);
      });
    } catch (_) {
      return Stream.value(null);
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Authentication Actions
  // ───────────────────────────────────────────────────────────────────────────

  bool _isTransientNetworkFailure(Object error) {
    if (error is SocketException || error is TimeoutException) return true;
    if (error is FirebaseAuthException) {
      return error.code == 'network-request-failed' ||
          error.code == 'timeout' ||
          error.code == 'unavailable';
    }
    if (error is FirebaseException) {
      return error.code == 'unavailable' ||
          error.code == 'deadline-exceeded';
    }
    return false;
  }

  Future<T> _withTransientRetry<T>(
    Future<T> Function() action, {
    int maxAttempts = 3,
  }) async {
    Object? lastError;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        return await action();
      } catch (e) {
        lastError = e;
        if (attempt >= maxAttempts || !_isTransientNetworkFailure(e)) {
          rethrow;
        }
        await Future<void>.delayed(Duration(milliseconds: 500 * attempt));
      }
    }
    throw lastError!;
  }

  /// Sign up with Email and Password.
  /// Note: [requestedRole] must be CLIENT or TRAINER. ADMIN and null are strictly blocked.
  Future<UserCredential> signUpWithEmail({
    required String name,
    required String email,
    required String password,
    String? phoneNumber,
    UserRole? requestedRole,
    Gender? gender,
    TrainerCategory? trainerCategory,
    double? experienceYears,
    int? age,
    String? preferredWorkoutTime,
  }) async {
    // Security Guard: Prevent public users from registering without a valid role or with ADMIN role
    if (requestedRole == UserRole.admin) {
      throw const RolePermissionException(
        'Public registration for ADMIN role is strictly forbidden.',
      );
    }
    if (requestedRole == null) {
      throw const RolePermissionException(
        'Account role (Athlete/Client or Trainer) is required for registration.',
      );
    }

    final cleanEmail = Validators.sanitizeEmail(email);
    final cleanName = Validators.sanitizeName(name);
    final cleanPhone = (phoneNumber != null && phoneNumber.trim().isNotEmpty)
        ? Validators.sanitizePhone(phoneNumber)
        : null;

    // Auto-retry transient network/DNS blips during Firebase Auth account creation.
    // If attempt 1 created the Auth account right before dropping the response,
    // recover cleanly when attempt 2 sees email-already-in-use with matching credentials
    // and no Firestore profile doc yet.
    var sawTransientAuthFailure = false;
    late final UserCredential credential;
    for (var attempt = 1; attempt <= 3; attempt++) {
      try {
        credential = await _auth
            .createUserWithEmailAndPassword(
              email: cleanEmail,
              password: password,
            )
            .timeout(const Duration(seconds: 20));
        break;
      } on FirebaseAuthException catch (e) {
        if (e.code == 'email-already-in-use' && sawTransientAuthFailure) {
          try {
            final recovered = await _auth
                .signInWithEmailAndPassword(
                  email: cleanEmail,
                  password: password,
                )
                .timeout(const Duration(seconds: 15));
            final recoveredUser = recovered.user;
            if (recoveredUser != null) {
              final existingDoc = await _firestore
                  .collection(FirestoreCollections.users)
                  .doc(recoveredUser.uid)
                  .get();
              if (!existingDoc.exists) {
                credential = recovered;
                break;
              }
            }
          } catch (_) {
            // Fall through to original email-already-in-use
          }
          rethrow;
        }
        if (attempt < 3 && _isTransientNetworkFailure(e)) {
          sawTransientAuthFailure = true;
          await Future<void>.delayed(Duration(milliseconds: 600 * attempt));
          continue;
        }
        rethrow;
      } on TimeoutException {
        sawTransientAuthFailure = true;
        if (attempt < 3) {
          await Future<void>.delayed(Duration(milliseconds: 600 * attempt));
          continue;
        }
        throw FirebaseAuthException(
          code: 'network-request-failed',
          message: 'Connection timed out while creating your account.',
        );
      }
    }

    final user = credential.user;
    if (user != null) {
      // Best-effort Auth display name update; Firestore batch below stores displayName authoritatively.
      try {
        await user.updateDisplayName(cleanName).timeout(const Duration(seconds: 8));
      } catch (e) {
        debugPrint('Notice: updateDisplayName skipped during signup: $e');
      }

      try {
        final batch = _firestore.batch();

        // 1. Create primary user document with explicit role
        final userModel = UserModel(
          uid: user.uid,
          email: cleanEmail,
          displayName: cleanName,
          phoneNumber: cleanPhone,
          role: requestedRole,
          gender: gender,
          status: UserStatus.active,
          isEmailVerified: user.emailVerified,
          isOnboarded: false,
          createdAt: DateTime.now(),
          lastLoginAt: DateTime.now(),
        );

        final userMap = userModel.toMap();
        userMap['displayTitle'] = requestedRole == UserRole.trainer
            ? 'Trainer - $cleanName'
            : 'Athlete - $cleanName';
        if (age != null) {
          userMap['age'] = age;
        }

        batch.set(
          _firestore.collection(FirestoreCollections.users).doc(user.uid),
          userMap,
          SetOptions(merge: true),
        );

        // 2. If registered as CLIENT, initialize client_profiles (session_credits is backend-managed)
        if (requestedRole == UserRole.client) {
          final cleanWorkoutTime = preferredWorkoutTime?.trim();
          batch.set(
            _firestore.collection(FirestoreCollections.clientProfiles).doc(user.uid),
            {
              'uid': user.uid,
              'displayTitle': 'Athlete - $cleanName',
              if (cleanWorkoutTime != null && cleanWorkoutTime.isNotEmpty)
                'preferredWorkoutTime': cleanWorkoutTime,
              'fitnessGoals': <String>[],
              'fitnessLevel': null,
              'preferredCityId': null,
              'createdAt': FieldValue.serverTimestamp(),
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
        }

        // 3. If registered as TRAINER, initialize public trainer_profiles fields only.
        // Category, approval, active flag, ratings, and private docs are backend-managed.
        if (requestedRole == UserRole.trainer) {
          batch.set(
            _firestore.collection(FirestoreCollections.trainerProfiles).doc(user.uid),
            {
              'uid': user.uid,
              'displayName': cleanName,
              'displayTitle': 'Trainer - $cleanName',
              'age': ?age,
              'verificationStatus': 'PENDING',
              'experienceYears': experienceYears ?? 0.0,
              'specialties': <String>[],
              'hourlyRate': 500,
              'isActive': false,
              'ratingAvg': 0.0,
              'totalReviews': 0,
              'createdAt': FieldValue.serverTimestamp(),
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
        }

        await _withTransientRetry(
          () => batch.commit().timeout(const Duration(seconds: 15)),
          maxAttempts: 2,
        );
      } catch (e) {
        // Atomic rollback: never leave an orphaned Firebase Auth user if Firestore provisioning fails
        try {
          await user.delete();
        } catch (_) {}
        try {
          await _auth.signOut();
        } catch (_) {}
        if (e is TrainZException) rethrow;
        if (_isTransientNetworkFailure(e)) {
          throw FirebaseAuthException(
            code: 'network-request-failed',
            message: 'Connection interrupted while saving your profile.',
          );
        }
        throw const AuthException(
          'Could not complete account setup. No partial account was saved—please try again.',
        );
      }

      // Dispatch Firebase Auth verification email link automatically (production-grade, zero secrets needed)
      try {
        if (!user.emailVerified) {
          await user.sendEmailVerification().timeout(const Duration(seconds: 15));
          _lastVerificationEmailSentAt = DateTime.now();
        }
      } catch (e) {
        debugPrint('Notice: Initial verification email notice: $e');
      }
      await getUserModel(user.uid);
    }

    return credential;
  }

  /// Sign in with Email and Password
  Future<UserCredential> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final cleanEmail = Validators.sanitizeEmail(email);
    final credential = await _withTransientRetry(
      () => _auth
          .signInWithEmailAndPassword(
            email: cleanEmail,
            password: password,
          )
          .timeout(const Duration(seconds: 20)),
      maxAttempts: 2,
    );

    final user = credential.user;
    if (user != null) {
      final userRef = _firestore.collection(FirestoreCollections.users).doc(user.uid);
      final existingSnap = await userRef.get();

      if (existingSnap.exists) {
        // Only update lastLoginAt; Step 1 rules lock client edits to `isEmailVerified`.
        await userRef.update({
          'lastLoginAt': FieldValue.serverTimestamp(),
        });
      }
      await getUserModel(user.uid);
    }

    return credential;
  }

  /// Safely repairs an incomplete/orphaned user record created before atomic rollback
  /// (e.g., Auth account exists without a `users/{uid}` doc or with `role == null`),
  /// without ever allowing cross-role hijacking.
  Future<UserModel?> ensurePortalProfileForIncompleteAuth({
    required User user,
    required UserRole targetRole,
  }) async {
    if (targetRole == UserRole.admin) return null;

    final userRef = _firestore.collection(FirestoreCollections.users).doc(user.uid);
    final userSnap = await userRef.get();

    if (userSnap.exists && userSnap.data() != null) {
      final model = UserModel.fromDocument(userSnap);
      if (model.role != null) {
        // Existing role is immutable; caller enforces portal boundary.
        return model;
      }
    }

    // Check if a role-specific profile already exists so we never flip roles
    final trainerSnap = await _firestore
        .collection(FirestoreCollections.trainerProfiles)
        .doc(user.uid)
        .get();
    final clientSnap = await _firestore
        .collection(FirestoreCollections.clientProfiles)
        .doc(user.uid)
        .get();

    UserRole resolvedRole = targetRole;
    if (trainerSnap.exists && !clientSnap.exists) {
      resolvedRole = UserRole.trainer;
    } else if (clientSnap.exists && !trainerSnap.exists) {
      resolvedRole = UserRole.client;
    }

    // If the inferred existing profile belongs to the other portal, don't mask it
    if (resolvedRole != targetRole) {
      return UserModel(
        uid: user.uid,
        email: user.email ?? '',
        displayName: user.displayName,
        role: resolvedRole,
        status: UserStatus.active,
        isEmailVerified: user.emailVerified,
      );
    }

    final isGoogle = user.providerData.any((p) => p.providerId == 'google.com');
    final isVerified = user.emailVerified || isGoogle;
    final cleanEmail = Validators.sanitizeEmail(user.email ?? '');
    final cleanName = (user.displayName != null && user.displayName!.trim().isNotEmpty)
        ? Validators.sanitizeName(user.displayName!)
        : (cleanEmail.contains('@') ? cleanEmail.split('@').first : 'TRAIN Z User');

    final batch = _firestore.batch();
    if (!userSnap.exists) {
      final newUser = UserModel(
        uid: user.uid,
        email: cleanEmail,
        displayName: cleanName,
        photoUrl: user.photoURL,
        role: resolvedRole,
        status: UserStatus.active,
        isEmailVerified: isVerified,
        isOnboarded: false,
        createdAt: DateTime.now(),
        lastLoginAt: DateTime.now(),
      );
      batch.set(userRef, newUser.toMap());
    } else {
      batch.update(userRef, {
        'role': resolvedRole.toFirestore(),
        'email': cleanEmail,
        'isEmailVerified': isVerified,
        'lastLoginAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }

    if (resolvedRole == UserRole.client && !clientSnap.exists) {
      batch.set(
        _firestore.collection(FirestoreCollections.clientProfiles).doc(user.uid),
        {
          'uid': user.uid,
          'fitnessGoals': <String>[],
          'fitnessLevel': null,
          'preferredCityId': null,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    }

    await batch.commit();
    return await getUserModel(user.uid);
  }

  /// Continue / Sign in with Google (OAuth) with strict role enforcement
  Future<UserCredential?> signInWithGoogle({
    UserRole? requestedRole,
  }) async {
    if (requestedRole == UserRole.admin) {
      throw const RolePermissionException(
        'Public registration for ADMIN role is strictly forbidden.',
      );
    }

    final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();
    if (googleUser == null) return null; // Cancelled

    final GoogleSignInAuthentication googleAuth =
        await googleUser.authentication;

    final OAuthCredential credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );

    final userCredential = await _auth.signInWithCredential(credential);
    final user = userCredential.user;

    if (user != null) {
      final docRef = _firestore.collection(FirestoreCollections.users).doc(user.uid);
      final doc = await docRef.get();

      if (!doc.exists) {
        if (requestedRole == null) {
          await signOut();
          throw const RolePermissionException(
            'Please choose the Athlete or Trainer portal to register with Google.',
          );
        }

        final batch = _firestore.batch();
        final cleanEmail = Validators.sanitizeEmail(user.email ?? googleUser.email);
        final rawName = user.displayName ?? googleUser.displayName ?? '';
        final cleanName = rawName.trim().isNotEmpty ? Validators.sanitizeName(rawName) : '';

        final newUser = UserModel(
          uid: user.uid,
          email: cleanEmail,
          displayName: cleanName,
          photoUrl: user.photoURL,
          role: requestedRole,
          status: UserStatus.active,
          isEmailVerified: true, // Google accounts are pre-verified
          isOnboarded: false,
          createdAt: DateTime.now(),
          lastLoginAt: DateTime.now(),
        );
        final googleUserMap = newUser.toMap();
        final labelName = cleanName.isNotEmpty ? cleanName : cleanEmail;
        googleUserMap['displayTitle'] = requestedRole == UserRole.trainer
            ? 'Trainer - $labelName'
            : 'Athlete - $labelName';
        batch.set(docRef, googleUserMap);

        if (requestedRole == UserRole.client) {
          batch.set(
            _firestore.collection(FirestoreCollections.clientProfiles).doc(user.uid),
            {
              'uid': user.uid,
              'displayTitle': 'Athlete - $labelName',
              'fitnessGoals': <String>[],
              'fitnessLevel': null,
              'preferredCityId': null,
              'createdAt': FieldValue.serverTimestamp(),
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
        }
        await batch.commit();
        await getUserModel(user.uid);
      } else {
        final existingUser = UserModel.fromDocument(doc);

        if (existingUser.status == UserStatus.suspended) {
          await signOut();
          throw const AuthException(
            'Your account is currently suspended. Please contact support@trainz.app.',
          );
        }

        if (existingUser.role != null &&
            requestedRole != null &&
            existingUser.role != requestedRole) {
          await signOut();
          final portalName = existingUser.role == UserRole.trainer
              ? 'Trainer portal'
              : existingUser.role == UserRole.client
                  ? 'Athlete/Client portal'
                  : 'Admin portal';
          throw RolePermissionException(
            'This Google account is already registered for the $portalName. Please sign in there.',
          );
        }

        if (existingUser.role == null && requestedRole != null) {
          await ensurePortalProfileForIncompleteAuth(
            user: user,
            targetRole: requestedRole,
          );
        } else {
          await docRef.update({
            'lastLoginAt': FieldValue.serverTimestamp(),
            'isEmailVerified': true,
          });
          await getUserModel(user.uid);
        }
      }
    }

    return userCredential;
  }

  DateTime? _lastVerificationEmailSentAt;
  static const int resendCooldownSeconds = 60;

  int get resendCooldownRemaining {
    if (_lastVerificationEmailSentAt == null) return 0;
    final diff = DateTime.now().difference(_lastVerificationEmailSentAt!).inSeconds;
    return diff < resendCooldownSeconds ? resendCooldownSeconds - diff : 0;
  }

  /// Sends a Firebase Auth email verification link with cooldown protection.
  Future<void> sendEmailVerification({bool enforceCooldown = true}) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const AuthException('No authenticated user session found.');
    }

    if (user.emailVerified) {
      await reloadAndCheckEmailVerification();
      return;
    }

    if (enforceCooldown && resendCooldownRemaining > 0) {
      throw AuthException(
        'Please wait ${resendCooldownRemaining}s before requesting another verification email.',
      );
    }

    await user.sendEmailVerification().timeout(const Duration(seconds: 15));
    _lastVerificationEmailSentAt = DateTime.now();
  }

  /// Verifies the 6-digit Brevo OTP directly against Firestore, marks the user
  /// verified in `users/{uid}`, and returns true when verified.
  Future<bool> verifyEmailOtp(String otp) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const AuthException('No authenticated user session found.');
    }

    await EmailOtpService.instance.verifyVerificationOtp(otp);
    _cachedEmailVerified = true;

    try {
      await user.reload();
    } catch (_) {}

    final model = await getUserModel(user.uid);
    return (model?.isEmailVerified ?? true) || isEmailVerified;
  }

  /// Reloads user from Firebase Authentication and Firestore to check if email is verified.
  Future<bool> reloadAndCheckEmailVerification() async {
    final user = _auth.currentUser;
    if (user == null) return false;

    try {
      await user.reload();
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-disabled') {
        throw const AuthException('This account has been disabled. Please contact support.');
      } else if (e.code == 'user-not-found') {
        throw const AuthException('User account no longer exists. Please sign up again.');
      } else if (e.code == 'network-request-failed') {
        throw const AuthException('Network connection error. Please check your internet connection.');
      }
      return false;
    } catch (_) {
      return false;
    }

    final updated = _auth.currentUser;
    if (updated == null) return false;

    final userModel = await getUserModel(updated.uid);
    final isGoogle = updated.providerData.any((p) => p.providerId == 'google.com');
    final verified = updated.emailVerified || isGoogle || (userModel?.isEmailVerified == true);
    _cachedEmailVerified = verified;

    return verified;
  }

  /// Password reset link to user's registered email
  Future<void> sendPasswordResetEmail(String email) async {
    await _auth.sendPasswordResetEmail(email: email.trim());
  }

  /// Change password for email/password authenticated user.
  /// Requires re-authenticating with [currentPassword] before updating to [newPassword].
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    if (newPassword.trim().length < 6) {
      throw const AuthException('New password must be at least 6 characters.');
    }

    final user = currentUser;
    if (user == null) {
      throw const AuthException('No authenticated user session found.');
    }

    final email = user.email;
    if (email != null && email.isNotEmpty) {
      try {
        final cred = EmailAuthProvider.credential(
          email: email,
          password: currentPassword.trim(),
        );
        await user.reauthenticateWithCredential(cred);
      } catch (e) {
        throw AuthException('Current password incorrect or reauthentication failed: $e');
      }
    }

    await user.updatePassword(newPassword.trim());
  }

  /// Reauthenticates current user session with password
  Future<void> reauthenticate(String password) async {
    final user = currentUser;
    if (user == null) {
      throw const AuthException('No authenticated user session found.');
    }
    final email = user.email;
    if (email == null || email.isEmpty) return;

    final cred = EmailAuthProvider.credential(
      email: email,
      password: password.trim(),
    );
    await user.reauthenticateWithCredential(cred);
  }

  /// Updates email address with Firebase Authentication verification
  Future<void> updateEmailAddress(String newEmail) async {
    final cleanEmail = newEmail.trim().toLowerCase();
    if (!cleanEmail.contains('@') || !cleanEmail.contains('.')) {
      throw const AuthException('Please provide a valid email address.');
    }

    final user = currentUser;
    if (user == null) {
      throw const AuthException('No authenticated user session found.');
    }

    try {
      await user.verifyBeforeUpdateEmail(cleanEmail);
    } catch (e) {
      debugPrint('Notice: Email verification trigger: $e');
    }

    await _firestore.collection(FirestoreCollections.users).doc(user.uid).set({
      'email': cleanEmail,
      'isEmailVerified': false,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Updates phone number in users and trainer_profiles
  Future<void> updatePhoneNumber(String newPhone) async {
    final clean = newPhone.trim();
    if (clean.length < 10) {
      throw const AuthException('Phone number must have at least 10 digits.');
    }

    final user = currentUser;
    if (user == null) {
      throw const AuthException('No authenticated user session found.');
    }

    final batch = _firestore.batch();
    final userRef = _firestore.collection(FirestoreCollections.users).doc(user.uid);
    batch.set(userRef, {
      'phoneNumber': clean,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    final trainerRef = _firestore.collection(FirestoreCollections.trainerProfiles).doc(user.uid);
    batch.set(trainerRef, {
      'mobileNumber': clean,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await batch.commit();
  }

  /// Sign out from both Firebase and Google session and securely clear in-memory caches
  Future<void> signOut() async {
    _cachedRole = null;
    _cachedEmailVerified = false;
    try {
      await Future.wait([
        _auth.signOut(),
        _googleSignIn.signOut(),
      ]);
    } catch (_) {}

    // Securely clear sensitive in-memory session caches to prevent cross-account leaks
    try {
      BookingService.instance.clearBookings();
      ClientSettingsService.instance.resetMockStore();
      CreditService().resetMockCredits();
      SupportService.instance.resetMockTickets();
      ReviewService.instance.resetMockReviews();
      NotificationService.instance.clearCache();
    } catch (_) {}
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Profile & Role Handling
  // ───────────────────────────────────────────────────────────────────────────

  /// Fetch user document map (backward compatible)
  Future<Map<String, dynamic>?> getUserProfile(
    String uid, {
    GetOptions? options,
  }) async {
    if (uid.trim().isEmpty) return null;
    final doc = await _firestore
        .collection(FirestoreCollections.users)
        .doc(uid)
        .get(options);
    return doc.data();
  }

  /// Fetch strongly-typed UserModel
  Future<UserModel?> getUserModel(String uid) async {
    if (uid.trim().isEmpty) return null;
    try {
      final doc = await _firestore.collection(FirestoreCollections.users).doc(uid).get();
      if (doc.exists && doc.data() != null) {
        final model = UserModel.fromDocument(doc);
        _cachedRole = model.role;
        _cachedEmailVerified = model.isEmailVerified;
        return model;
      }
    } catch (e) {
      debugPrint('Notice: Error fetching user model: $e');
    }
    return null;
  }

  /// Fetch strongly-typed TrainerProfileModel
  Future<TrainerProfileModel?> getTrainerProfile(
    String uid, {
    GetOptions? options,
  }) async {
    if (uid.trim().isEmpty) return null;
    try {
      final doc = await _firestore
          .collection(FirestoreCollections.trainerProfiles)
          .doc(uid)
          .get(options);
      if (doc.exists && doc.data() != null) {
        return TrainerProfileModel.fromDocument(doc);
      }
    } catch (e) {
      debugPrint('Notice: Error fetching trainer profile: $e');
    }
    return null;
  }

  /// Stream of current typed TrainerProfileModel from Firestore
  Stream<TrainerProfileModel?> trainerProfileStream(String uid) {
    if (uid.trim().isEmpty) return Stream.value(null);
    return _firestore
        .collection(FirestoreCollections.trainerProfiles)
        .doc(uid)
        .snapshots()
        .map((snapshot) {
      if (!snapshot.exists || snapshot.data() == null) return null;
      return TrainerProfileModel.fromDocument(snapshot);
    });
  }

  /// Update client onboarding preferences (backward compatible)
  Future<void> saveClientOnboarding({
    required String goal,
    required String fitnessLevel,
    Gender? gender,
    String? preferredCityId,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null || uid.trim().isEmpty) return;

    final batch = _firestore.batch();

    // 1. Update users collection
    final userRef = _firestore.collection(FirestoreCollections.users).doc(uid);
    final userUpdates = <String, dynamic>{
      'role': 'CLIENT',
      'onboarded': true,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (gender != null) {
      userUpdates['gender'] = gender.toFirestore();
    }
    batch.set(userRef, userUpdates, SetOptions(merge: true));

    // 2. Populate client_profiles collection (session_credits is managed by backend)
    final clientProfileRef = _firestore.collection(FirestoreCollections.clientProfiles).doc(uid);
    batch.set(clientProfileRef, {
      'uid': uid,
      'fitnessGoals': [goal],
      'fitnessLevel': fitnessLevel,
      'preferredCityId': preferredCityId,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await batch.commit();
  }

  /// Update trainer onboarding credentials (backward compatible)
  Future<void> saveTrainerOnboarding({
    required List<String> specialties,
    required String experience,
    required String bio,
    Gender? gender,
    String? cityId,
    int? hourlyRate,
  }) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null || uid.trim().isEmpty) return;

    final batch = _firestore.batch();

    // 1. Update users collection
    final userRef = _firestore.collection(FirestoreCollections.users).doc(uid);
    final userUpdates = <String, dynamic>{
      'role': 'TRAINER',
      'onboarded': true,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (gender != null) {
      userUpdates['gender'] = gender.toFirestore();
    }
    batch.set(userRef, userUpdates, SetOptions(merge: true));

    // 2. Populate public trainer_profiles fields only (protected fields are backend-managed)
    int years = int.tryParse(experience.replaceAll(RegExp(r'[^0-9]'), '')) ?? 1;
    final trainerProfileRef = _firestore.collection(FirestoreCollections.trainerProfiles).doc(uid);
    batch.set(trainerProfileRef, {
      'uid': uid,
      'bio': bio,
      'specialties': specialties,
      'experienceYears': years,
      'cityId': cityId,
      'hourlyRate': hourlyRate ?? 500,
      'verificationStatus': 'PENDING',
      'isActive': false,
      'ratingAvg': 0.0,
      'totalReviews': 0,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await batch.commit();
  }

  /// Initialize or update experience for an existing authenticated trainer
  Future<void> initializeTrainerProfile({
    required String uid,
    required TrainerCategory category,
    double experienceYears = 0.0,
  }) async {
    final batch = _firestore.batch();
    final userRef = _firestore.collection(FirestoreCollections.users).doc(uid);
    batch.set(userRef, {
      'role': 'TRAINER',
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    final trainerProfileRef = _firestore.collection(FirestoreCollections.trainerProfiles).doc(uid);
    batch.set(trainerProfileRef, {
      'uid': uid,
      'experienceYears': experienceYears,
      'verificationStatus': 'PENDING',
      'isActive': false,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await batch.commit();
  }

  /// Creates or updates a trainer hiring request in Firestore (used after Google Sign-Up
  /// or pre-signup onboarding) with PENDING verification status for Super Admin review.
  Future<void> initializeTrainerHiringRequest({
    required String uid,
    required String name,
    required int age,
    required double experienceYears,
    TrainerCategory category = TrainerCategory.trainer,
  }) async {
    final userRef = _firestore.collection(FirestoreCollections.users).doc(uid);
    final trainerProfileRef =
        _firestore.collection(FirestoreCollections.trainerProfiles).doc(uid);

    final userSnap = await userRef.get();
    final trainerSnap = await trainerProfileRef.get();

    final batch = _firestore.batch();

    if (!userSnap.exists || userSnap.data()?['role'] == null) {
      batch.set(userRef, {
        'role': 'TRAINER',
        'displayName': name.trim(),
        'age': age,
        'onboarded': true,
        'isOnboarded': true,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } else {
      batch.set(userRef, {
        'displayName': name.trim(),
        'age': age,
        'onboarded': true,
        'isOnboarded': true,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }

    if (!trainerSnap.exists) {
      batch.set(trainerProfileRef, {
        'uid': uid,
        'displayName': name.trim(),
        'age': age,
        'experienceYears': experienceYears,
        'verificationStatus': 'PENDING',
        'specialties': <String>[],
        'hourlyRate': 500,
        'isActive': false,
        'ratingAvg': 0.0,
        'totalReviews': 0,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      batch.set(trainerProfileRef, {
        'displayName': name.trim(),
        'age': age,
        'experienceYears': experienceYears,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }

    await batch.commit();
  }

  /// Real-time stream of a trainer's profile/verification status from Firestore.
  Stream<TrainerProfileModel?> streamTrainerProfile(String uid) {
    return _firestore
        .collection(FirestoreCollections.trainerProfiles)
        .doc(uid)
        .snapshots()
        .map((doc) => doc.exists ? TrainerProfileModel.fromDocument(doc) : null);
  }
}
