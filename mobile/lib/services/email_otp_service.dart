import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../core/config/app_env.dart';
import '../core/errors/app_exceptions.dart';

/// Result returned when requesting an email OTP from the `trainz-otp` backend.
class EmailOtpSendResult {
  final bool alreadyVerified;
  final int resendCooldownSeconds;
  final int expiresInSeconds;
  final String message;

  const EmailOtpSendResult({
    this.alreadyVerified = false,
    this.resendCooldownSeconds = 60,
    this.expiresInSeconds = 300,
    this.message = 'Verification code sent successfully.',
  });
}

/// Result returned when verifying a 6-digit OTP via `trainz-otp`.
class EmailOtpVerifyResult {
  final String customToken;
  final String uid;
  final String email;
  final bool isNewUser;
  final bool emailVerified;

  const EmailOtpVerifyResult({
    required this.customToken,
    required this.uid,
    required this.email,
    required this.isNewUser,
    required this.emailVerified,
  });
}

/// Exception carrying an optional server cooldown/retry duration.
class EmailOtpException extends AuthException {
  final int? retryAfterSeconds;
  final int? remainingAttempts;

  const EmailOtpException(
    super.message, {
    super.code,
    this.retryAfterSeconds,
    this.remainingAttempts,
  });
}

/// REST client for the `trainz-otp` Vercel serverless backend (Brevo + Firebase).
///
/// Uses Dart's built-in `HttpClient` so zero extra packages are required.
/// The backend URL is configured via `OTP_API_BASE_URL` in `mobile/.env` or
/// `--dart-define=OTP_API_BASE_URL=https://<your-app>.vercel.app`.
class EmailOtpService {
  EmailOtpService._();
  static final EmailOtpService instance = EmailOtpService._();

  static const Duration _requestTimeout = Duration(seconds: 20);

  String? _overrideBaseUrl;

  /// Optional runtime override (useful for testing or flavor config).
  void configureBaseUrl(String? baseUrl) {
    final cleaned = baseUrl?.trim().replaceAll(RegExp(r'/+$'), '');
    _overrideBaseUrl = (cleaned == null || cleaned.isEmpty) ? null : cleaned;
  }

  Future<String> _resolveBaseUrl() async {
    final url = _overrideBaseUrl ?? await AppEnv.otpApiBaseUrl;
    if (url.isEmpty) {
      throw const EmailOtpException(
        'OTP backend URL is not configured. Set OTP_API_BASE_URL in mobile/.env or via --dart-define.',
        code: 'missing_base_url',
      );
    }
    return url;
  }

  Future<String> _getAppCheckToken() async {
    try {
      final token = await FirebaseAppCheck.instance
          .getToken(false)
          .timeout(const Duration(seconds: 10));
      final cleaned = token?.trim() ?? '';
      if (cleaned.isEmpty) {
        throw const EmailOtpException(
          'Unable to verify this app instance. Please update the app and try again.',
          code: 'app_check_missing',
        );
      }
      return cleaned;
    } on EmailOtpException {
      rethrow;
    } catch (_) {
      throw const EmailOtpException(
        'App verification failed. Please check your connection and try again.',
        code: 'app_check_error',
      );
    }
  }

  Future<Map<String, dynamic>> _postJson(
    String path,
    Map<String, dynamic> body,
  ) async {
    final baseUrl = await _resolveBaseUrl();
    final appCheckToken = await _getAppCheckToken();
    final uri = Uri.parse('$baseUrl$path');
    final client = HttpClient()..connectionTimeout = _requestTimeout;

    try {
      final request = await client.postUrl(uri).timeout(_requestTimeout);
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set('X-Firebase-AppCheck', appCheckToken);
      request.add(utf8.encode(jsonEncode(body)));

      final response = await request.close().timeout(_requestTimeout);
      final raw = await response.transform(utf8.decoder).join();

      Map<String, dynamic> parsed = <String, dynamic>{};
      if (raw.trim().isNotEmpty) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic>) {
            parsed = decoded;
          }
        } catch (_) {
          // Non-JSON response fallback handled below
        }
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        final message = (parsed['error'] as String?)?.trim();
        throw EmailOtpException(
          (message != null && message.isNotEmpty)
              ? message
              : 'Request failed (${response.statusCode}). Please try again.',
          code: parsed['code'] as String?,
          retryAfterSeconds: (parsed['retryAfterSeconds'] as num?)?.toInt(),
          remainingAttempts: (parsed['remainingAttempts'] as num?)?.toInt(),
        );
      }

      return parsed;
    } on EmailOtpException {
      rethrow;
    } on SocketException {
      throw const EmailOtpException(
        'Network error. Please check your internet connection and try again.',
        code: 'network_error',
      );
    } on TimeoutException {
      throw const EmailOtpException(
        'Request timed out. Please try again.',
        code: 'timeout',
      );
    } on FormatException {
      throw const EmailOtpException(
        'Invalid OTP backend URL configuration.',
        code: 'invalid_base_url',
      );
    } catch (e) {
      throw EmailOtpException(
        'Unable to reach verification service: $e',
        code: 'unknown',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Sends a 6-digit OTP to [email] for `signup`, `login`, `verify`, or `auto`.
  Future<EmailOtpSendResult> sendOtp({
    required String email,
    String purpose = 'auto',
    String? name,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) {
      throw const EmailOtpException(
        'Please enter a valid email address.',
        code: 'invalid_email',
      );
    }

    final data = await _postJson('/api/send-otp', {
      'email': cleanEmail,
      'purpose': purpose,
      if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
    });

    return EmailOtpSendResult(
      alreadyVerified: data['alreadyVerified'] == true,
      resendCooldownSeconds:
          (data['resendCooldownSeconds'] as num?)?.toInt() ?? 60,
      expiresInSeconds: (data['expiresInSeconds'] as num?)?.toInt() ?? 300,
      message:
          (data['message'] as String?) ?? 'Verification code sent successfully.',
    );
  }

  /// Verifies a 6-digit OTP for [email] and returns the Firebase custom token payload.
  Future<EmailOtpVerifyResult> verifyOtp({
    required String email,
    required String otp,
    String purpose = 'auto',
    String? name,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final cleanOtp = otp.trim();
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) {
      throw const EmailOtpException(
        'Please enter a valid email address.',
        code: 'invalid_email',
      );
    }
    if (!RegExp(r'^\d{6}$').hasMatch(cleanOtp)) {
      throw const EmailOtpException(
        'Please enter a valid 6-digit verification code.',
        code: 'invalid_otp',
      );
    }

    final data = await _postJson('/api/verify-otp', {
      'email': cleanEmail,
      'otp': cleanOtp,
      'purpose': purpose,
      if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
    });

    final customToken = (data['customToken'] as String?)?.trim() ?? '';
    final uid = (data['uid'] as String?)?.trim() ?? '';
    if (customToken.isEmpty || uid.isEmpty) {
      throw const EmailOtpException(
        'Invalid response from verification server. Please try again.',
        code: 'invalid_response',
      );
    }

    return EmailOtpVerifyResult(
      customToken: customToken,
      uid: uid,
      email: (data['email'] as String?)?.trim() ?? cleanEmail,
      isNewUser: data['isNewUser'] == true,
      emailVerified: data['emailVerified'] != false,
    );
  }

  /// Sends a 6-digit OTP to the currently signed-in user's email address.
  Future<EmailOtpSendResult> sendVerificationOtp() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || (user.email ?? '').trim().isEmpty) {
      throw const AuthException('No authenticated user session found.');
    }
    return sendOtp(
      email: user.email!,
      purpose: 'verify',
      name: user.displayName,
    );
  }

  /// Verifies the 6-digit OTP for the currently signed-in user and refreshes
  /// their Firebase Auth session using the issued custom token.
  Future<EmailOtpVerifyResult> verifyVerificationOtp(String otp) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || (user.email ?? '').trim().isEmpty) {
      throw const AuthException('No authenticated user session found.');
    }

    final result = await verifyOtp(
      email: user.email!,
      otp: otp,
      purpose: 'verify',
      name: user.displayName,
    );

    // Refresh Firebase session with custom token so emailVerified claim &
    // persistent login stay in sync across app restarts.
    await FirebaseAuth.instance.signInWithCustomToken(result.customToken);
    await FirebaseAuth.instance.currentUser?.reload().catchError((_) {});
    return result;
  }
}
