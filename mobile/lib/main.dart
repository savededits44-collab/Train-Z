import 'package:firebase_core/firebase_core.dart';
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

  // Initialize Firebase with native configurations (google-services.json)
  try {
    await Firebase.initializeApp();
  } catch (e) {
    debugPrint('Firebase initialization notice: $e');
  }

  // Initialize LocationService & PushNotificationService in parallel without blocking cold start unnecessarily
  await Future.wait([
    LocationService.instance.initialize().catchError((e) {
      debugPrint('LocationService initialization notice: $e');
    }),
    PushNotificationService.instance.initialize().catchError((e) {
      debugPrint('PushNotificationService initialization notice: $e');
    }),
  ]);

  // Enforce unified edge-to-edge display across Android 15/16+ and iOS so
  // system status and navigation bars match the app surface seamlessly.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(AppTheme.lightOverlayStyle);

  runApp(const TrainusproApp());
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
        // Most screens use the light luxury surface; dark-aware screens override
        // this region with AppTheme.darkOverlayStyle when rendering dark backgrounds.
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: AppTheme.lightOverlayStyle,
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
