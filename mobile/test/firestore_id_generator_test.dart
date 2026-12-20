import 'package:flutter_test/flutter_test.dart';
import 'package:trainuspro/core/utils/firestore_id_generator.dart';

void main() {
  group('FirestoreIdGenerator', () {
    test('generates structured, prefix-scoped, unique document IDs', () {
      final bookingId = FirestoreIdGenerator.booking();
      final paymentId = FirestoreIdGenerator.payment();
      final packageId = FirestoreIdGenerator.purchasedPackage();
      final planId = FirestoreIdGenerator.trainingPlan();
      final notifId = FirestoreIdGenerator.notification();
      final txId = FirestoreIdGenerator.creditTransaction();

      expect(bookingId, matches(RegExp(r'^booking_\d{8}_\d{6}_[0-9a-z]{6}$')));
      expect(paymentId, matches(RegExp(r'^payment_\d{8}_\d{6}_[0-9a-z]{6}$')));
      expect(packageId, matches(RegExp(r'^package_\d{8}_\d{6}_[0-9a-z]{6}$')));
      expect(planId, matches(RegExp(r'^plan_\d{8}_\d{6}_[0-9a-z]{6}$')));
      expect(notifId, matches(RegExp(r'^notif_\d{8}_\d{6}_[0-9a-z]{6}$')));
      expect(txId, matches(RegExp(r'^tx_\d{8}_\d{6}_[0-9a-z]{6}$')));

      final ids = List.generate(100, (_) => FirestoreIdGenerator.booking()).toSet();
      expect(ids.length, 100);
    });
  });
}
