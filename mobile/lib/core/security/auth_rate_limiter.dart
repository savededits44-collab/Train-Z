import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../errors/app_exceptions.dart';

class _RateLimitState {
  final List<int> failureTimestampsMs;
  final int lockedUntilMs;

  const _RateLimitState({
    required this.failureTimestampsMs,
    required this.lockedUntilMs,
  });

  Map<String, dynamic> toJson() => {
        'failures': failureTimestampsMs,
        'lockedUntil': lockedUntilMs,
      };

  factory _RateLimitState.fromJson(Map<String, dynamic> json) {
    final rawFailures = json['failures'] as List<dynamic>? ?? const [];
    return _RateLimitState(
      failureTimestampsMs: rawFailures.map((e) => (e as num).toInt()).toList(),
      lockedUntilMs: (json['lockedUntil'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Persistent, tamper-resistant client-side rate limiter & concurrency guard
/// for authentication endpoints (login, signup, password reset, OAuth).
///
/// Complements Firebase Auth server-side throttling (`too-many-requests`) with
/// immediate local exponential backoff and double-submission prevention.
class AuthRateLimiter {
  AuthRateLimiter._();
  static final AuthRateLimiter instance = AuthRateLimiter._();

  static const String _storagePrefix = 'trainz_auth_rl_v1_';

  final Map<String, _RateLimitState> _memoryStore = {};
  final Set<String> _inFlightKeys = {};

  static const int _loginWindowMs = 15 * 60 * 1000; // 15 min
  static const int _signupWindowMs = 10 * 60 * 1000; // 10 min
  static const int _resetWindowMs = 30 * 60 * 1000; // 30 min
  static const int _googleWindowMs = 5 * 60 * 1000; // 5 min

  String _key(String action, String identifier) {
    final normalized = identifier.trim().toLowerCase();
    return '$_storagePrefix${action}_$normalized';
  }

  Future<SharedPreferences?> _prefs() async {
    try {
      return await SharedPreferences.getInstance();
    } catch (_) {
      return null;
    }
  }

  Future<_RateLimitState> _load(String key) async {
    final mem = _memoryStore[key];
    final prefs = await _prefs();
    if (prefs != null) {
      final raw = prefs.getString(key);
      if (raw != null && raw.isNotEmpty) {
        try {
          final parsed = _RateLimitState.fromJson(
            jsonDecode(raw) as Map<String, dynamic>,
          );
          _memoryStore[key] = parsed;
          return parsed;
        } catch (_) {}
      }
    }
    return mem ?? const _RateLimitState(failureTimestampsMs: [], lockedUntilMs: 0);
  }

  Future<void> _save(String key, _RateLimitState state) async {
    _memoryStore[key] = state;
    final prefs = await _prefs();
    if (prefs != null) {
      try {
        await prefs.setString(key, jsonEncode(state.toJson()));
      } catch (_) {}
    }
  }

  Future<void> _clear(String key) async {
    _memoryStore.remove(key);
    final prefs = await _prefs();
    if (prefs != null) {
      try {
        await prefs.remove(key);
      } catch (_) {}
    }
  }

  int _windowForAction(String action) {
    switch (action) {
      case 'signup':
        return _signupWindowMs;
      case 'password_reset':
        return _resetWindowMs;
      case 'google_auth':
        return _googleWindowMs;
      case 'login':
      default:
        return _loginWindowMs;
    }
  }

  /// Acquires an in-flight lock to prevent duplicate parallel submissions.
  bool tryBegin(String action, String identifier) {
    final k = _key(action, identifier);
    if (_inFlightKeys.contains(k)) return false;
    _inFlightKeys.add(k);
    return true;
  }

  void end(String action, String identifier) {
    _inFlightKeys.remove(_key(action, identifier));
  }

  /// Throws [AuthException] if [action] for [identifier] is currently locked out.
  Future<void> ensureAllowed(String action, String identifier) async {
    final k = _key(action, identifier);
    final now = DateTime.now().millisecondsSinceEpoch;
    final state = await _load(k);

    if (state.lockedUntilMs > now) {
      final remainingSec = ((state.lockedUntilMs - now) / 1000).ceil();
      final waitLabel = remainingSec >= 60
          ? '${(remainingSec / 60).ceil()} minute(s)'
          : '${remainingSec}s';
      throw AuthException(
        'Too many attempts. For your security, please wait $waitLabel before trying again.',
      );
    }
  }

  /// Records a failed attempt (or throttled request like password reset) and
  /// applies escalating cooldowns.
  Future<void> recordAttemptFailure(String action, String identifier) async {
    final k = _key(action, identifier);
    final now = DateTime.now().millisecondsSinceEpoch;
    final windowMs = _windowForAction(action);
    final prev = await _load(k);

    final recent = prev.failureTimestampsMs
        .where((ts) => now - ts <= windowMs)
        .toList()
      ..add(now);

    int lockDurationMs = 0;
    if (action == 'password_reset') {
      // Always enforce at least 60s between reset emails; escalate after 4 tries.
      lockDurationMs = recent.length >= 4 ? 15 * 60 * 1000 : 60 * 1000;
    } else if (action == 'signup') {
      if (recent.length >= 8) {
        lockDurationMs = 15 * 60 * 1000;
      } else if (recent.length >= 5) {
        lockDurationMs = 2 * 60 * 1000;
      }
    } else if (action == 'google_auth') {
      if (recent.length >= 6) {
        lockDurationMs = 60 * 1000;
      }
    } else {
      // Login: 5 failures -> 60s, 8 -> 5m, 10+ -> 15m
      if (recent.length >= 10) {
        lockDurationMs = 15 * 60 * 1000;
      } else if (recent.length >= 8) {
        lockDurationMs = 5 * 60 * 1000;
      } else if (recent.length >= 5) {
        lockDurationMs = 60 * 1000;
      }
    }

    final lockedUntil = lockDurationMs > 0 ? now + lockDurationMs : prev.lockedUntilMs;
    await _save(
      k,
      _RateLimitState(failureTimestampsMs: recent, lockedUntilMs: lockedUntil),
    );
  }

  /// Clears failure history after a successful authentication action.
  Future<void> recordSuccess(String action, String identifier) async {
    await _clear(_key(action, identifier));
  }

  /// Resets in-memory state for unit tests.
  void resetForTesting() {
    _memoryStore.clear();
    _inFlightKeys.clear();
  }
}
