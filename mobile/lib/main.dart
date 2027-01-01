import 'dart:async';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'routing/app_router.dart';
import 'services/location_service.dart';
import 'services/push_notification_service.dart';
import 'splashscreen/splashscreen.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Increase image cache to prevent re-decoding avatars/banners while scrolling
  PaintingBinding.instance.imageCache.maximumSize = 300;
  PaintingBinding.instance.imageCache.maximumSizeBytes = 150 << 20;

  // Enforce unified edge-to-edge display across Android 15/16+ and iOS so
  // system status and navigation bars match the app surface seamlessly.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(AppTheme.lightOverlayStyle);

  // Initialize Firebase with native configurations (google-services.json)
  // Guard with a timeout so offline/DNS hiccups never freeze startup before runApp.
  try {
    await Firebase.initializeApp().timeout(const Duration(seconds: 4));
    await FirebaseAppCheck.instance
        .activate(
          providerAndroid: kDebugMode
              ? const AndroidDebugProvider()
              : const AndroidPlayIntegrityProvider(),
          providerApple: kDebugMode
              ? const AppleDebugProvider()
              : const AppleAppAttestProvider(),
        )
        .timeout(const Duration(seconds: 4));
  } catch (e) {
    debugPrint('Firebase initialization notice: $e');
  }

  runApp(const TrainusproApp());

  // Initialize LocationService & PushNotificationService after the first frame
  // is scheduled so slow networks, permission IPC, or FCM token registration
  // can never block cold start or leave a blank screen.
  unawaited(
    LocationService.instance.initialize().catchError((e) {
      debugPrint('LocationService initialization notice: $e');
    }),
  );
  unawaited(
    PushNotificationService.instance.initialize().catchError((e) {
      debugPrint('PushNotificationService initialization notice: $e');
    }),
  );
}

class TrainusproApp extends StatelessWidget {
  const TrainusproApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TRAIN Z',
      debugShowCheckedModeBanner: false,
      navigatorKey: PushNotificationService.navigatorKey,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.system,
      scrollBehavior: const _SmoothScrollBehavior(),
      builder: (context, child) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: isDark
              ? AppTheme.darkOverlayStyle
              : AppTheme.lightOverlayStyle,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const SplashScreen(),
      onGenerateRoute: AppRouter.onGenerateRoute,
    );
  }
}

class _SmoothScrollBehavior extends MaterialScrollBehavior {
  const _SmoothScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const BouncingScrollPhysics(
      parent: AlwaysScrollableScrollPhysics(),
    );
  }

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}
