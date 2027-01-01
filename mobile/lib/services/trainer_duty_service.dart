import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/constants/firestore_collections.dart';
import 'siren_alert_service.dart';

/// Manages Ola/Uber-style **ON DUTY / OFF DUTY** state for approved trainers.
///
/// - Persists state locally via `SharedPreferences` for instant startup.
/// - Mirrors `isOnDuty` + `dutyUpdatedAt` to `users/{uid}` in Firestore.
/// - Shows/cancels a subtle persistent Android status notification while ON DUTY
///   so the trainer always knows background booking alerts are active.
/// - Requests notification & background alert permissions cleanly.
class TrainerDutyService extends ChangeNotifier {
  TrainerDutyService._internal();
  static final TrainerDutyService instance = TrainerDutyService._internal();

  static const String _dutyChannelId = 'trainer_on_duty_status';
  static const String _dutyChannelName = 'Trainer On-Duty Status';
  static const String _dutyChannelDesc =
      'Shows when you are ON DUTY and actively listening for incoming bookings.';
  static const int _dutyNotificationId = 990101;
  static const String _prefsKeyPrefix = 'trainer_on_duty_';
  static const String _lastDutyKey = 'trainer_last_on_duty_v1';
  static const String _promptShownKey = 'trainer_duty_perm_prompted_v1';

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  bool _isOnDuty = true;
  bool _initialized = false;
  bool _isToggling = false;
  String? _activeTrainerId;
  bool _channelReady = false;

  bool get isOnDuty => _isOnDuty;
  bool get isToggling => _isToggling;

  Future<void> ensureInitialized(String trainerId) async {
    final cleaned = trainerId.trim();
    if (cleaned.isEmpty) return;
    if (_initialized && _activeTrainerId == cleaned) return;

    _activeTrainerId = cleaned;
    _initialized = true;

    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool('$_prefsKeyPrefix$cleaned');
      if (saved != null) {
        _isOnDuty = saved;
      } else {
        _isOnDuty = true;
        await prefs.setBool('$_prefsKeyPrefix$cleaned', true);
      }
      await prefs.setBool(_lastDutyKey, _isOnDuty);
      notifyListeners();
    } catch (e) {
      debugPrint('TrainerDutyService prefs notice: $e');
    }

    unawaited(_syncDutyNotification());
    unawaited(_syncFirestore(cleaned, _isOnDuty));
  }

  /// Toggles the trainer between ON DUTY and OFF DUTY.
  /// When turning ON DUTY, ensures notification permissions are requested.
  Future<void> setOnDuty({
    required String trainerId,
    required bool onDuty,
  }) async {
    final cleaned = trainerId.trim();
    if (cleaned.isEmpty || _isToggling) return;

    _isToggling = true;
    notifyListeners();

    try {
      if (onDuty) {
        await requestBackgroundAlertPermissions();
      } else {
        // Immediately silence any active booking siren when trainer goes OFF DUTY
        await SirenAlertService.instance.stopSiren();
      }

      _activeTrainerId = cleaned;
      _isOnDuty = onDuty;

      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('$_prefsKeyPrefix$cleaned', onDuty);
        await prefs.setBool(_lastDutyKey, onDuty);
      } catch (_) {}

      await _syncDutyNotification();
      await _syncFirestore(cleaned, onDuty);
    } finally {
      _isToggling = false;
      notifyListeners();
    }
  }

  /// Returns true if the early startup permission modal has not been shown yet.
  Future<bool> shouldShowStartupPermissionPrompt() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return !(prefs.getBool(_promptShownKey) ?? false);
    } catch (_) {
      return false;
    }
  }

  Future<void> markStartupPermissionPromptShown() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_promptShownKey, true);
    } catch (_) {}
  }

  /// Requests notification permissions on Android 13+ / iOS for real-time
  /// siren booking alerts (even when the app is in the background).
  Future<bool> requestBackgroundAlertPermissions() async {
    if (kIsWeb) return true;
    bool granted = false;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );
      granted = settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
    } catch (e) {
      debugPrint('FCM permission request notice: $e');
    }

    try {
      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        final res = await androidPlugin.requestNotificationsPermission();
        if (res != null) granted = granted || res;
      }
    } catch (e) {
      debugPrint('Local notification permission notice: $e');
    }

    return granted;
  }

  Future<void> _ensureDutyChannel() async {
    if (_channelReady || kIsWeb) return;
    try {
      const channel = AndroidNotificationChannel(
        _dutyChannelId,
        _dutyChannelName,
        description: _dutyChannelDesc,
        importance: Importance.low,
        playSound: false,
        enableVibration: false,
        showBadge: false,
      );
      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.createNotificationChannel(channel);
      _channelReady = true;
    } catch (e) {
      debugPrint('Duty channel notice: $e');
    }
  }

  Future<void> _syncDutyNotification() async {
    if (kIsWeb) return;
    try {
      await _ensureDutyChannel();
      if (!_isOnDuty) {
        await _localNotifications.cancel(id: _dutyNotificationId);
        return;
      }

      const androidDetails = AndroidNotificationDetails(
        _dutyChannelId,
        _dutyChannelName,
        channelDescription: _dutyChannelDesc,
        importance: Importance.low,
        priority: Priority.low,
        ongoing: true,
        autoCancel: false,
        playSound: false,
        enableVibration: false,
        onlyAlertOnce: true,
        category: AndroidNotificationCategory.service,
        visibility: NotificationVisibility.public,
      );
      await _localNotifications.show(
        id: _dutyNotificationId,
        title: 'TRAIN Z • ON DUTY',
        body: 'You are live and receiving real-time booking alerts.',
        notificationDetails: const NotificationDetails(android: androidDetails),
      );
    } catch (e) {
      debugPrint('Duty status notification notice: $e');
    }
  }

  Future<void> _syncFirestore(String trainerId, bool onDuty) async {
    try {
      await FirebaseFirestore.instance
          .collection(FirestoreCollections.users)
          .doc(trainerId)
          .set({
        'isOnDuty': onDuty,
        'dutyUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Duty Firestore sync notice: $e');
    }
  }

  /// Clears persistent duty notification and silences any active alarm on logout.
  Future<void> clearOnLogout() async {
    _isOnDuty = false;
    _initialized = false;
    _activeTrainerId = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_lastDutyKey, false);
    } catch (_) {}
    if (!kIsWeb) {
      try {
        await SirenAlertService.instance.stopSiren();
        await _localNotifications.cancel(id: _dutyNotificationId);
      } catch (_) {}
    }
    notifyListeners();
  }

  /// Fast local check used by headless FCM background isolates before ringing
  /// a booking siren when the app is completely closed.
  static Future<bool> isLastKnownOnDuty() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_lastDutyKey) ?? true;
    } catch (_) {
      return true;
    }
  }
}
