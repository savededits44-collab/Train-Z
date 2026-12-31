import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

/// Loads local app environment configuration from `mobile/.env` (bundled asset)
/// with optional `--dart-define` overrides.
class AppEnv {
  AppEnv._();

  static Map<String, String>? _cache;

  static Future<Map<String, String>> _load() async {
    if (_cache != null) return _cache!;
    final parsed = <String, String>{};
    try {
      final raw = await rootBundle.loadString('.env');
      for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
        final line = rawLine.trim();
        if (line.isEmpty || line.startsWith('#')) continue;
        final eqIdx = line.indexOf('=');
        if (eqIdx <= 0) continue;
        final key = line.substring(0, eqIdx).trim();
        var value = line.substring(eqIdx + 1).trim();
        if ((value.startsWith('"') && value.endsWith('"') && value.length >= 2) ||
            (value.startsWith("'") && value.endsWith("'") && value.length >= 2)) {
          value = value.substring(1, value.length - 1);
        }
        parsed[key] = value;
      }
    } catch (e) {
      debugPrint('AppEnv: Could not read .env asset: $e');
    }
    _cache = parsed;
    return parsed;
  }

  /// For unit tests without Flutter asset bundle.
  @visibleForTesting
  static void setForTesting(Map<String, String> values) {
    _cache = Map<String, String>.from(values);
  }

  @visibleForTesting
  static void resetForTesting() {
    _cache = null;
  }

  static Future<String> get(
    String key, {
    String dartDefineValue = '',
    String fallback = '',
  }) async {
    if (dartDefineValue.isNotEmpty) return dartDefineValue;
    final map = await _load();
    final val = map[key]?.trim() ?? '';
    return val.isNotEmpty ? val : fallback;
  }

  static Future<String> get brevoSmtpHost => get(
        'BREVO_SMTP_HOST',
        dartDefineValue: const String.fromEnvironment('BREVO_SMTP_HOST'),
        fallback: 'smtp-relay.brevo.com',
      );

  static Future<int> get brevoSmtpPort async {
    final raw = await get(
      'BREVO_SMTP_PORT',
      dartDefineValue: const String.fromEnvironment('BREVO_SMTP_PORT'),
      fallback: '587',
    );
    return int.tryParse(raw) ?? 587;
  }

  static Future<String> get brevoSmtpUser => get(
        'BREVO_SMTP_USER',
        dartDefineValue: const String.fromEnvironment('BREVO_SMTP_USER'),
      );

  static Future<String> get brevoSmtpKey => get(
        'BREVO_SMTP_KEY',
        dartDefineValue: const String.fromEnvironment('BREVO_SMTP_KEY'),
      );

  static Future<String> get brevoFromEmail => get(
        'BREVO_FROM_EMAIL',
        dartDefineValue: const String.fromEnvironment('BREVO_FROM_EMAIL'),
      );

  static Future<String> get brevoFromName => get(
        'BREVO_FROM_NAME',
        dartDefineValue: const String.fromEnvironment('BREVO_FROM_NAME'),
        fallback: 'TRAIN Z',
      );

  static Future<String> get otpHmacSecret => get(
        'OTP_HMAC_SECRET',
        dartDefineValue: const String.fromEnvironment('OTP_HMAC_SECRET'),
      );

  /// Base URL of the deployed `trainz-otp` Vercel backend (no trailing slash).
  /// Override via `--dart-define=OTP_API_BASE_URL=https://your-project.vercel.app`
  /// or `OTP_API_BASE_URL` in `mobile/.env`.
  static Future<String> get otpApiBaseUrl async {
    final raw = await get(
      'OTP_API_BASE_URL',
      dartDefineValue: const String.fromEnvironment('OTP_API_BASE_URL'),
    );
    return raw.replaceAll(RegExp(r'/+$'), '');
  }
}
