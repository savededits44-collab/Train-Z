import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:trainuspro/shared/models/instant_booking_models.dart';

void main() {
  group('InstantBookingConfig', () {
    test('defaults to ₹999, 2-minute expiry, 60-second siren', () {
      final cfg = InstantBookingConfig.fromMap(null);
      expect(cfg.priceRupees, 999);
      expect(cfg.formattedPrice, '₹999');
      expect(cfg.currency, 'INR');
      expect(cfg.expirySeconds, 120);
      expect(cfg.sirenDurationSeconds, 60);
      expect(cfg.sessionDurationMinutes, 60);
    });

    test('parses custom Firestore platform settings and guards minimums', () {
      final cfg = InstantBookingConfig.fromMap({
        'priceRupees': 1299,
        'currency': 'inr',
        'expirySeconds': 180,
        'sirenDurationSeconds': 5, // below min 15 -> fallback 60
        'sessionDurationMinutes': 90,
      });
      expect(cfg.priceRupees, 1299);
      expect(cfg.currency, 'INR');
      expect(cfg.expirySeconds, 180);
      expect(cfg.sirenDurationSeconds, 60);
      expect(cfg.sessionDurationMinutes, 90);
    });
  });

  group('InstantBookingAlert', () {
    test('formats area & city and computes active siren/expiry timers', () {
      final now = DateTime.now();
      final alert = InstantBookingAlert.fromMap({
        'bookingId': 'inst_123',
        'clientFirstName': 'Ayan',
        'goal': 'Strength Training',
        'area': 'Kalyani Nagar',
        'city': 'Pune',
        'priceRupees': 999,
        'trainerPayoutAmount': 849,
        'distanceKm': 3.4,
        'expiresAtIso': now.add(const Duration(seconds: 90)).toIso8601String(),
        'sirenExpiresAtIso':
            now.add(const Duration(seconds: 45)).toIso8601String(),
      }, id: 'inst_123_t1');

      expect(alert.areaCity, 'Kalyani Nagar, Pune');
      expect(alert.isExpired, isFalse);
      expect(alert.isSirenActive, isTrue);
      expect(alert.secondsUntilExpiry, greaterThan(0));
      expect(alert.secondsUntilSirenStop, greaterThan(0));
      expect(alert.distanceKm, closeTo(3.4, 0.01));
    });

    test('marks alert expired when past expiresAt', () {
      final past = DateTime.now().subtract(const Duration(seconds: 10));
      final alert = InstantBookingAlert.fromMap({
        'bookingId': 'inst_old',
        'area': 'Baner',
        'city': 'Pune',
        'expiresAtIso': past.toIso8601String(),
        'sirenExpiresAtIso': past.toIso8601String(),
      }, id: 'inst_old_t1');

      expect(alert.isExpired, isTrue);
      expect(alert.isSirenActive, isFalse);
      expect(alert.secondsUntilExpiry, 0);
    });

    test('parses direct-mode clientId and status snapshot fields', () {
      final alert = InstantBookingAlert.fromMap({
        'instantGroupId': 'inst_999',
        'clientId': 'client_abc',
        'area': 'Viman Nagar',
        'city': 'Pune',
        'priceRupees': 999,
      }, id: 'notif_1');
      expect(alert.bookingId, 'inst_999');
      expect(alert.clientId, 'client_abc');
      expect(alert.requestId, 'notif_1');

      final status = InstantBookingStatusSnapshot.fromMap({
        'status': 'CONFIRMED',
        'assignedTrainerId': 'trainer_1',
        'trainerName': 'Coach Riya',
        'area': 'Viman Nagar',
        'city': 'Pune',
        'isExactAddressShared': true,
        'exactAddress': 'Flat 201, Sky Heights, Viman Nagar, Pune - 411014',
      }, bookingId: 'inst_999');
      expect(status.isConfirmed, isTrue);
      expect(status.trainerId, 'trainer_1');
      expect(status.areaCity, 'Viman Nagar, Pune');
      expect(status.isExactAddressShared, isTrue);
    });
  });

  group('Firestore rules lock down INSTANT bookings', () {
    test('disallows direct client writes to INSTANT bookings & booking_requests', () {
      final rules = File('../firestore.rules').readAsStringSync();
      final bookingsMatch = RegExp(
        r'match\s+/bookings/\{bookingId\}\s*\{([\s\S]*?)\n\s{4}\}',
      ).firstMatch(rules);
      expect(bookingsMatch, isNotNull);
      final bookingsBody = bookingsMatch!.group(1)!;
      // Step 1.2: ALL direct booking creates are blocked and updates are admin/CF only.
      expect(bookingsBody, contains('allow create: if false;'));
      expect(bookingsBody, contains('allow update: if isAdmin();'));
      final reqMatch = RegExp(
        r'match\s+/booking_requests/\{requestId\}\s*\{([\s\S]*?)\}',
      ).firstMatch(rules);
      expect(reqMatch, isNotNull);
      expect(reqMatch!.group(1)!, contains('allow write: if false;'));
    });
  });
}
