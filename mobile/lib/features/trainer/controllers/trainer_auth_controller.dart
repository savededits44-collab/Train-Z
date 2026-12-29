import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../../core/errors/app_exceptions.dart';
import '../../../core/security/auth_rate_limiter.dart';
import '../../../core/utils/validators.dart';
import '../../../services/auth_service.dart';
import '../../../services/trainer_profile_service.dart';
import '../../../shared/models/trainer_profile_model.dart';
import '../../../shared/models/user_model.dart';

enum TrainerAuthNavigationTarget {
  verifyEmail,
  categorySelection,
  pendingApproval,
  approved,
  rejected,
  suspended,
}

/// Dedicated authentication controller for TRAIN Z Trainer flows.
/// Enforces trusted backend logic, role boundaries, and approval status lifecycle.
class TrainerAuthController extends ChangeNotifier {
  final AuthService _authService;

  TrainerAuthController({AuthService? authService})
      : _authService = authService ?? AuthService();

  bool _isLoading = false;
  String? _errorMessage;
  UserModel? _currentTrainerUser;
  TrainerProfileModel? _currentTrainerProfile;

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  UserModel? get currentTrainerUser => _currentTrainerUser;
  TrainerProfileModel? get currentTrainerProfile => _currentTrainerProfile;
  bool get isAuthenticated => _authService.currentUser != null;
  bool get isEmailVerified => _authService.isEmailVerified;

  // ───────────────────────────────────────────────────────────────────────────
  // Form Validations
  // ───────────────────────────────────────────────────────────────────────────

  static String? validateServiceAreaStatic(String? value) {
    final clean = value?.trim() ?? '';
    if (clean.length < 3) {
      return 'Please enter your workout Area & City (e.g. Kalyani Nagar, Pune).';
    }
    return null;
  }

  static String? validateBioStatic(String? value) {
    final clean = value?.trim() ?? '';
    if (clean.length < 15) {
      return 'Please add a short coaching bio (at least 15 characters).';
    }
    return null;
  }

  static String? validatePreferredRateStatic(String? value) {
    final clean = value?.trim() ?? '';
    if (clean.isEmpty) return null;
    final rate = int.tryParse(clean);
    if (rate == null || rate < 300 || rate > 5000) {
      return 'Preferred session rate must be between ₹300 and ₹5,000.';
    }
    return null;
  }

  static String? validatePreSignupInfoStatic({
    required String name,
    required String ageText,
    required String experienceText,
  }) {
    final nameError = Validators.validateName(name);
    if (nameError != null) return nameError;

    final ageError = Validators.validateTrainerAge(ageText);
    if (ageError != null) return ageError;

    final expError = Validators.validateTrainerExperience(experienceText);
    if (expError != null) return expError;

    return null;
  }

  String? validatePreSignupInfo({
    required String name,
    required String ageText,
    required String experienceText,
  }) {
    return validatePreSignupInfoStatic(
      name: name,
      ageText: ageText,
      experienceText: experienceText,
    );
  }

  static String? validateRegistrationFormStatic({
    required String name,
    required String email,
    required String phoneNumber,
    required String password,
    required String confirmPassword,
  }) {
    final nameError = Validators.validateName(name);
    if (nameError != null) return nameError;

    final emailError = Validators.validateEmail(email);
    if (emailError != null) return emailError;

    final phoneError = Validators.validatePhone(phoneNumber);
    if (phoneError != null) return phoneError;

    final passError = Validators.validatePassword(password);
    if (passError != null) return passError;

    final confirmError = Validators.validateConfirmPassword(password, confirmPassword);
    if (confirmError != null) return confirmError;

    return null;
  }

  static String? validateCategorySelectionStatic({
    required TrainerCategory category,
    required double experienceYears,
    bool hasConfirmedCertificate = false,
  }) {
    if (category == TrainerCategory.professionalTrainer) {
      return 'Professional Trainer category is Coming Soon and unavailable at launch.';
    }

    if (category == TrainerCategory.advancedTrainer) {
      if (experienceYears < 3.5) {
        return 'Advanced Trainers must have at least 3.5 years of relevant training experience.';
      }
      if (!hasConfirmedCertificate) {
        return 'You must confirm possession of relevant professional certificates and qualifications.';
      }
    }

    // Standard Trainer (TrainerCategory.trainer):
    // No certificate is required, no formal qualification is required, no minimum experience.
    // Trainers can register and complete their profiles without uploading certificates.

    return null;
  }

  String? validateRegistrationForm({
    required String name,
    required String email,
    required String phoneNumber,
    required String password,
    required String confirmPassword,
  }) {
    return validateRegistrationFormStatic(
      name: name,
      email: email,
      phoneNumber: phoneNumber,
      password: password,
      confirmPassword: confirmPassword,
    );
  }

  String? validateCategorySelection({
    required TrainerCategory category,
    required double experienceYears,
    bool hasConfirmedCertificate = false,
  }) {
    return validateCategorySelectionStatic(
      category: category,
      experienceYears: experienceYears,
      hasConfirmedCertificate: hasConfirmedCertificate,
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Trainer Registration
  // ───────────────────────────────────────────────────────────────────────────

  /// Registers a new Trainer account.
  /// Strict security: strictly assigns [UserRole.trainer], sets verification status to PENDING.
  Future<bool> registerTrainer({
    required String name,
    required String email,
    required String phoneNumber,
    required String password,
    required String confirmPassword,
    required TrainerCategory category,
    double experienceYears = 0.0,
    int? age,
    bool hasConfirmedCertificate = false,
    Gender? gender,
    TrainsGenderPreference? trainsGenderPreference,
    List<String>? specialties,
    List<String>? workingDays,
    String? workingHours,
    String? bio,
    String? serviceArea,
    int? hourlyRate,
    File? selfieFile,
    String? photoUrl,
  }) async {
    _clearError();

    final formError = validateRegistrationForm(
      name: name,
      email: email,
      phoneNumber: phoneNumber,
      password: password,
      confirmPassword: confirmPassword,
    );
    if (formError != null) {
      _setError(formError);
      return false;
    }

    final categoryError = validateCategorySelection(
      category: category,
      experienceYears: experienceYears,
      hasConfirmedCertificate: hasConfirmedCertificate,
    );
    if (categoryError != null) {
      _setError(categoryError);
      return false;
    }

    final cleanEmail = Validators.sanitizeEmail(email);
    if (!AuthRateLimiter.instance.tryBegin('signup', cleanEmail)) {
      return false;
    }

    _setLoading(true);
    try {
      await AuthRateLimiter.instance.ensureAllowed('signup', cleanEmail);

      final credential = await _authService.signUpWithEmail(
        name: name,
        email: cleanEmail,
        password: password,
        phoneNumber: phoneNumber,
        requestedRole: UserRole.trainer, // Strict TRAINER role assignment
        gender: gender,
        trainsGenderPreference: trainsGenderPreference,
        trainerCategory: category,
        experienceYears: experienceYears,
        age: age,
        specialties: specialties,
        workingDays: workingDays,
        workingHours: workingHours,
        bio: bio,
        serviceArea: serviceArea,
        hourlyRate: hourlyRate,
        selfieFile: selfieFile,
        photoUrl: photoUrl,
      );

      final uid = credential.user?.uid;
      if (uid != null) {
        _currentTrainerUser = await _authService.getUserModel(uid);
        _currentTrainerProfile = await _authService.getTrainerProfile(uid);
      }

      await AuthRateLimiter.instance.recordSuccess('signup', cleanEmail);
      _setLoading(false);
      return true;
    } on FirebaseAuthException catch (e) {
      if (e.code != 'network-request-failed' && e.code != 'timeout') {
        await AuthRateLimiter.instance.recordAttemptFailure('signup', cleanEmail);
      }
      _setLoading(false);
      _setError(_resolveFirebaseAuthError(e));
      return false;
    } on TrainZException catch (e) {
      if (e is! AuthException || !e.message.startsWith('Too many attempts')) {
        await AuthRateLimiter.instance.recordAttemptFailure('signup', cleanEmail);
      }
      _setLoading(false);
      _setError(e.message);
      return false;
    } on FirebaseException catch (e) {
      if (e.code != 'unavailable' && e.code != 'deadline-exceeded') {
        await AuthRateLimiter.instance.recordAttemptFailure('signup', cleanEmail);
      }
      _setLoading(false);
      if (e.code == 'permission-denied') {
        _setError(
          'Database permission denied. Please publish firestore.rules in Firebase Console.',
        );
      } else {
        _setError(e.message ?? 'Could not save your trainer profile. Please try again.');
      }
      return false;
    } catch (_) {
      _setLoading(false);
      _setError('Connection issue while creating your account. Please check your internet and try again.');
      return false;
    } finally {
      AuthRateLimiter.instance.end('signup', cleanEmail);
    }
  }

  /// Registers / signs up a Trainer using Google OAuth and submits a real-time
  /// hiring request (status: PENDING) to Firestore for Super Admin approval.
  Future<bool> signUpWithGoogle({
    required String name,
    required int age,
    required double experienceYears,
    TrainerCategory category = TrainerCategory.trainer,
    Gender? gender,
    TrainsGenderPreference? trainsGenderPreference,
    List<String>? specialties,
    List<String>? workingDays,
    String? workingHours,
    String? phoneNumber,
    String? bio,
    String? serviceArea,
    int? hourlyRate,
    File? selfieFile,
    String? photoUrl,
  }) async {
    _clearError();
    if (!AuthRateLimiter.instance.tryBegin('google_auth', 'trainer_signup')) {
      return false;
    }

    _setLoading(true);
    try {
      await AuthRateLimiter.instance.ensureAllowed('google_auth', 'trainer_signup');

      final credential = await _authService.signInWithGoogle(
        requestedRole: UserRole.trainer,
      );

      final user = credential?.user;
      if (user == null) {
        _setLoading(false);
        return false; // User cancelled Google picker
      }

      final existingUser = await _authService.getUserModel(user.uid);
      if (existingUser != null && existingUser.role != null && existingUser.role != UserRole.trainer) {
        await _authService.signOut();
        await AuthRateLimiter.instance.recordAttemptFailure('google_auth', 'trainer_signup');
        _setLoading(false);
        _setError(
          existingUser.role == UserRole.client
              ? 'This Google account is already registered as an Athlete/Client. Please log in via the Athlete portal.'
              : 'This Google account cannot be registered as a Trainer.',
        );
        return false;
      }

      final effectiveName =
          name.trim().isNotEmpty ? name.trim() : (user.displayName ?? '');

      await _authService.initializeTrainerHiringRequest(
        uid: user.uid,
        name: effectiveName,
        age: age,
        experienceYears: experienceYears,
        category: category,
        gender: gender,
        trainsGenderPreference: trainsGenderPreference,
        specialties: specialties,
        workingDays: workingDays,
        workingHours: workingHours,
        phoneNumber: phoneNumber,
        bio: bio,
        serviceArea: serviceArea,
        hourlyRate: hourlyRate,
        selfieFile: selfieFile,
        photoUrl: photoUrl,
      );

      _currentTrainerUser = await _authService.getUserModel(user.uid);
      _currentTrainerProfile = await _authService.getTrainerProfile(user.uid);
      if (_currentTrainerProfile != null) {
        TrainerProfileService.instance.populateFromModel(_currentTrainerProfile!);
      }

      await AuthRateLimiter.instance.recordSuccess('google_auth', 'trainer_signup');
      _setLoading(false);
      return true;
    } on FirebaseAuthException catch (e) {
      await AuthRateLimiter.instance.recordAttemptFailure('google_auth', 'trainer_signup');
      _setLoading(false);
      _setError(_resolveFirebaseAuthError(e));
      return false;
    } on FirebaseException catch (e) {
      _setLoading(false);
      if (e.code == 'permission-denied') {
        _setError(
          'Database permission denied. Please publish firestore.rules in Firebase Console.',
        );
      } else {
        _setError('Database error (${e.code}). Please try again.');
      }
      return false;
    } on TrainZException catch (e) {
      if (e is! AuthException || !e.message.startsWith('Too many attempts')) {
        await AuthRateLimiter.instance.recordAttemptFailure('google_auth', 'trainer_signup');
      }
      _setLoading(false);
      _setError(e.message);
      return false;
    } on PlatformException catch (e) {
      _setLoading(false);
      final msg = e.message ?? '';
      if (e.code == 'sign_in_canceled') return false;
      if (msg.contains('ApiException: 10') || msg.contains('DEVELOPER_ERROR')) {
        _setError(
          'Google Sign-In is not configured for this app build (missing SHA-1 / OAuth client in google-services.json).',
        );
      } else {
        _setError('Google sign-up failed (${e.code}). Please try again.');
      }
      return false;
    } catch (_) {
      await AuthRateLimiter.instance.recordAttemptFailure('google_auth', 'trainer_signup');
      _setLoading(false);
      _setError('Google sign-up failed. Please try again.');
      return false;
    } finally {
      AuthRateLimiter.instance.end('google_auth', 'trainer_signup');
    }
  }

  /// Submits Trainer hiring details for a user already authenticated via Google
  /// on the unified Get In flow (without opening a second Google picker).
  Future<bool> submitUnifiedGoogleTrainerProfile({
    required String name,
    required int age,
    required double experienceYears,
    TrainerCategory category = TrainerCategory.trainer,
    Gender? gender,
    TrainsGenderPreference? trainsGenderPreference,
    List<String>? specialties,
    List<String>? workingDays,
    String? workingHours,
    String? phoneNumber,
    String? bio,
    String? serviceArea,
    int? hourlyRate,
    File? selfieFile,
    String? photoUrl,
  }) async {
    _clearError();
    final user = _authService.currentUser;
    if (user == null) {
      _setError('Google session expired. Please tap Get In again.');
      return false;
    }

    _setLoading(true);
    try {
      final effectiveName =
          name.trim().isNotEmpty ? name.trim() : (user.displayName ?? 'Trainer');

      await _authService.initializeTrainerHiringRequest(
        uid: user.uid,
        name: effectiveName,
        age: age,
        experienceYears: experienceYears,
        category: category,
        gender: gender,
        trainsGenderPreference: trainsGenderPreference,
        specialties: specialties,
        workingDays: workingDays,
        workingHours: workingHours,
        phoneNumber: phoneNumber,
        bio: bio,
        serviceArea: serviceArea,
        hourlyRate: hourlyRate,
        selfieFile: selfieFile,
        photoUrl: photoUrl,
      );

      _currentTrainerUser = await _authService.getUserModel(user.uid);
      _currentTrainerProfile = await _authService.getTrainerProfile(user.uid);
      if (_currentTrainerProfile != null) {
        TrainerProfileService.instance.populateFromModel(_currentTrainerProfile!);
      }

      _setLoading(false);
      return true;
    } on FirebaseException catch (e) {
      _setLoading(false);
      _setError(
        e.code == 'permission-denied'
            ? 'Database permission denied. Please publish firestore.rules in Firebase Console.'
            : (e.message ?? 'Could not submit your trainer profile. Please try again.'),
      );
      return false;
    } catch (_) {
      _setLoading(false);
      _setError('Could not submit your trainer application. Please check your internet connection.');
      return false;
    }
  }

  /// Real-time stream of the current trainer's profile/approval status.
  Stream<TrainerProfileModel?> streamTrainerStatus() {
    final uid = _authService.currentUser?.uid;
    if (uid == null) return const Stream.empty();
    return _authService.streamTrainerProfile(uid);
  }

  /// Assigns category and experience for an already-authenticated trainer user.
  Future<bool> assignCategoryForCurrentTrainer({
    required TrainerCategory category,
    double experienceYears = 0.0,
    int? age,
    bool hasConfirmedCertificate = false,
    Gender? gender,
    TrainsGenderPreference? trainsGenderPreference,
    List<String>? specialties,
    List<String>? workingDays,
    String? workingHours,
  }) async {
    _clearError();
    final categoryError = validateCategorySelection(
      category: category,
      experienceYears: experienceYears,
      hasConfirmedCertificate: hasConfirmedCertificate,
    );
    if (categoryError != null) {
      _setError(categoryError);
      return false;
    }

    final uid = _authService.currentUser?.uid;
    if (uid == null) {
      _setError('User session expired. Please log in again.');
      return false;
    }

    _setLoading(true);
    try {
      await _authService.initializeTrainerProfile(
        uid: uid,
        category: category,
        experienceYears: experienceYears,
        gender: gender,
        trainsGenderPreference: trainsGenderPreference,
        specialties: specialties,
        workingDays: workingDays,
        workingHours: workingHours,
      );
      _currentTrainerUser = await _authService.getUserModel(uid);
      _currentTrainerProfile = await _authService.getTrainerProfile(uid);
      if (_currentTrainerProfile != null) {
        TrainerProfileService.instance.populateFromModel(_currentTrainerProfile!);
      }
      _setLoading(false);
      return true;
    } catch (e) {
      _setLoading(false);
      _setError('Failed to save category. Please try again.');
      return false;
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Trainer Login
  // ───────────────────────────────────────────────────────────────────────────

  /// Authenticates trainer and evaluates routing destination based on verification status.
  Future<TrainerAuthNavigationTarget?> loginTrainer({
    required String email,
    required String password,
  }) async {
    _clearError();

    final emailError = Validators.validateEmail(email);
    if (emailError != null) {
      _setError(emailError);
      return null;
    }

    final passError = Validators.validateLoginPassword(password);
    if (passError != null) {
      _setError(passError);
      return null;
    }

    final cleanEmail = Validators.sanitizeEmail(email);
    if (!AuthRateLimiter.instance.tryBegin('login', cleanEmail)) {
      return null;
    }

    _setLoading(true);
    try {
      await AuthRateLimiter.instance.ensureAllowed('login', cleanEmail);

      final credential = await _authService.signInWithEmail(
        email: cleanEmail,
        password: password,
      );

      final user = credential.user;
      if (user == null) {
        await AuthRateLimiter.instance.recordAttemptFailure('login', cleanEmail);
        _setLoading(false);
        _setError('No session returned. Please try logging in again.');
        return null;
      }

      // Evaluate post-auth role, verification & admin approval status
      final target = await _resolvePostAuthNavigation(user);
      if (target != null && target != TrainerAuthNavigationTarget.suspended) {
        await AuthRateLimiter.instance.recordSuccess('login', cleanEmail);
      } else {
        await AuthRateLimiter.instance.recordAttemptFailure('login', cleanEmail);
      }
      _setLoading(false);
      return target;
    } on FirebaseAuthException catch (e) {
      await AuthRateLimiter.instance.recordAttemptFailure('login', cleanEmail);
      _setLoading(false);
      _setError(_resolveFirebaseAuthError(e));
      return null;
    } on TrainZException catch (e) {
      _setLoading(false);
      _setError(e.message);
      return null;
    } on FirebaseException catch (e) {
      _setLoading(false);
      _setError(e.message ?? 'Could not verify your trainer profile. Please try again.');
      return null;
    } catch (_) {
      await AuthRateLimiter.instance.recordAttemptFailure('login', cleanEmail);
      _setLoading(false);
      _setError('Failed to log in. Please check your network connection.');
      return null;
    } finally {
      AuthRateLimiter.instance.end('login', cleanEmail);
    }
  }

  /// Authenticates trainer with Google OAuth and evaluates routing destination.
  Future<TrainerAuthNavigationTarget?> loginTrainerWithGoogle() async {
    _clearError();
    if (!AuthRateLimiter.instance.tryBegin('google_auth', 'trainer_login')) {
      return null;
    }

    _setLoading(true);
    try {
      await AuthRateLimiter.instance.ensureAllowed('google_auth', 'trainer_login');

      final credential = await _authService.signInWithGoogle(
        requestedRole: UserRole.trainer,
      );

      final user = credential?.user;
      if (user == null) {
        _setLoading(false);
        return null; // User cancelled Google picker
      }

      final target = await _resolvePostAuthNavigation(user);
      if (target != null && target != TrainerAuthNavigationTarget.suspended) {
        await AuthRateLimiter.instance.recordSuccess('google_auth', 'trainer_login');
      } else {
        await AuthRateLimiter.instance.recordAttemptFailure('google_auth', 'trainer_login');
      }
      _setLoading(false);
      return target;
    } on FirebaseAuthException catch (e) {
      await AuthRateLimiter.instance.recordAttemptFailure('google_auth', 'trainer_login');
      _setLoading(false);
      _setError(_resolveFirebaseAuthError(e));
      return null;
    } on FirebaseException catch (e) {
      _setLoading(false);
      if (e.code == 'permission-denied') {
        _setError(
          'Database permission denied. Please publish firestore.rules in Firebase Console.',
        );
      } else {
        _setError('Database error (${e.code}). Please try again.');
      }
      return null;
    } on TrainZException catch (e) {
      if (e is! AuthException || !e.message.startsWith('Too many attempts')) {
        await AuthRateLimiter.instance.recordAttemptFailure('google_auth', 'trainer_login');
      }
      _setLoading(false);
      _setError(e.message);
      return null;
    } on PlatformException catch (e) {
      _setLoading(false);
      final msg = e.message ?? '';
      if (e.code == 'sign_in_canceled') return null;
      if (msg.contains('ApiException: 10') || msg.contains('DEVELOPER_ERROR')) {
        _setError(
          'Google Sign-In is not configured for this app build (missing SHA-1 / OAuth client in google-services.json).',
        );
      } else {
        _setError('Google log in failed (${e.code}). Please try again.');
      }
      return null;
    } catch (_) {
      await AuthRateLimiter.instance.recordAttemptFailure('google_auth', 'trainer_login');
      _setLoading(false);
      _setError('Google log in failed. Please check your network connection.');
      return null;
    } finally {
      AuthRateLimiter.instance.end('google_auth', 'trainer_login');
    }
  }

  /// Shared post-auth checks: user document, role boundary, suspension, email verification,
  /// and Super Admin trainer verification status.
  Future<TrainerAuthNavigationTarget?> _resolvePostAuthNavigation(User user) async {
    UserModel? userModel = await _authService.getUserModel(user.uid);
    if (userModel == null || userModel.role == null) {
      userModel = await _authService.ensurePortalProfileForIncompleteAuth(
        user: user,
        targetRole: UserRole.trainer,
      );
    }

    if (userModel == null) {
      await _authService.signOut();
      _setError('User profile not found. Please contact support@trainz.app.');
      return null;
    }

    if (userModel.role != UserRole.trainer) {
      await _authService.signOut();
      if (userModel.role == UserRole.client) {
        _setError(
          'This email is registered as an Athlete/Client account. Please log in through the Athlete portal.',
        );
      } else if (userModel.role == UserRole.admin) {
        _setError('Admin accounts must sign in through the Admin portal.');
      } else {
        _setError('Account role could not be verified. Please contact support@trainz.app.');
      }
      return null;
    }

    if (userModel.status == UserStatus.suspended) {
      await _authService.signOut();
      _setError('Your account is currently suspended. Please contact support@trainz.app.');
      return TrainerAuthNavigationTarget.suspended;
    }

    _currentTrainerUser = userModel;

    final isGoogle = user.providerData.any((p) => p.providerId == 'google.com');
    final isVerified = user.emailVerified || isGoogle || userModel.isEmailVerified;
    if (!isVerified) {
      return TrainerAuthNavigationTarget.verifyEmail;
    }

    final trainerProfile = await _authService.getTrainerProfile(user.uid);
    _currentTrainerProfile = trainerProfile;
    if (trainerProfile != null) {
      TrainerProfileService.instance.populateFromModel(trainerProfile);
    }

    if (trainerProfile == null) {
      return TrainerAuthNavigationTarget.categorySelection;
    }

    switch (trainerProfile.verificationStatus) {
      case TrainerVerificationStatus.draft:
      case TrainerVerificationStatus.pending:
      case TrainerVerificationStatus.changesRequested:
        return TrainerAuthNavigationTarget.pendingApproval;
      case TrainerVerificationStatus.rejected:
        return TrainerAuthNavigationTarget.rejected;
      case TrainerVerificationStatus.suspended:
        return TrainerAuthNavigationTarget.suspended;
      case TrainerVerificationStatus.approved:
        return TrainerAuthNavigationTarget.approved;
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Status Refresher & Email Verification
  // ───────────────────────────────────────────────────────────────────────────

  /// Refreshes current trainer user and profile from Firestore to catch live Admin approvals
  Future<TrainerProfileModel?> refreshTrainerStatus() async {
    final uid = _authService.currentUser?.uid;
    if (uid == null) return null;

    _setLoading(true);
    try {
      final updatedUser = await _authService.getUserModel(uid);
      final updatedProfile = await _authService.getTrainerProfile(uid);

      if (updatedUser != null) _currentTrainerUser = updatedUser;
      if (updatedProfile != null) {
        _currentTrainerProfile = updatedProfile;
        TrainerProfileService.instance.populateFromModel(updatedProfile);
      }

      _setLoading(false);
      return updatedProfile;
    } catch (e) {
      _setLoading(false);
      return null;
    }
  }

  /// Reloads user and checks if email is verified
  Future<bool> checkEmailVerification() async {
    _setLoading(true);
    _clearError();
    try {
      final verified = await _authService.reloadAndCheckEmailVerification();
      if (verified) {
        final uid = _authService.currentUser?.uid;
        if (uid != null) {
          _currentTrainerUser = await _authService.getUserModel(uid);
        } else if (_currentTrainerUser != null) {
          _currentTrainerUser = _currentTrainerUser!.copyWith(isEmailVerified: true);
        }
      }
      _setLoading(false);
      return verified;
    } on TrainZException catch (e) {
      _setLoading(false);
      _setError(e.message);
      return false;
    } catch (e) {
      _setLoading(false);
      return false;
    }
  }

  /// Verifies 6-digit Brevo email OTP and refreshes trainer model
  Future<bool> verifyEmailOtp(String otp) async {
    _clearError();
    final otpError = Validators.validateOtp(otp);
    if (otpError != null) {
      _setError(otpError);
      return false;
    }

    final uid = _authService.currentUser?.uid ?? 'trainer';
    if (!AuthRateLimiter.instance.tryBegin('otp_verify', uid)) {
      return false;
    }

    _setLoading(true);
    try {
      final verified = await _authService.verifyEmailOtp(otp.trim());
      if (verified) {
        final currentUid = _authService.currentUser?.uid;
        if (currentUid != null) {
          _currentTrainerUser = await _authService.getUserModel(currentUid);
        } else if (_currentTrainerUser != null) {
          _currentTrainerUser = _currentTrainerUser!.copyWith(isEmailVerified: true);
        }
      }
      _setLoading(false);
      return verified;
    } on TrainZException catch (e) {
      _setLoading(false);
      _setError(e.message);
      return false;
    } catch (_) {
      _setLoading(false);
      _setError('Could not verify code. Please try again.');
      return false;
    } finally {
      AuthRateLimiter.instance.end('otp_verify', uid);
    }
  }

  /// Dispatches email verification OTP via Brevo
  Future<bool> resendVerificationEmail() async {
    _clearError();
    try {
      await _authService.sendEmailVerification();
      return true;
    } on TrainZException catch (e) {
      _setError(e.message);
      return false;
    } catch (e) {
      _setError('Failed to resend verification email. Please try again later.');
      return false;
    }
  }

  /// Sends password reset email with rate limiting
  Future<bool> sendPasswordReset(String email) async {
    _clearError();
    final emailError = Validators.validateEmail(email);
    if (emailError != null) {
      _setError(emailError);
      return false;
    }

    final cleanEmail = Validators.sanitizeEmail(email);
    if (!AuthRateLimiter.instance.tryBegin('password_reset', cleanEmail)) {
      return false;
    }

    _setLoading(true);
    try {
      await AuthRateLimiter.instance.ensureAllowed('password_reset', cleanEmail);
      await _authService.sendPasswordResetEmail(cleanEmail);
      await AuthRateLimiter.instance.recordAttemptFailure('password_reset', cleanEmail);
      _setLoading(false);
      return true;
    } on TrainZException catch (e) {
      _setLoading(false);
      _setError(e.message);
      return false;
    } on FirebaseAuthException catch (e) {
      await AuthRateLimiter.instance.recordAttemptFailure('password_reset', cleanEmail);
      _setLoading(false);
      _setError(_resolveFirebaseAuthError(e));
      return false;
    } catch (e) {
      _setLoading(false);
      _setError('Failed to send password reset email. Please try again.');
      return false;
    } finally {
      AuthRateLimiter.instance.end('password_reset', cleanEmail);
    }
  }

  /// Sign out
  Future<void> signOut() async {
    await _authService.signOut();
    _currentTrainerUser = null;
    _currentTrainerProfile = null;
    _clearError();
    notifyListeners();
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Internal Helpers
  // ───────────────────────────────────────────────────────────────────────────

  void _setLoading(bool value) {
    _isLoading = value;
    notifyListeners();
  }

  void _setError(String msg) {
    _errorMessage = msg;
    notifyListeners();
  }

  void _clearError() {
    _errorMessage = null;
  }

  String _resolveFirebaseAuthError(FirebaseAuthException e) {
    switch (e.code) {
      case 'email-already-in-use':
        return 'An account already exists with this email address. Please log in.';
      case 'invalid-email':
        return 'The email address format is invalid.';
      case 'weak-password':
        return 'The password is too weak. Please use at least 6 characters.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'Invalid email or password. Please verify and try again.';
      case 'user-disabled':
        return 'This account has been disabled. Please contact support@trainz.app.';
      case 'too-many-requests':
        return 'Too many attempts. Please try again in a few minutes.';
      case 'network-request-failed':
        return 'Network error. Please check your internet connection.';
      default:
        return e.message ?? 'Authentication failed. Please try again.';
    }
  }
}
