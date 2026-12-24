import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../core/config/app_env.dart';
import '../core/constants/firestore_collections.dart';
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

/// Direct Brevo SMTP OTP service (no backend Cloud Functions required).
///
/// Reads Brevo SMTP credentials from `mobile/.env` via [AppEnv], sends a
/// cryptographically random 6-digit OTP over STARTTLS/TLS SMTP, stores only
/// a salted HMAC-SHA256 hash in Firestore (`email_otps/{uid}`), and marks
/// `users/{uid}.isEmailVerified = true` upon verification.
class EmailOtpService {
  EmailOtpService._();
  static final EmailOtpService instance = EmailOtpService._();

  static const int _otpExpiryMs = 10 * 60 * 1000; // 10 minutes
  static const int _resendCooldownMs = 60 * 1000; // 60 seconds
  static const int _maxSendsPerHour = 5;
  static const int _maxVerifyAttempts = 5;
  static const String _emailOtpsCollection = 'email_otps';

  final Random _random = Random.secure();

  String _generateOtp() {
    final code = 100000 + _random.nextInt(900000);
    return code.toString();
  }

  String _generateSalt() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  String _hashOtp({
    required String secret,
    required String uid,
    required String salt,
    required String otp,
  }) {
    final hmac = Hmac(sha256, utf8.encode(secret));
    return hmac.convert(utf8.encode('$uid:$salt:$otp')).toString();
  }

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length || a.isEmpty) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  String _escapeHtml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;');
  }

  /// Sends a 6-digit OTP to the current authenticated user's email via Brevo SMTP.
  Future<EmailOtpSendResult> sendVerificationOtp() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw const AuthException('No authenticated user session found.');
    }

    final email = (user.email ?? '').trim().toLowerCase();
    if (email.isEmpty) {
      throw const AuthException('No email address associated with this account.');
    }

    final firestore = FirebaseFirestore.instance;
    final userSnap = await firestore
        .collection(FirestoreCollections.users)
        .doc(user.uid)
        .get();
    final isAlreadyVerified =
        user.emailVerified || (userSnap.data()?['isEmailVerified'] == true);
    if (isAlreadyVerified) {
      return const EmailOtpSendResult(alreadyVerified: true);
    }

    // Load Brevo SMTP configuration from mobile/.env
    final smtpHost = await AppEnv.brevoSmtpHost;
    final smtpPort = await AppEnv.brevoSmtpPort;
    final smtpUser = await AppEnv.brevoSmtpUser;
    final smtpKey = await AppEnv.brevoSmtpKey;
    final fromEmailRaw = await AppEnv.brevoFromEmail;
    final fromName = await AppEnv.brevoFromName;
    final hmacSecretRaw = await AppEnv.otpHmacSecret;

    if (smtpUser.isEmpty ||
        smtpKey.isEmpty ||
        smtpUser.startsWith('<') ||
        smtpKey.startsWith('<')) {
      throw const AuthException(
        'Brevo SMTP credentials are not configured in mobile/.env.',
      );
    }

    final fromEmail = (fromEmailRaw.isNotEmpty && !fromEmailRaw.startsWith('<'))
        ? fromEmailRaw
        : smtpUser;
    final hmacSecret = hmacSecretRaw.isNotEmpty ? hmacSecretRaw : smtpKey;

    final now = DateTime.now().millisecondsSinceEpoch;
    final otpRef = firestore.collection(_emailOtpsCollection).doc(user.uid);
    final existingSnap = await otpRef.get();

    var sendCount = 1;
    var sendWindowStart = now;

    if (existingSnap.exists && existingSnap.data() != null) {
      final prev = existingSnap.data()!;
      final resendAvailableAt = (prev['resendAvailableAtMs'] as num?)?.toInt() ?? 0;
      if (resendAvailableAt > now) {
        final retrySec = ((resendAvailableAt - now) / 1000).ceil();
        throw AuthException(
          'Please wait ${retrySec}s before requesting another verification code.',
        );
      }

      final prevWindowStart = (prev['sendWindowStartMs'] as num?)?.toInt() ?? 0;
      final prevCount = (prev['sendCount'] as num?)?.toInt() ?? 0;
      if (now - prevWindowStart < 60 * 60 * 1000) {
        if (prevCount >= _maxSendsPerHour) {
          throw const AuthException(
            'Hourly verification code limit reached. Please try again in an hour.',
          );
        }
        sendCount = prevCount + 1;
        sendWindowStart = prevWindowStart;
      }
    }

    final otp = _generateOtp();
    final salt = _generateSalt();
    final otpHash = _hashOtp(
      secret: hmacSecret,
      uid: user.uid,
      salt: salt,
      otp: otp,
    );

    await otpRef.set({
      'uid': user.uid,
      'email': email,
      'otpHash': otpHash,
      'salt': salt,
      'attempts': 0,
      'maxAttempts': _maxVerifyAttempts,
      'sendCount': sendCount,
      'sendWindowStartMs': sendWindowStart,
      'expiresAtMs': now + _otpExpiryMs,
      'resendAvailableAtMs': now + _resendCooldownMs,
      'updatedAt': FieldValue.serverTimestamp(),
    });

    final recipientName =
        (user.displayName?.trim().isNotEmpty == true)
            ? user.displayName!.trim()
            : 'Athlete';

    try {
      await _sendViaBrevoSmtp(
        host: smtpHost,
        port: smtpPort,
        username: smtpUser,
        password: smtpKey,
        fromEmail: fromEmail,
        fromName: fromName,
        toEmail: email,
        subject: 'Your Train Z verification code: $otp',
        textBody:
            'Hi $recipientName,\n\n'
            'Your Train Z verification code is $otp.\n'
            'Please enter this code in the app to verify your email address. It expires in 10 minutes.\n\n'
            'If you did not create a Train Z account, you can safely ignore this message.\n\n'
            'Thanks,\n'
            'Train Z Team',
        htmlBody:
            '<!DOCTYPE html><html><body style="font-family:Arial,sans-serif;color:#222;line-height:1.5;">'
            '<div style="max-width:480px;margin:0 auto;padding:24px;border:1px solid #e5e7eb;border-radius:10px;">'
            '<h2 style="margin:0 0 12px;font-size:18px;color:#111;">Verify your email address</h2>'
            '<p style="margin:0 0 16px;font-size:14px;">Hi ${_escapeHtml(recipientName)},</p>'
            '<p style="margin:0 0 16px;font-size:14px;">Use this verification code in the Train Z app to finish verifying your account:</p>'
            '<div style="margin:20px 0;padding:14px 16px;background:#f3f4f6;border-radius:8px;text-align:center;font-size:26px;font-weight:700;letter-spacing:4px;color:#111;">$otp</div>'
            '<p style="margin:0 0 8px;font-size:13px;color:#555;">This code expires in 10 minutes.</p>'
            '<p style="margin:0;font-size:12px;color:#777;">If you did not request this code, you can ignore this email.</p>'
            '</div></body></html>',
      );
    } catch (e) {
      // Roll back cooldown lock on SMTP transport failure so user can retry
      await otpRef.delete().catchError((_) {});
      if (e is AuthException) rethrow;
      throw AuthException('Unable to send verification email via Brevo SMTP: $e');
    }

    return const EmailOtpSendResult(
      alreadyVerified: false,
      resendCooldownSeconds: 60,
      expiresInSeconds: 600,
    );
  }

  /// Verifies the 6-digit OTP against the hashed Firestore record and marks
  /// `users/{uid}.isEmailVerified = true`.
  Future<void> verifyVerificationOtp(String otp) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw const AuthException('No authenticated user session found.');
    }

    final cleanOtp = otp.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(cleanOtp)) {
      throw const AuthException('Please enter a valid 6-digit verification code.');
    }

    final smtpKey = await AppEnv.brevoSmtpKey;
    final hmacSecretRaw = await AppEnv.otpHmacSecret;
    final hmacSecret = hmacSecretRaw.isNotEmpty ? hmacSecretRaw : smtpKey;
    if (hmacSecret.isEmpty) {
      throw const AuthException('OTP verification secret is not configured in mobile/.env.');
    }

    final firestore = FirebaseFirestore.instance;
    final otpRef = firestore.collection(_emailOtpsCollection).doc(user.uid);
    final otpSnap = await otpRef.get();

    if (!otpSnap.exists || otpSnap.data() == null) {
      throw const AuthException(
        'No active verification code found. Please tap Resend OTP.',
      );
    }

    final data = otpSnap.data()!;
    final now = DateTime.now().millisecondsSinceEpoch;
    final expiresAtMs = (data['expiresAtMs'] as num?)?.toInt() ?? 0;
    final attempts = (data['attempts'] as num?)?.toInt() ?? 0;
    final maxAttempts = (data['maxAttempts'] as num?)?.toInt() ?? _maxVerifyAttempts;

    if (expiresAtMs < now) {
      await otpRef.delete().catchError((_) {});
      throw const AuthException(
        'Verification code has expired. Please tap Resend OTP.',
      );
    }

    if (attempts >= maxAttempts) {
      await otpRef.delete().catchError((_) {});
      throw const AuthException(
        'Too many incorrect attempts. Please request a new verification code.',
      );
    }

    final expectedHex = data['otpHash'] as String? ?? '';
    final salt = data['salt'] as String? ?? '';
    final actualHex = _hashOtp(
      secret: hmacSecret,
      uid: user.uid,
      salt: salt,
      otp: cleanOtp,
    );

    if (!_constantTimeEquals(expectedHex, actualHex)) {
      final nextAttempts = attempts + 1;
      if (nextAttempts >= maxAttempts) {
        await otpRef.delete().catchError((_) {});
        throw const AuthException(
          'Too many incorrect attempts. Please request a new verification code.',
        );
      }
      await otpRef.update({
        'attempts': nextAttempts,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      final remaining = maxAttempts - nextAttempts;
      throw AuthException(
        'Invalid verification code. $remaining attempt(s) remaining.',
      );
    }

    // Consume OTP immediately and mark user verified in Firestore
    await otpRef.delete();
    await firestore.collection(FirestoreCollections.users).doc(user.uid).set({
      'isEmailVerified': true,
      'emailVerifiedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Sends an email directly over Brevo SMTP (STARTTLS on port 587 or TLS on 465).
  Future<void> _sendViaBrevoSmtp({
    required String host,
    required int port,
    required String username,
    required String password,
    required String fromEmail,
    required String fromName,
    required String toEmail,
    required String subject,
    required String textBody,
    required String htmlBody,
  }) async {
    Socket? rawSocket;
    SecureSocket? tlsSocket;
    _SmtpLineReader? reader;

    Future<void> sendCmd(Socket s, String cmd) async {
      s.write('$cmd\r\n');
      await s.flush();
    }

    try {
      Socket activeSocket;
      if (port == 465) {
        tlsSocket = await SecureSocket.connect(
          host,
          port,
          timeout: const Duration(seconds: 15),
        );
        activeSocket = tlsSocket;
        reader = _SmtpLineReader(activeSocket);
        await reader.expectCode(220);
        await sendCmd(activeSocket, 'EHLO trainz.app');
        await reader.expectCode(250);
      } else {
        rawSocket = await Socket.connect(
          host,
          port,
          timeout: const Duration(seconds: 15),
        );
        reader = _SmtpLineReader(rawSocket);
        await reader.expectCode(220);
        await sendCmd(rawSocket, 'EHLO trainz.app');
        await reader.expectCode(250);
        await sendCmd(rawSocket, 'STARTTLS');
        await reader.expectCode(220);

        // Pause the raw subscription (never cancel, which tears down the TCP socket)
        reader.pause();
        tlsSocket = await SecureSocket.secure(rawSocket, host: host);
        activeSocket = tlsSocket;
        reader = _SmtpLineReader(activeSocket);
        await sendCmd(activeSocket, 'EHLO trainz.app');
        await reader.expectCode(250);
      }

      // Authenticate using SMTP AUTH LOGIN
      await sendCmd(activeSocket, 'AUTH LOGIN');
      await reader.expectCode(334);
      await sendCmd(activeSocket, base64Encode(utf8.encode(username)));
      await reader.expectCode(334);
      await sendCmd(activeSocket, base64Encode(utf8.encode(password)));
      await reader.expectCode(235);

      await sendCmd(activeSocket, 'MAIL FROM:<$fromEmail>');
      await reader.expectCode(250);
      await sendCmd(activeSocket, 'RCPT TO:<$toEmail>');
      await reader.expectCode(250);
      await sendCmd(activeSocket, 'DATA');
      await reader.expectCode(354);

      final nowUtc = DateTime.now().toUtc();
      final boundary = 'trainz_${nowUtc.millisecondsSinceEpoch}';
      final safeFromName = fromName.replaceAll(RegExp(r'[\r\n"]'), '');
      final safeSubject = subject.replaceAll(RegExp(r'[\r\n]'), '');
      final senderDomain = fromEmail.contains('@')
          ? fromEmail.split('@').last.trim()
          : 'trainz.app';
      final messageId = '<${nowUtc.millisecondsSinceEpoch}.${_generateSalt()}@$senderDomain>';
      final dateHeader = HttpDate.format(nowUtc);

      final mimeMessage = StringBuffer()
        ..write('Date: $dateHeader\r\n')
        ..write('Message-ID: $messageId\r\n')
        ..write('From: "$safeFromName" <$fromEmail>\r\n')
        ..write('Reply-To: <$fromEmail>\r\n')
        ..write('To: <$toEmail>\r\n')
        ..write('Subject: $safeSubject\r\n')
        ..write('MIME-Version: 1.0\r\n')
        ..write('Content-Type: multipart/alternative; boundary="$boundary"\r\n')
        ..write('\r\n')
        ..write('--$boundary\r\n')
        ..write('Content-Type: text/plain; charset=utf-8\r\n')
        ..write('Content-Transfer-Encoding: 8bit\r\n')
        ..write('\r\n')
        ..write('${textBody.replaceAll('\n', '\r\n')}\r\n')
        ..write('--$boundary\r\n')
        ..write('Content-Type: text/html; charset=utf-8\r\n')
        ..write('Content-Transfer-Encoding: 8bit\r\n')
        ..write('\r\n')
        ..write('${htmlBody.replaceAll('\n', '\r\n')}\r\n')
        ..write('--$boundary--\r\n');

      // RFC 5321 dot-stuffing
      final stuffed = mimeMessage.toString().replaceAll('\r\n.', '\r\n..');
      activeSocket.write('$stuffed\r\n.\r\n');
      await activeSocket.flush();
      await reader.expectCode(250);

      await sendCmd(activeSocket, 'QUIT');
    } on SocketException {
      throw const AuthException(
        'Network connection unavailable. Could not reach Brevo SMTP server.',
      );
    } on TimeoutException {
      throw const AuthException(
        'Email server timed out while sending OTP. Please try again.',
      );
    } finally {
      try {
        await reader?.dispose();
      } catch (_) {}
      try {
        await tlsSocket?.close();
      } catch (_) {}
      try {
        await rawSocket?.close();
      } catch (_) {}
    }
  }
}

class _SmtpLineReader {
  final StringBuffer _buffer = StringBuffer();
  final StreamController<String> _lineController = StreamController<String>();
  late final StreamIterator<String> _iter = StreamIterator<String>(_lineController.stream);
  StreamSubscription<List<int>>? _sub;

  _SmtpLineReader(Socket socket) {
    _sub = socket.listen(
      (chunk) {
        _buffer.write(utf8.decode(chunk, allowMalformed: true));
        var content = _buffer.toString();
        var newlineIdx = content.indexOf('\n');
        while (newlineIdx != -1) {
          final line = content.substring(0, newlineIdx).replaceAll('\r', '');
          _lineController.add(line);
          content = content.substring(newlineIdx + 1);
          newlineIdx = content.indexOf('\n');
        }
        _buffer
          ..clear()
          ..write(content);
      },
      onError: (Object err) {
        if (!_lineController.isClosed) _lineController.addError(err);
      },
      onDone: () {
        if (!_lineController.isClosed) _lineController.close();
      },
    );
  }

  void pause() {
    _sub?.pause();
    _sub = null;
  }

  Future<String> expectCode(int expectedCode) async {
    final full = StringBuffer();
    while (await _iter.moveNext().timeout(const Duration(seconds: 15))) {
      final line = _iter.current;
      full.writeln(line);
      if (line.length >= 3 && (line.length == 3 || line[3] == ' ')) {
        final code = int.tryParse(line.substring(0, 3)) ?? 0;
        if (code != expectedCode &&
            !(expectedCode == 250 && (code == 250 || code == 251))) {
          throw AuthException('Brevo SMTP error ($code): ${line.trim()}');
        }
        return full.toString();
      }
    }
    throw const AuthException('Brevo SMTP connection closed unexpectedly.');
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    await _iter.cancel();
    if (!_lineController.isClosed) await _lineController.close();
  }
}
