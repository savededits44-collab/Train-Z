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

  /// Base URL of the deployed `trainz-otp` Vercel backend (no trailing slash).
  /// Override via `--dart-define=OTP_API_BASE_URL=https://your-project.vercel.app`
  /// or `OTP_API_BASE_URL` in `mobile/.env`.
  static Future<String> get otpApiBaseUrl async {
    final raw = await get(
      'OTP_API_BASE_URL',
      dartDefineValue: const String.fromEnvironment('OTP_API_BASE_URL'),
      fallback: 'https://trainz-otp.vercel.app',
    );
    return raw.replaceAll(RegExp(r'/+$'), '');
  }
}
