import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import '../core/constants/firestore_collections.dart';
import '../features/client/presentation/screens/client_account_security_screen.dart';
import '../features/client/presentation/screens/client_booking_detail_screen.dart';
import '../features/client/presentation/screens/client_chat_screen.dart';
import '../features/client/presentation/screens/client_flexible_booking_status_screen.dart';
import '../features/client/presentation/screens/client_instant_booking_status_screen.dart';
import '../features/client/presentation/screens/client_notifications_screen.dart';
import '../features/client/presentation/screens/client_payment_history_screen.dart';
import '../features/client/presentation/screens/client_support_tickets_screen.dart';
import '../features/trainer/presentation/screens/trainer_onboarding_status_screen.dart';
import '../screens/trainer/trainer_booking_requests_screen.dart';
import '../screens/trainer/trainer_bookings_screen.dart';
import '../screens/trainer/trainer_certificates_screen.dart';
import '../screens/trainer/trainer_conversation_screen.dart';
import '../screens/trainer/trainer_earnings_screen.dart';
import '../screens/trainer/trainer_notifications_screen.dart';
import '../screens/trainer/trainer_package_management_screen.dart';
import '../screens/trainer/trainer_reviews_screen.dart';
import '../shared/models/conversation_model.dart';
import 'firestore_service.dart';
import 'siren_alert_service.dart';
import 'trainer_duty_service.dart';

/// Top-level background message handler for FCM.
/// Must be outside of any class and annotated with @pragma('vm:entry-point').
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    await Firebase.initializeApp();
  } catch (_) {}
  debugPrint('FCM background message received: ${message.messageId} - ${message.data}');
  final data = message.data;
  final type = (data['type'] ?? '').toString().toUpperCase();
  if (type == 'INSTANT_BOOKING_ALERT') {
    // Respect OFF DUTY even for an in-flight push arriving right after toggle
    final onDuty = await TrainerDutyService.isLastKnownOnDuty();
    if (!onDuty) {
      debugPrint('Trainer is OFF DUTY locally — skipping background booking siren.');
      return;
    }
    await SirenAlertService.instance.showBackgroundSirenNotification(
      bookingId: (data['bookingId'] ?? '').toString(),
      area: (data['area'] ?? '').toString(),
      city: (data['city'] ?? '').toString(),
      goal: (data['goal'] ?? 'Personal Training').toString(),
      priceRupees: (data['priceRupees'] ?? '999').toString(),
    );
  } else if (type == 'INSTANT_BOOKING_CANCELLED') {
    final bookingId = (data['bookingId'] ?? '').toString();
    await SirenAlertService.instance.stopSiren(bookingId: bookingId);
  } else if (type == 'BOOKING_CONFIRMED') {
    await SirenAlertService.instance.showBookingConfirmedNotification(
      bookingId: (data['bookingId'] ?? '').toString(),
      trainerName: (data['trainerName'] ?? 'Your coach').toString(),
      planName: (data['planName'] ?? data['packageName'] ?? 'training').toString(),
    );
  } else if (type == 'CHAT_MESSAGE') {
    await SirenAlertService.instance.showChatMessageNotification(
      conversationId: (data['conversationId'] ?? '').toString(),
      senderName: (data['senderName'] ?? 'TRAIN Z').toString(),
      messageText: (data['messageText'] ?? message.notification?.body ?? '').toString(),
    );
  } else if (type.startsWith('TRAINER_') ||
      type.startsWith('BOOKING_') ||
      type.startsWith('SESSION_')) {
    final title = (data['title'] ?? message.notification?.title ?? 'TRAIN Z Update').toString();
    final body = (data['body'] ?? message.notification?.body ?? '').toString();
    if (body.isNotEmpty) {
      await SirenAlertService.instance.showUpdateNotification(
        tag: 'update_${type}_${data['trainerId'] ?? data['bookingId'] ?? message.messageId ?? ''}',
        title: title,
        body: body,
        payload: type,
      );
    }
  }
}

/// Centralized Push Notification Service for TRAIN Z.
/// Manages FCM token registration, permission requests, and deep-link routing
/// across foreground, background, and terminated application states.
class PushNotificationService {
  static final PushNotificationService instance = PushNotificationService._internal();
  factory PushNotificationService() => instance;
  PushNotificationService._internal();

  /// Global navigator key for notification tap routing
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  FirebaseMessaging? _messagingInstance;
  FirebaseMessaging? get _messaging {
    try {
      _messagingInstance ??= FirebaseMessaging.instance;
      return _messagingInstance;
    } catch (e) {
      debugPrint('FCM instance unavailable: $e');
      return null;
    }
  }

  bool _initialized = false;
  String? _currentToken;
  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<RemoteMessage>? _messageOpenedSub;

  String? get currentToken => _currentToken;

  /// Initializes FCM listeners, requests permissions, and handles cold-launch taps.
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    final fcm = _messaging;
    if (fcm == null) return;

    try {
      // Initialize siren alert notification channel
      await SirenAlertService.instance.initialize(
        onNotificationTap: (payload) {
          if (payload != null && payload.startsWith('INSTANT_BOOKING_ALERT:')) {
            final bId = payload.split(':').skip(1).join(':');
            handleNotificationNavigation({
              'type': 'INSTANT_BOOKING_ALERT',
              'bookingId': bId,
            });
          }
        },
      );

      // Set background handler
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

      // Request notification permissions
      final settings = await fcm.requestPermission(
        alert: true,
        announcement: false,
        badge: true,
        carPlay: false,
        criticalAlert: false,
        provisional: false,
        sound: true,
      );

      debugPrint('FCM authorization status: ${settings.authorizationStatus}');

      // Enable foreground display options
      await fcm.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      // Always obtain a real FCM registration token (140+ chars) so server-side
      // Admin SDK sendEachForMulticast can wake backgrounded / closed apps.
      try {
        // ignore: deprecated_member_use
        final token = await fcm.getToken().timeout(const Duration(seconds: 6));
        if (token != null && token.trim().isNotEmpty) {
          _currentToken = token.trim();
        }
      } catch (e) {
        debugPrint('FCM getToken notice: $e');
      }

      // Listen for token refresh / registration updates
      // ignore: deprecated_member_use
      _tokenRefreshSub = fcm.onTokenRefresh.listen((newToken) {
        if (newToken.trim().isNotEmpty) {
          _currentToken = newToken.trim();
          unawaited(_syncTokenWithCurrentUser(_currentToken!));
        }
      });

      if (_currentToken == null || _currentToken!.isEmpty) {
        try {
          await fcm.register().timeout(const Duration(seconds: 6));
        } catch (e) {
          debugPrint('FCM register notice: $e');
        }
      }
      if (_currentToken != null) {
        debugPrint('FCM Device Token registered (length: ${_currentToken!.length})');
        unawaited(_syncTokenWithCurrentUser(_currentToken!));
      }

      // Handle foreground notifications
      _foregroundSub = FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        _handleForegroundMessage(message);
      });

      // Handle tap on notification when app was in background
      _messageOpenedSub = FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        handleNotificationNavigation(message.data);
      });

      // Handle tap on notification when app was terminated (cold launch)
      final initialMessage =
          await fcm.getInitialMessage().timeout(const Duration(seconds: 4));
      if (initialMessage != null) {
        // Small delay to ensure the widget tree is mounted
        Future.delayed(const Duration(milliseconds: 600), () {
          handleNotificationNavigation(initialMessage.data);
        });
      }
    } catch (e) {
      debugPrint('FCM initialization notice: $e');
    }
  }

  /// Syncs the device token to the currently signed-in user's Firestore record.
  Future<void> _syncTokenWithCurrentUser(String token) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await registerDeviceToken(user.uid, token: token);
      }
    } catch (e) {
      debugPrint('Error syncing FCM token with user: $e');
    }
  }

  /// Public API to register a device token under `users/{uid}`
  Future<void> registerDeviceToken(String uid, {String? token}) async {
    if (uid.trim().isEmpty) return;
    String? fcmToken = token ?? _currentToken;
    if (fcmToken == null || fcmToken.isEmpty || fcmToken.length < 50) {
      try {
        // ignore: deprecated_member_use
        final fresh = await _messaging?.getToken();
        if (fresh != null && fresh.trim().isNotEmpty) {
          fcmToken = fresh.trim();
          _currentToken = fcmToken;
        }
      } catch (_) {}
    }
    if (fcmToken == null || fcmToken.isEmpty) return;

    try {
      final userRef = FirebaseFirestore.instance.collection(FirestoreCollections.users).doc(uid);
      await userRef.set({
        'fcmTokens': FieldValue.arrayUnion([fcmToken]),
        'fcmToken': fcmToken,
        'fcmUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      debugPrint('FCM token registered for user: $uid');
    } catch (e) {
      debugPrint('Error writing FCM token to Firestore: $e');
    }
  }

  /// Removes a token on logout
  Future<void> unregisterDeviceToken(String uid) async {
    if (uid.trim().isEmpty || _currentToken == null) return;
    try {
      final userRef = FirebaseFirestore.instance.collection(FirestoreCollections.users).doc(uid);
      await userRef.update({
        'fcmTokens': FieldValue.arrayRemove([_currentToken]),
      });
    } catch (e) {
      debugPrint('Error unregistering FCM token: $e');
    }
  }

  /// Handles a message received while the app is in foreground
  void _handleForegroundMessage(RemoteMessage message) {
    debugPrint('Foreground FCM received: ${message.notification?.title}');
    final data = message.data;
    final type = (data['type'] ?? '').toString().toUpperCase();

    if (type == 'INSTANT_BOOKING_CANCELLED') {
      SirenAlertService.instance.stopSiren(
        bookingId: (data['bookingId'] ?? '').toString(),
      );
      return;
    }

    // TrainerDashboard's live Firestore listener pops the full-screen siren overlay.
    if (type == 'INSTANT_BOOKING_ALERT') {
      return;
    }

    if (type == 'BOOKING_CONFIRMED') {
      SirenAlertService.instance.showBookingConfirmedNotification(
        bookingId: (data['bookingId'] ?? '').toString(),
        trainerName: (data['trainerName'] ?? 'Your coach').toString(),
        planName: (data['planName'] ?? data['packageName'] ?? 'training').toString(),
      );
      return;
    }

    if (type == 'CHAT_MESSAGE') {
      SirenAlertService.instance.showChatMessageNotification(
        conversationId: (data['conversationId'] ?? '').toString(),
        senderName: (data['senderName'] ?? 'TRAIN Z').toString(),
        messageText: (data['messageText'] ?? message.notification?.body ?? '').toString(),
      );
      return;
    }

    if (type.startsWith('TRAINER_') ||
        type.startsWith('BOOKING_') ||
        type.startsWith('SESSION_')) {
      final title = (data['title'] ?? message.notification?.title ?? 'TRAIN Z Update').toString();
      final body = (data['body'] ?? message.notification?.body ?? '').toString();
      if (body.isNotEmpty) {
        SirenAlertService.instance.showUpdateNotification(
          tag: 'update_${type}_${data['trainerId'] ?? data['bookingId'] ?? message.messageId ?? ''}',
          title: title,
          body: body,
          payload: type,
        );
      }
      return;
    }

    final notification = message.notification;
    if (notification == null) return;

    // Do NOT write back to Firestore `notifications` here — that would re-trigger
    // `onNotificationCreated` and risk an infinite FCM loop. Firestore's real-time
    // listener already delivers the saved notification doc to NotificationService.

    // If context is available, show an in-app banner/snackBar
    final navContext = navigatorKey.currentContext;
    if (navContext != null) {
      ScaffoldMessenger.of(navContext).showSnackBar(
        SnackBar(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                notification.title ?? 'New Notification',
                style: const TextStyle(
                  fontFamily: 'Outfit',
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              if (notification.body != null)
                Text(
                  notification.body!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontFamily: 'Outfit', fontSize: 12, color: Colors.white70),
                ),
            ],
          ),
          backgroundColor: const Color(0xFF111111),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
          action: SnackBarAction(
            label: 'View',
            textColor: const Color(0xFFCCFF00),
            onPressed: () => handleNotificationNavigation(data),
          ),
        ),
      );
    }
  }

  /// Routes to the relevant screen based on the notification data payload
  Future<void> handleNotificationNavigation(Map<String, dynamic> data) async {
    final nav = navigatorKey.currentState;
    if (nav == null) return;

    final type = (data['type'] as String? ?? '').toUpperCase();
    final bookingId = data['bookingId'] as String? ?? data['relatedId'] as String?;
    final conversationId = data['conversationId'] as String?;
    final currentUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final trainerId = data['trainerId'] as String? ?? '';

    final isTrainerTarget = (trainerId.isNotEmpty && trainerId == currentUid) ||
        data['isTrainer'] == true ||
        data['recipientRole'] == 'trainer' ||
        type.startsWith('PACKAGE_') ||
        type.startsWith('PAYOUT_') ||
        type.startsWith('EARNINGS_') ||
        type.startsWith('REVIEW_') ||
        type.startsWith('CERTIFICATE_');

    // 1. Chat Message routing
    if (type == 'CHAT_MESSAGE' || (conversationId != null && conversationId.isNotEmpty)) {
      final convId = conversationId ?? '';
      final trainerName = data['trainerName'] as String? ?? 'Trainer';
      final trainerPhotoUrl = data['trainerPhotoUrl'] as String?;
      final clientName = data['clientName'] as String? ?? data['senderName'] as String? ?? 'Athlete';

      final isTrainer = trainerId == currentUid || isTrainerTarget;
      final clientId = isTrainer ? (data['clientId'] as String? ?? data['senderId'] as String? ?? '') : currentUid;

      final conv = ConversationModel(
        id: convId.isNotEmpty ? convId : ConversationModel.generateId(clientId, trainerId),
        clientId: clientId,
        trainerId: trainerId,
        trainerName: trainerName,
        trainerPhotoUrl: trainerPhotoUrl,
        clientName: isTrainer ? clientName : (FirebaseAuth.instance.currentUser?.displayName ?? 'Athlete'),
      );

      if (isTrainer) {
        nav.push(
          MaterialPageRoute(
            builder: (_) => TrainerConversationScreen(
              conversation: conv,
              trainerId: currentUid,
            ),
          ),
        );
      } else {
        nav.push(
          MaterialPageRoute(
            builder: (_) => ClientChatScreen(conversation: conv),
          ),
        );
      }
      return;
    }

    // 2. Reviews Routing
    if (type.startsWith('REVIEW_') || type == 'REVIEW') {
      nav.push(
        MaterialPageRoute(
          builder: (_) => TrainerReviewsScreen(trainerId: currentUid),
        ),
      );
      return;
    }

    // 3. Packages & Custom Plans Routing
    if (type.startsWith('PACKAGE_')) {
      nav.push(
        MaterialPageRoute(
          builder: (_) => TrainerPackageManagementScreen(trainerId: currentUid),
        ),
      );
      return;
    }

    // 4. Earnings & Payouts Routing
    if (type.startsWith('PAYOUT_') || type.startsWith('EARNINGS_')) {
      nav.push(
        MaterialPageRoute(
          builder: (_) => TrainerEarningsScreen(trainerId: currentUid),
        ),
      );
      return;
    }

    // 5. Verification & Certificates Routing
    if (type.startsWith('CERTIFICATE_') || type.startsWith('VERIFICATION_')) {
      nav.push(
        MaterialPageRoute(
          builder: (_) => TrainerCertificatesScreen(trainerId: currentUid),
        ),
      );
      return;
    }

    // 5B. Trainer Onboarding Status Routing
    if (type == 'TRAINER_APPROVED' ||
        type == 'TRAINER_REJECTED' ||
        type == 'TRAINER_CHANGES_REQUESTED' ||
        type == 'TRAINER_SUSPENDED' ||
        type == 'TRAINER_REACTIVATED') {
      nav.push(
        MaterialPageRoute(
          builder: (_) => TrainerOnboardingStatusScreen(trainerId: currentUid),
        ),
      );
      return;
    }

    // 6. Instant Booking routing
    if (type == 'INSTANT_BOOKING_ASSIGNED' || type == 'INSTANT_BOOKING_REFUND') {
      if (bookingId != null && bookingId.isNotEmpty) {
        nav.push(
          MaterialPageRoute(
            builder: (_) => ClientInstantBookingStatusScreen(bookingId: bookingId),
          ),
        );
      }
      return;
    }

    // 6A. Flexible booking request inbox routing (Trainers)
    if (type == 'NEW_BOOKING_REQUEST' || type == 'BOOKING_REQUEST_CLOSED') {
      nav.push(
        MaterialPageRoute(
          builder: (_) => TrainerBookingRequestsScreen(trainerId: currentUid),
        ),
      );
      return;
    }

    // 6B. Booking related routing (Client flexible status + legacy)
    const flexTypes = {
      'BOOKING_ACCEPTED',
      'BOOKING_DECLINED',
      'BOOKING_EXPIRED',
      'BOOKING_CONFIRMED',
      'BOOKING_CANCELLED',
      'PAYMENT_REMINDER',
      'PAYMENT_SUCCESS',
      'PAYMENT_FAILED',
      'SESSION_REMINDER',
      'SESSION_COMPLETION_PENDING',
      'SESSION_COMPLETED',
      'REFUND_PROCESSED',
      'REFUND_FAILED',
    };
    if (bookingId != null && bookingId.isNotEmpty ||
        type.startsWith('BOOKING_') ||
        flexTypes.contains(type)) {
      if (isTrainerTarget) {
        nav.push(
          MaterialPageRoute(
            builder: (_) => TrainerBookingsScreen(trainerId: currentUid),
          ),
        );
        return;
      }

      if (bookingId != null && bookingId.isNotEmpty) {
        if (flexTypes.contains(type)) {
          nav.push(
            MaterialPageRoute(
              builder: (_) =>
                  ClientFlexibleBookingStatusScreen(bookingId: bookingId),
            ),
          );
          return;
        }
        try {
          final booking = await FirestoreService().getBooking(bookingId);
          if (booking != null) {
            nav.push(
              MaterialPageRoute(
                builder: (_) => ClientBookingDetailScreen(booking: booking),
              ),
            );
            return;
          }
        } catch (e) {
          debugPrint('Error navigating to booking: $e');
        }
      }
    }

    // 7. Support ticket routing
    final ticketId = data['ticketId'] as String? ?? data['supportTicketId'] as String?;
    if (type.startsWith('SUPPORT_') || ticketId != null) {
      final user = FirebaseAuth.instance.currentUser;
      final currentUid = user?.uid ?? '';
      final clientName = user?.displayName ?? 'Athlete';
      final clientEmail = user?.email;
      nav.push(
        MaterialPageRoute(
          builder: (_) => ClientSupportTicketsScreen(
            clientId: currentUid,
            clientName: clientName,
            clientEmail: clientEmail,
          ),
        ),
      );
      return;
    }

    // 8. Payment / package routing
    final paymentId = data['paymentId'] as String?;
    if (type.startsWith('PAYMENT_') || (!isTrainerTarget && type.startsWith('PACKAGE_')) || paymentId != null) {
      final user = FirebaseAuth.instance.currentUser;
      final currentUid = user?.uid ?? '';
      nav.push(
        MaterialPageRoute(
          builder: (_) => ClientPaymentHistoryScreen(clientId: currentUid),
        ),
      );
      return;
    }

    // 9. Account security routing
    if (type.contains('SECURITY')) {
      final user = FirebaseAuth.instance.currentUser;
      final currentUid = user?.uid ?? '';
      final clientEmail = user?.email ?? '';
      final isEmailVerified = user?.emailVerified ?? false;
      nav.push(
        MaterialPageRoute(
          builder: (_) => ClientAccountSecurityScreen(
            clientId: currentUid,
            userEmail: clientEmail,
            isEmailVerified: isEmailVerified,
          ),
        ),
      );
      return;
    }

    // 10. Fallback: navigate to Notification Centre
    if (isTrainerTarget) {
      nav.push(
        MaterialPageRoute(
          builder: (_) => TrainerNotificationsScreen(trainerId: currentUid),
        ),
      );
    } else {
      nav.push(
        MaterialPageRoute(
          builder: (_) => const ClientNotificationsScreen(),
        ),
      );
    }
  }

  void dispose() {
    _tokenRefreshSub?.cancel();
    _foregroundSub?.cancel();
    _messageOpenedSub?.cancel();
  }
}
