import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Manages Ola/Uber-style siren notifications, looping foreground alarm audio,
/// vibration pulses, and cancellation when another trainer accepts.
class SirenAlertService {
  static final SirenAlertService instance = SirenAlertService._internal();
  factory SirenAlertService() => instance;
  SirenAlertService._internal();

  static const String channelId = 'instant_booking_siren';
  static const String channelName = 'Instant Booking Alerts';
  static const String channelDescription =
      'Loud siren alerts for incoming instant personal training requests.';
  static const String soundResourceName = 'instant_booking_siren';

  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  AudioPlayer? _audioPlayer;
  Timer? _autoStopTimer;
  Timer? _hapticTimer;
  bool _initialized = false;
  bool _isRinging = false;
  bool _isMuted = false;
  String? _activeBookingId;

  bool get isRinging => _isRinging;
  bool get isMuted => _isMuted;
  String? get activeBookingId => _activeBookingId;

  static final Int64List _vibrationPattern =
      Int64List.fromList([0, 600, 250, 600, 250, 800]);

  static int _notificationIdForBooking(String bookingId) =>
      bookingId.hashCode & 0x7fffffff;

  Future<void> initialize({
    void Function(String? payload)? onNotificationTap,
  }) async {
    if (_initialized) return;
    _initialized = true;

    if (kIsWeb) return;

    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwinInit = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      const settings = InitializationSettings(
        android: androidInit,
        iOS: darwinInit,
        macOS: darwinInit,
      );

      await _localNotifications.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: (response) {
          onNotificationTap?.call(response.payload);
        },
      );

      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        final channel = AndroidNotificationChannel(
          channelId,
          channelName,
          description: channelDescription,
          importance: Importance.max,
          playSound: true,
          sound: const RawResourceAndroidNotificationSound(soundResourceName),
          audioAttributesUsage: AudioAttributesUsage.alarm,
          enableVibration: true,
          vibrationPattern: _vibrationPattern,
          showBadge: true,
        );
        await androidPlugin.createNotificationChannel(channel);
      }
    } catch (e) {
      debugPrint('SirenAlertService init notice: $e');
    }
  }

  /// Starts looping siren audio and haptic pulses up to [maxDuration] (default 60s).
  Future<void> startSiren({
    required String bookingId,
    Duration maxDuration = const Duration(seconds: 60),
  }) async {
    if (_activeBookingId == bookingId && _isRinging) return;
    await stopSiren();

    _activeBookingId = bookingId;
    _isRinging = true;
    _isMuted = false;

    final safeDuration =
        maxDuration <= Duration.zero ? const Duration(seconds: 1) : maxDuration;
    _autoStopTimer = Timer(safeDuration, () {
      stopSiren();
    });

    if (!kIsWeb) {
      // Strong repeating haptic alert
      HapticFeedback.heavyImpact();
      _hapticTimer = Timer.periodic(const Duration(milliseconds: 1600), (_) {
        if (!_isRinging || _isMuted) return;
        HapticFeedback.heavyImpact();
      });

      try {
        _audioPlayer ??= AudioPlayer();
        await _audioPlayer!.setReleaseMode(ReleaseMode.loop);
        await _audioPlayer!.setVolume(1.0);
        await _audioPlayer!.play(AssetSource('audio/instant_booking_siren.wav'));
      } catch (e) {
        debugPrint('Siren audio playback notice: $e');
      }
    }
  }

  /// Silences audio/vibration while leaving the visual alert overlay active.
  Future<void> muteSiren() async {
    _isMuted = true;
    _hapticTimer?.cancel();
    _hapticTimer = null;
    try {
      await _audioPlayer?.setVolume(0.0);
    } catch (_) {}
  }

  /// Stops looping siren audio, timers, and clears any active system notification.
  Future<void> stopSiren({String? bookingId}) async {
    if (bookingId != null && _activeBookingId != null && _activeBookingId != bookingId) {
      await cancelSystemNotification(bookingId);
      return;
    }

    final targetId = bookingId ?? _activeBookingId;
    _isRinging = false;
    _isMuted = false;
    _activeBookingId = null;

    _autoStopTimer?.cancel();
    _autoStopTimer = null;
    _hapticTimer?.cancel();
    _hapticTimer = null;

    try {
      await _audioPlayer?.stop();
    } catch (_) {}

    if (targetId != null && targetId.isNotEmpty) {
      await cancelSystemNotification(targetId);
    }
  }

  /// Displays a high-priority full-screen siren notification (used in background FCM).
  Future<void> showBackgroundSirenNotification({
    required String bookingId,
    required String area,
    required String city,
    required String goal,
    required String priceRupees,
  }) async {
    if (kIsWeb) return;
    try {
      await initialize();
      final location = [area.trim(), city.trim()].where((e) => e.isNotEmpty).join(', ');
      final androidDetails = AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.call,
        fullScreenIntent: true,
        ongoing: true,
        autoCancel: true,
        playSound: true,
        sound: const RawResourceAndroidNotificationSound(soundResourceName),
        audioAttributesUsage: AudioAttributesUsage.alarm,
        enableVibration: true,
        vibrationPattern: _vibrationPattern,
        visibility: NotificationVisibility.public,
        timeoutAfter: 60000,
        tag: 'instant_$bookingId',
      );
      const iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        sound: '$soundResourceName.wav',
        interruptionLevel: InterruptionLevel.timeSensitive,
      );

      await _localNotifications.show(
        id: _notificationIdForBooking(bookingId),
        title: 'INSTANT BOOKING • ₹$priceRupees',
        body: '$goal in $location • Tap to Accept before someone else!',
        notificationDetails: NotificationDetails(
          android: androidDetails,
          iOS: iosDetails,
        ),
        payload: 'INSTANT_BOOKING_ALERT:$bookingId',
      );
    } catch (e) {
      debugPrint('Background siren notification notice: $e');
    }
  }

  Future<void> cancelSystemNotification(String bookingId) async {
    if (kIsWeb || bookingId.isEmpty) return;
    try {
      await _localNotifications.cancel(
        id: _notificationIdForBooking(bookingId),
        tag: 'instant_$bookingId',
      );
    } catch (_) {}
  }

  void dispose() {
    stopSiren();
    _audioPlayer?.dispose();
    _audioPlayer = null;
  }
}
