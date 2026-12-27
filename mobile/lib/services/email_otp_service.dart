import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../core/errors/app_exceptions.dart';

/// Result returned when requesting an email verification OTP.
class EmailOtpSendResult {
  final bool alreadyVerified;
  final int resendCooldownSeconds;
  final int expiresInSeconds;

  const EmailOtpSendResult({
    this.alreadyVerified = false,
    this.resendCooldownSeconds = 60,
    this.expiresInSeconds = 600,
  });
}

/// Step 1.5: Cloud-Functions-backed email verification OTP service.
///
/// All OTP generation, hashing, expiry checks, attempt limits, and SMTP
/// dispatch run strictly inside Cloud Functions using Firebase Secret Manager.
/// The app never reads or writes `email_otps` and never bundles SMTP secrets.
class EmailOtpService {
  EmailOtpService._();
  static final EmailOtpService instance = EmailOtpService._();

  FirebaseFunctions get _functions => FirebaseFunctions.instance;

  /// Requests a 6-digit OTP to be sent to the signed-in user's email by Cloud Functions.
  Future<EmailOtpSendResult> sendVerificationOtp() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw const AuthException('No authenticated user session found.');
    }

    try {
      final callable = _functions.httpsCallable('sendEmailVerificationOtp');
      final response = await callable.call<Map<String, dynamic>>();
      final data = Map<String, dynamic>.from(response.data);
      return EmailOtpSendResult(
        alreadyVerified: data['alreadyVerified'] == true,
        resendCooldownSeconds:
            (data['resendCooldownSeconds'] as num?)?.toInt() ?? 60,
        expiresInSeconds: (data['expiresInSeconds'] as num?)?.toInt() ?? 600,
      );
    } on FirebaseFunctionsException catch (e) {
      throw AuthException(
        e.message ?? 'Unable to send verification code. Please try again.',
      );
    } catch (e) {
      throw AuthException('Unable to send verification code: $e');
    }
  }

  /// Verifies the 6-digit OTP via Cloud Functions (`verifyEmailVerificationOtp`).
  Future<void> verifyVerificationOtp(String otp) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw const AuthException('No authenticated user session found.');
    }

    final cleanOtp = otp.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(cleanOtp)) {
      throw const AuthException('Please enter a valid 6-digit verification code.');
    }

    try {
      final callable = _functions.httpsCallable('verifyEmailVerificationOtp');
      await callable.call<Map<String, dynamic>>({'otp': cleanOtp});
      await user.reload().catchError((_) {});
    } on FirebaseFunctionsException catch (e) {
      throw AuthException(
        e.message ?? 'Invalid or expired verification code. Please try again.',
      );
    } catch (e) {
      throw AuthException('Unable to verify code: $e');
    }
  }
}
