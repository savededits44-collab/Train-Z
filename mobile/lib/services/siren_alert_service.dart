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
  static const String updatesChannelId = 'trainz_updates';
  static const String updatesChannelName = 'Booking & Chat Updates';
  static const String updatesChannelDescription =
      'Instant notifications for confirmed bookings and incoming chat messages.';
  static const String confirmedChannelId = 'booking_confirmed_chime';
  static const String confirmedChannelName = 'Booking Confirmed Alerts';
  static const String confirmedChannelDescription =
      'Distinct confirmation chime when a trainer is assigned to your booking.';
  static const String confirmedSoundResourceName = 'booking_confirmed_chime';
  static final Int64List _confirmedVibrationPattern =
      Int64List.fromList([0, 140, 80, 220]);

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
        const updatesChannel = AndroidNotificationChannel(
          updatesChannelId,
          updatesChannelName,
          description: updatesChannelDescription,
          importance: Importance.high,
          playSound: true,
          enableVibration: true,
          showBadge: true,
        );
        await androidPlugin.createNotificationChannel(updatesChannel);
        final confirmedChannel = AndroidNotificationChannel(
          confirmedChannelId,
          confirmedChannelName,
          description: confirmedChannelDescription,
          importance: Importance.max,
          playSound: true,
          sound: const RawResourceAndroidNotificationSound(
            confirmedSoundResourceName,
          ),
          audioAttributesUsage: AudioAttributesUsage.notification,
          enableVibration: true,
          vibrationPattern: _confirmedVibrationPattern,
          showBadge: true,
        );
        await androidPlugin.createNotificationChannel(confirmedChannel);
      }
    } catch (e) {
      debugPrint('SirenAlertService init notice: $e');
    }
  }

  /// Starts looping siren audio and haptic pulses up to [maxDuration] (default 2 min).
  Future<void> startSiren({
    required String bookingId,
    Duration maxDuration = const Duration(seconds: 120),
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

  /// Displays a high-priority full-screen siren notification.
  Future<void> showBackgroundSirenNotification({
    required String bookingId,
    required String area,
    required String city,
    required String goal,
    required String priceRupees,
    String? customTitle,
    String? clientSummary,
  }) async {
    if (kIsWeb) return;
    try {
      await initialize();
      final location = [area.trim(), city.trim()].where((e) => e.isNotEmpty).join(', ');
      final title = (customTitle != null && customTitle.trim().isNotEmpty)
          ? customTitle.trim()
          : 'New Booking • ₹$priceRupees';
      final lines = <String>[
        if (clientSummary != null && clientSummary.trim().isNotEmpty)
          '$goal • ${clientSummary.trim()}'
        else
          goal,
        if (location.isNotEmpty) location,
        'Review details & accept to confirm this booking',
      ];
      final fullBody = lines.join('\n');
      final shortBody = [
        goal,
        if (location.isNotEmpty) location,
      ].join(' • ');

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
        styleInformation: BigTextStyleInformation(
          fullBody,
          contentTitle: title,
          summaryText: 'TRAIN Z',
        ),
        timeoutAfter: 120000,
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
        title: title,
        body: shortBody,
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

  /// Shows a clean, expandable heads-up notification when a trainer confirms
  /// a client's booking (standard sound/vibration, no looping siren).
  Future<void> showBookingConfirmedNotification({
    required String bookingId,
    required String trainerName,
    required String planName,
  }) async {
    if (kIsWeb) return;
    try {
      await initialize();
      const title = 'Coach Assigned • Booking Confirmed';
      final body = '$trainerName is confirmed for your $planName plan. View photo, call & chat anytime. ₹0 upfront.';
      final androidDetails = AndroidNotificationDetails(
        confirmedChannelId,
        confirmedChannelName,
        channelDescription: confirmedChannelDescription,
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        sound: const RawResourceAndroidNotificationSound(
          confirmedSoundResourceName,
        ),
        audioAttributesUsage: AudioAttributesUsage.notification,
        enableVibration: true,
        vibrationPattern: _confirmedVibrationPattern,
        visibility: NotificationVisibility.public,
        styleInformation: BigTextStyleInformation(
          body,
          contentTitle: title,
          summaryText: 'TRAIN Z',
        ),
        tag: 'booking_confirmed_$bookingId',
      );
      const iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        sound: '$confirmedSoundResourceName.wav',
        interruptionLevel: InterruptionLevel.timeSensitive,
      );
      await _localNotifications.show(
        id: ('confirmed_$bookingId').hashCode & 0x7fffffff,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: androidDetails,
          iOS: iosDetails,
        ),
        payload: 'BOOKING_CONFIRMED:$bookingId',
      );
    } catch (e) {
      debugPrint('Booking confirmed notification notice: $e');
    }
  }

  /// Shows a clean, expandable heads-up notification for an incoming chat message.
  Future<void> showChatMessageNotification({
    required String conversationId,
    required String senderName,
    required String messageText,
  }) async {
    if (kIsWeb) return;
    try {
      await initialize();
      final cleanSender = senderName.trim().isNotEmpty ? senderName.trim() : 'TRAIN Z';
      final title = '$cleanSender • TRAIN Z';
      final body = messageText.trim().isNotEmpty ? messageText.trim() : 'Sent you a message';
      final androidDetails = AndroidNotificationDetails(
        updatesChannelId,
        updatesChannelName,
        channelDescription: updatesChannelDescription,
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        enableVibration: true,
        visibility: NotificationVisibility.public,
        styleInformation: BigTextStyleInformation(
          body,
          contentTitle: title,
          summaryText: 'TRAIN Z Chat',
        ),
        tag: 'chat_$conversationId',
      );
      const iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        interruptionLevel: InterruptionLevel.timeSensitive,
      );
      await _localNotifications.show(
        id: ('chat_$conversationId').hashCode & 0x7fffffff,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: androidDetails,
          iOS: iosDetails,
        ),
        payload: 'CHAT_MESSAGE:$conversationId',
      );
    } catch (e) {
      debugPrint('Chat notification notice: $e');
    }
  }

  /// Shows a clean, expandable lock-screen notification for any TRAIN Z update
  /// (e.g., trainer approved/rejected/changes requested/suspended by Admin).
  Future<void> showUpdateNotification({
    required String tag,
    required String title,
    required String body,
    String? payload,
  }) async {
    if (kIsWeb) return;
    try {
      await initialize();
      final androidDetails = AndroidNotificationDetails(
        updatesChannelId,
        updatesChannelName,
        channelDescription: updatesChannelDescription,
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
        enableVibration: true,
        visibility: NotificationVisibility.public,
        styleInformation: BigTextStyleInformation(
          body,
          contentTitle: title,
          summaryText: 'TRAIN Z',
        ),
        tag: tag,
      );
      const iosDetails = DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        interruptionLevel: InterruptionLevel.timeSensitive,
      );
      await _localNotifications.show(
        id: tag.hashCode & 0x7fffffff,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: androidDetails,
          iOS: iosDetails,
        ),
        payload: payload,
      );
    } catch (e) {
      debugPrint('Update notification notice: $e');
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
