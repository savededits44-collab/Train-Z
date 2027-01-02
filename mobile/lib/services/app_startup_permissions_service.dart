import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'trainer_duty_service.dart';

/// Requests essential real-time runtime permissions directly using native
/// Android/iOS system dialogs once on first launch (no custom bottom sheet).
class AppStartupPermissionsService {
  AppStartupPermissionsService._();

  static const String _prefsKey = 'app_first_launch_permissions_v2';
  static bool _requesting = false;

  /// Directly triggers the native Notification & Location system popups
  /// once on the very first launch after install.
  static Future<void> maybeRequestOnFirstLaunch() async {
    if (kIsWeb || _requesting) return;
    _requesting = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_prefsKey) ?? false) return;
      await prefs.setBool(_prefsKey, true);

      // 1. Native Notifications popup
      try {
        await TrainerDutyService.instance.requestBackgroundAlertPermissions();
      } catch (e) {
        debugPrint('Startup notification permission notice: $e');
      }

      // 2. Native Location popup
      try {
        final current = await Geolocator.checkPermission();
        if (current == LocationPermission.denied) {
          await Geolocator.requestPermission();
        }
      } catch (e) {
        debugPrint('Startup location permission notice: $e');
      }
    } catch (e) {
      debugPrint('Startup permissions notice: $e');
    } finally {
      _requesting = false;
    }
  }
}
