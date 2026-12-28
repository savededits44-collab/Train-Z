import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/errors/app_exceptions.dart';
import '../../../core/security/auth_rate_limiter.dart';
import '../../../core/utils/validators.dart';
import '../../../services/auth_service.dart';
import '../../../services/client_address_service.dart';
import '../../../services/firestore_service.dart';
import '../../../shared/models/client_profile_model.dart';
import '../../../shared/models/user_model.dart';

enum ClientAuthNavigationTarget {
  verifyEmail,
  profileCompletion,
  workoutLocation,
  clientHome,
}

/// Dedicated authentication controller for TRAIN Z Client user flows.
class ClientAuthController extends ChangeNotifier {
  final AuthService _authService = AuthService();
  final FirestoreService _firestoreService = FirestoreService();

  bool _isLoading = false;
  String? _errorMessage;
  UserModel? _currentClient;

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  UserModel? get currentClient => _currentClient;
  bool get isAuthenticated => _authService.currentUser != null;
  bool get isEmailVerified => _authService.isEmailVerified;

  // ───────────────────────────────────────────────────────────────────────────
  // Client Registration
  // ───────────────────────────────────────────────────────────────────────────

  /// Registers a new Client account with full validation and Firestore synchronization.
  /// Enforces that role is strictly [UserRole.client].
  Future<bool> registerClient({
    required String name,
    required String email,
    required String phoneNumber,
    required String password,
    required String confirmPassword,
    required Gender? gender,
    String? preferredWorkoutTime,
  }) async {
    _clearError();

    // 1. Validate Form Fields
    final nameError = Validators.validateName(name);
    if (nameError != null) {
      _setError(nameError);
      return false;
    }

    final emailError = Validators.validateEmail(email);
    if (emailError != null) {
      _setError(emailError);
      return false;
    }

    final phoneError = Validators.validatePhone(phoneNumber);
    if (phoneError != null) {
      _setError(phoneError);
      return false;
    }

    final passError = Validators.validatePassword(password);
    if (passError != null) {
      _setError(passError);
      return false;
    }

    final confirmError = Validators.validateConfirmPassword(password, confirmPassword);
    if (confirmError != null) {
      _setError(confirmError);
      return false;
    }

    if (gender == null) {
      _setError('Please select your gender to complete registration.');
      return false;
    }

    final cleanWorkoutTime = preferredWorkoutTime?.trim();
    if (cleanWorkoutTime == null || cleanWorkoutTime.isEmpty) {
      _setError('Please select your preferred workout time.');
      return false;
    }

    final cleanEmail = Validators.sanitizeEmail(email);
    if (!AuthRateLimiter.instance.tryBegin('signup', cleanEmail)) {
      return false;
    }

    // 2. Check Rate Limit & Perform Firebase Registration
    _setLoading(true);
    try {
      await AuthRateLimiter.instance.ensureAllowed('signup', cleanEmail);

      final credential = await _authService.signUpWithEmail(
        name: name,
        email: cleanEmail,
        password: password,
        phoneNumber: phoneNumber,
        requestedRole: UserRole.client, // Strict CLIENT role assignment
        gender: gender,
        preferredWorkoutTime: cleanWorkoutTime,
      );

      final uid = credential.user?.uid;
      if (uid != null) {
        _currentClient = await _authService.getUserModel(uid);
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
      _setError(
        (e.code == 'unavailable' || e.code == 'deadline-exceeded')
            ? 'Connection timed out while creating your account. Please check your internet and try again.'
            : (e.message ?? 'Could not save your profile. Please try again.'),
      );
      return false;
    } catch (_) {
      _setLoading(false);
      _setError('Connection issue while creating your account. Please check your internet and try again.');
      return false;
    } finally {
      AuthRateLimiter.instance.end('signup', cleanEmail);
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Client Login
  // ───────────────────────────────────────────────────────────────────────────

  /// Authenticates client and evaluates routing destination
  Future<ClientAuthNavigationTarget?> loginClient({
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

      // Fetch user profile from Firestore (repairing only if incomplete/orphaned without role)
      UserModel? userModel = await _authService.getUserModel(user.uid);
      if (userModel == null || userModel.role == null) {
        userModel = await _authService.ensurePortalProfileForIncompleteAuth(
          user: user,
          targetRole: UserRole.client,
        );
      }

      if (userModel == null) {
        await _authService.signOut();
        _setLoading(false);
        _setError('User profile not found. Please contact support@trainz.app.');
        return null;
      }

      // Strict role boundary check: Only CLIENT accounts may log in here
      if (userModel.role != UserRole.client) {
        await _authService.signOut();
        await AuthRateLimiter.instance.recordAttemptFailure('login', cleanEmail);
        _setLoading(false);
        if (userModel.role == UserRole.trainer) {
          _setError(
            'This email is registered as a Trainer account. Please log in through the Trainer portal.',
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
        _setLoading(false);
        _setError('Your account is currently suspended. Please contact support@trainz.app.');
        return null;
      }

      await AuthRateLimiter.instance.recordSuccess('login', cleanEmail);
      _currentClient = userModel;

      // Routing evaluation: require email verification (Firebase Auth, Google, or Brevo OTP)
      final isGoogle = user.providerData.any((p) => p.providerId == 'google.com');
      final isVerified = user.emailVerified || isGoogle || userModel.isEmailVerified;

      if (!isVerified) {
        _setLoading(false);
        return ClientAuthNavigationTarget.verifyEmail;
      }

      // Verify all required client details exist (name, age, gender, workout time)
      final clientProfile = await _firestoreService.getClientProfile(user.uid);
      final hasAllDetails = ClientProfileModel.hasRequiredDetails(
        user: userModel,
        profile: clientProfile,
      );

      if (!hasAllDetails) {
        _setLoading(false);
        return ClientAuthNavigationTarget.profileCompletion;
      }

      final defaultAddress = await ClientAddressService.instance
          .getDefaultAddress(user.uid)
          .catchError((_) => null);
      _setLoading(false);

      if (defaultAddress == null) {
        return ClientAuthNavigationTarget.workoutLocation;
      }

      return ClientAuthNavigationTarget.clientHome;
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
      _setError(e.message ?? 'Could not verify your account profile. Please try again.');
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

  /// Sign in / Continue with Google for Clients (OAuth)
  Future<ClientAuthNavigationTarget?> loginClientWithGoogle({
    Gender? preselectedGender,
    String? preselectedWorkoutTime,
  }) async {
    _clearError();
    if (!AuthRateLimiter.instance.tryBegin('google_auth', 'client_portal')) {
      return null;
    }

    _setLoading(true);
    try {
      await AuthRateLimiter.instance.ensureAllowed('google_auth', 'client_portal');

      final credential = await _authService.signInWithGoogle(requestedRole: UserRole.client);
      if (credential == null) {
        _setLoading(false);
        return null; // User cancelled
      }

      final user = credential.user;
      if (user == null) {
        await AuthRateLimiter.instance.recordAttemptFailure('google_auth', 'client_portal');
        _setLoading(false);
        _setError('No session returned. Please try again.');
        return null;
      }

      var userModel = await _authService.getUserModel(user.uid);
      if (userModel == null) {
        await _authService.signOut();
        _setLoading(false);
        _setError('User profile could not be loaded.');
        return null;
      }

      // Strict role boundary enforcement for Google OAuth too
      if (userModel.role != UserRole.client) {
        await _authService.signOut();
        await AuthRateLimiter.instance.recordAttemptFailure('google_auth', 'client_portal');
        _setLoading(false);
        _setError(
          userModel.role == UserRole.trainer
              ? 'This Google account is registered as a Trainer. Please log in through the Trainer portal.'
              : 'This Google account cannot sign in through the Athlete/Client portal.',
        );
        return null;
      }

      if (userModel.status == UserStatus.suspended) {
        await _authService.signOut();
        _setLoading(false);
        _setError('Your account is currently suspended. Please contact support@trainz.app.');
        return null;
      }

      await AuthRateLimiter.instance.recordSuccess('google_auth', 'client_portal');

      // Verify all required client details exist (name, age, gender, workout time)
      var clientProfile = await _firestoreService.getClientProfile(user.uid);
      final missingGender =
          userModel.gender == null ? preselectedGender : null;
      final existingTime = (clientProfile?.preferredWorkoutTime ?? '').trim();
      final missingTime = existingTime.isEmpty &&
              (preselectedWorkoutTime?.trim().isNotEmpty ?? false)
          ? preselectedWorkoutTime!.trim()
          : null;

      if (missingGender != null || missingTime != null) {
        await _firestoreService.saveClientPreselectedPreferences(
          uid: user.uid,
          gender: missingGender,
          preferredWorkoutTime: missingTime,
        );
        userModel = (await _authService.getUserModel(user.uid)) ?? userModel;
        clientProfile = await _firestoreService.getClientProfile(user.uid);
      }

      _currentClient = userModel;
      final hasAllDetails = ClientProfileModel.hasRequiredDetails(
        user: userModel,
        profile: clientProfile,
      );

      if (!hasAllDetails) {
        _setLoading(false);
        return ClientAuthNavigationTarget.profileCompletion;
      }

      final defaultAddress = await ClientAddressService.instance
          .getDefaultAddress(user.uid)
          .catchError((_) => null);
      _setLoading(false);

      if (defaultAddress == null) {
        return ClientAuthNavigationTarget.workoutLocation;
      }
      return ClientAuthNavigationTarget.clientHome;
    } on FirebaseAuthException catch (e) {
      await AuthRateLimiter.instance.recordAttemptFailure('google_auth', 'client_portal');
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
        await AuthRateLimiter.instance.recordAttemptFailure('google_auth', 'client_portal');
      }
      _setLoading(false);
      _setError(e.message);
      return null;
    } on PlatformException catch (e) {
      _setLoading(false);
      final msg = e.message ?? '';
      if (e.code == 'sign_in_canceled') {
        return null;
      }
      if (msg.contains('ApiException: 10') || msg.contains('DEVELOPER_ERROR')) {
        _setError(
          'Google Sign-In is not configured for this app build (missing SHA-1 / OAuth client in google-services.json).',
        );
      } else if (e.code == 'network_error' || msg.contains('ApiException: 7')) {
        _setError('Network error during Google Sign-In. Please check your internet connection.');
      } else {
        _setError('Google sign-in failed (${e.code}). Please try again.');
      }
      return null;
    } catch (e) {
      await AuthRateLimiter.instance.recordAttemptFailure('google_auth', 'client_portal');
      _setLoading(false);
      debugPrint('ClientAuthController.loginClientWithGoogle error: $e');
      _setError('Google sign-in failed. Please try again.');
      return null;
    } finally {
      AuthRateLimiter.instance.end('google_auth', 'client_portal');
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Email Verification
  // ───────────────────────────────────────────────────────────────────────────

  /// Reloads user and checks if email is verified
  Future<bool> checkEmailVerification() async {
    _setLoading(true);
    _clearError();
    try {
      final verified = await _authService.reloadAndCheckEmailVerification();
      if (verified) {
        final uid = _authService.currentUser?.uid;
        if (uid != null) {
          _currentClient = await _authService.getUserModel(uid);
        } else if (_currentClient != null) {
          _currentClient = _currentClient!.copyWith(isEmailVerified: true);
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

  /// Verifies 6-digit Brevo email OTP and refreshes client model
  Future<bool> verifyEmailOtp(String otp) async {
    _clearError();
    final otpError = Validators.validateOtp(otp);
    if (otpError != null) {
      _setError(otpError);
      return false;
    }

    final uid = _authService.currentUser?.uid ?? 'client';
    if (!AuthRateLimiter.instance.tryBegin('otp_verify', uid)) {
      return false;
    }

    _setLoading(true);
    try {
      final verified = await _authService.verifyEmailOtp(otp.trim());
      if (verified) {
        final currentUid = _authService.currentUser?.uid;
        if (currentUid != null) {
          _currentClient = await _authService.getUserModel(currentUid);
        } else if (_currentClient != null) {
          _currentClient = _currentClient!.copyWith(isEmailVerified: true);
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
      _setError('Could not send verification email. Please try again in a few moments.');
      return false;
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Password Reset
  // ───────────────────────────────────────────────────────────────────────────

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
      _setError('Unable to send password recovery email. Please try again.');
      return false;
    } finally {
      AuthRateLimiter.instance.end('password_reset', cleanEmail);
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Sign Out
  // ───────────────────────────────────────────────────────────────────────────

  Future<void> signOut() async {
    await _authService.signOut();
    _currentClient = null;
    notifyListeners();
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Internal Helpers
  // ───────────────────────────────────────────────────────────────────────────

  void _setLoading(bool val) {
    _isLoading = val;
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
        return 'The email address is improperly formatted.';
      case 'operation-not-allowed':
        return 'Email/password authentication is not enabled.';
      case 'weak-password':
        return 'The password chosen is too weak. Please choose a stronger password.';
      case 'user-disabled':
        return 'This account has been disabled. Please contact support.';
      case 'user-not-found':
        return 'No registered account found with this email.';
      case 'wrong-password':
      case 'invalid-credential':
        return 'Incorrect password or credentials. Please try again.';
      case 'too-many-requests':
        return 'Too many failed attempts. Please wait a moment and try again.';
      case 'network-request-failed':
      case 'timeout':
      case 'unavailable':
        return 'Connection interrupted. Please check your internet and try again.';
      default:
        return e.message ?? 'Authentication failed (${e.code}).';
    }
  }
}

