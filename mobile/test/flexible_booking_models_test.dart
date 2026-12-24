import 'package:flutter_test/flutter_test.dart';
import 'package:trainuspro/shared/models/flexible_booking_models.dart';

void main() {
  group('FlexibleDateSlot', () {
    test('formats 24h time to 12h and formats YYYY-MM-DD display date', () {
      const slot = FlexibleDateSlot(
        date: '2026-12-25',
        startTime: '07:00',
        endTime: '08:00',
      );
      expect(slot.displayDate, '25 Dec 2026');
      expect(slot.displayTimeRange, '7:00 AM – 8:00 AM');
      expect(slot.toJson(), {
        'date': '2026-12-25',
        'startTime': '07:00',
        'endTime': '08:00',
      });
    });

    test('handles midnight and noon properly', () {
      expect(FlexibleDateSlot.format24hTo12h('00:00'), '12:00 AM');
      expect(FlexibleDateSlot.format24hTo12h('12:30'), '12:30 PM');
      expect(FlexibleDateSlot.format24hTo12h('18:00'), '6:00 PM');
    });
  });

  group('MatchedTrainerModel', () {
    test('parses server DTO and exposes specialty and experience text', () {
      final model = MatchedTrainerModel.fromMap({
        'trainerId': 't1',
        'displayName': 'Rohan Verma',
        'specialties': ['Strength Training', 'Weight Loss'],
        'experienceYears': 5,
        'ratingAvg': 4.8,
        'totalReviews': 19,
        'pricePerSession': 700,
        'totalPrice': 2100,
        'sessionsCount': 3,
        'distanceKm': 3.2,
        'rankingScore': 0.91,
      });
      expect(model.primarySpecialty, 'Strength Training');
      expect(model.experienceText, '5+ yrs');
      expect(model.totalPrice, 2100);
      expect(model.distanceKm, 3.2);
    });
  });

  group('FlexibleBookingModel & BookingSessionModel status labels', () {
    test('maps every workflow status cleanly', () {
      FlexibleBookingModel mk(String status) => FlexibleBookingModel(
            id: 'b1',
            bookingMode: 'DIRECT',
            status: status,
            paymentStatus: 'UNPAID',
            clientId: 'c1',
            clientName: 'Aarav',
            trainerId: 't1',
            goal: 'Weight Loss',
            gymName: "Gold's Gym",
            gymAddress: 'Pune',
            sessionsCount: 2,
          );

      expect(mk('PENDING').statusLabel, 'Pending');
      expect(mk('ACCEPTED_AWAITING_PAYMENT').statusLabel, 'Accepted · Pay Now');
      expect(mk('CONFIRMED').statusLabel, 'Confirmed');
      expect(mk('DECLINED').statusLabel, 'Declined');
      expect(mk('EXPIRED').statusLabel, 'Expired');
      expect(mk('COMPLETED').statusLabel, 'Completed');
      expect(mk('CANCELLED').statusLabel, 'Cancelled');
    });
  });
}
