import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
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

/// Client service for dispatching and verifying Brevo SMTP email OTPs
/// through trusted Firebase Cloud Functions.
///
/// The Brevo SMTP key never leaves the backend server.
class EmailOtpService {
  EmailOtpService._();
  static final EmailOtpService instance = EmailOtpService._();

  static const String _overrideBaseUrl = String.fromEnvironment(
    'FUNCTIONS_BASE_URL',
    defaultValue: '',
  );
  static const String _region = String.fromEnvironment(
    'FUNCTIONS_REGION',
    defaultValue: 'us-central1',
  );

  Uri _endpoint(String functionName) {
    if (_overrideBaseUrl.isNotEmpty) {
      final base = _overrideBaseUrl.endsWith('/')
          ? _overrideBaseUrl.substring(0, _overrideBaseUrl.length - 1)
          : _overrideBaseUrl;
      return Uri.parse('$base/$functionName');
    }
    final projectId = Firebase.app().options.projectId;
    return Uri.parse('https://$_region-$projectId.cloudfunctions.net/$functionName');
  }

  Future<Map<String, dynamic>> _postAuthenticated(
    String functionName,
    Map<String, dynamic> body,
  ) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw const AuthException('No authenticated user session found.');
    }

    final idToken = await user.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw const AuthException('Unable to obtain authentication token. Please log in again.');
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.postUrl(_endpoint(functionName));
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json; charset=utf-8');
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $idToken');
      req.add(utf8.encode(jsonEncode(body)));

      final res = await req.close().timeout(const Duration(seconds: 20));
      final rawBody = await res.transform(utf8.decoder).join();

      Map<String, dynamic> json = {};
      if (rawBody.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawBody);
          if (decoded is Map<String, dynamic>) {
            json = decoded;
          }
        } catch (_) {}
      }

      if (res.statusCode >= 200 && res.statusCode < 300) {
        return json;
      }

      final errorMsg = json['error'] as String?;
      if (res.statusCode == 429) {
        throw AuthException(
          errorMsg ?? 'Too many requests. Please wait before trying again.',
        );
      }
      if (res.statusCode == 401) {
        throw AuthException(
          errorMsg ?? 'Your session expired. Please sign in again.',
        );
      }
      throw AuthException(
        errorMsg ?? 'Verification request failed (${res.statusCode}). Please try again.',
      );
    } on SocketException {
      throw const AuthException(
        'Network connection unavailable. Please check your internet connection.',
      );
    } on TimeoutException {
      throw const AuthException(
        'Verification service timed out. Please try again.',
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Sends a 6-digit OTP to the current authenticated user's email via Brevo SMTP.
  Future<EmailOtpSendResult> sendVerificationOtp() async {
    final json = await _postAuthenticated('sendEmailVerificationOtp', const {});
    return EmailOtpSendResult(
      alreadyVerified: json['alreadyVerified'] == true,
      resendCooldownSeconds: (json['resendCooldownSeconds'] as num?)?.toInt() ?? 60,
      expiresInSeconds: (json['expiresInSeconds'] as num?)?.toInt() ?? 600,
    );
  }

  /// Verifies the 6-digit OTP on the backend and marks the Firebase Auth user as verified.
  Future<void> verifyVerificationOtp(String otp) async {
    final cleanOtp = otp.trim();
    final json = await _postAuthenticated('verifyEmailVerificationOtp', {'otp': cleanOtp});
    if (json['verified'] != true && json['success'] != true) {
      throw const AuthException('Could not verify code. Please try again.');
    }
  }
}
