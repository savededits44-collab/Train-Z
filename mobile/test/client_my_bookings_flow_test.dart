import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trainuspro/core/config/auth_config.dart';
import 'package:trainuspro/core/errors/app_exceptions.dart';
import 'package:trainuspro/features/client/presentation/screens/client_booking_confirmation_screen.dart';
import 'package:trainuspro/features/client/presentation/screens/client_my_bookings_screen.dart';
import 'package:trainuspro/features/client/presentation/screens/client_plan_booking_flow_screen.dart';
import 'package:trainuspro/services/booking_service.dart';
import 'package:trainuspro/services/firestore_service.dart';
import 'package:trainuspro/shared/models/booking_model.dart';
import 'package:trainuspro/shared/models/user_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    BookingService.instance.resetForTest();
  });

  group('Client bookings creation & My Bookings visibility', () {
    test('createBookingRequest persists locally and streams via streamClientBookings', () async {
      final sessionDate = DateTime.now().add(const Duration(days: 2));
      final created = await BookingService.instance.createBookingRequest(
        clientId: 'client_101',
        clientName: 'Aarav Patel',
        clientPhone: '+919800000001',
        trainerId: 'trainer_202',
        trainerName: 'Coach Vikram',
        trainerPhotoUrl: '',
        packageId: 'plan_1_month',
        packageName: '1 Month',
        packagePrice: 10799,
        sessionsCount: 26,
        validityDays: 30,
        sessionDate: sessionDate,
        startTime: '07:00 AM',
        endTime: '08:00 AM',
        workoutType: '1 Month',
        meetingLocation: 'Kalyani Nagar, Pune',
        workoutLocation: const {
          'addressId': 'addr_1',
          'label': 'Home',
          'area': 'Kalyani Nagar',
          'city': 'Pune',
        },
        clientGender: Gender.male,
        trainerGender: Gender.male,
      );

      expect(created.status, BookingStatus.pending);
      expect(created.trainerName, 'Coach Vikram');
      expect(created.packageName, '1 Month');

      // Live stream emits newly created booking immediately
      final liveList = await FirestoreService().streamClientBookings('client_101').first;
      expect(liveList.length, 1);
      expect(liveList.first.id, created.id);
      expect(liveList.first.displayTrainerName, 'Coach Vikram');

      // Simulate fresh app restart: clear in-memory list and restore from SharedPreferences
      BookingService.instance.resetForTest();
      expect(BookingService.instance.bookingsForClient('client_101'), isEmpty);

      await BookingService.instance.ensureLocalBookingsLoaded('client_101');
      final restored = await FirestoreService().streamClientBookings('client_101').first;
      expect(restored.length, 1);
      expect(restored.first.id, created.id);
      expect(restored.first.displayTrainerName, 'Coach Vikram');
      expect(restored.first.resolvedPackageName, '1 Month');
    });

    test('BookingModel.isUpcoming includes confirmed and rescheduled future bookings', () {
      final future = DateTime.now().add(const Duration(days: 1));
      final confirmed = BookingModel(
        id: 'b1',
        clientId: 'c1',
        trainerId: 't1',
        clientGender: Gender.male,
        trainerGender: Gender.male,
        sessionDate: future,
        startTime: '07:00 AM',
        endTime: '08:00 AM',
        status: BookingStatus.confirmed,
      );
      final rescheduled = confirmed.copyWith(
        id: 'b2',
        status: BookingStatus.rescheduled,
      );
      final pending = confirmed.copyWith(
        id: 'b3',
        status: BookingStatus.pending,
      );

      expect(confirmed.isUpcoming, isTrue);
      expect(rescheduled.isUpcoming, isTrue);
      expect(pending.isUpcoming, isFalse);
      expect(pending.isPending, isTrue);
    });

    testWidgets(
      'ClientMyBookingsScreen displays newly created PENDING booking automatically',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 915));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await BookingService.instance.createBookingRequest(
          clientId: 'client_ui_1',
          clientName: 'Rohan Sharma',
          clientPhone: '+919811111111',
          trainerId: 'trainer_ui_1',
          trainerName: 'Coach Kabir',
          packageId: 'plan_1_week',
          packageName: '1 Week',
          packagePrice: 2799,
          sessionsCount: 6,
          validityDays: 7,
          sessionDate: DateTime.now().add(const Duration(days: 1)),
          startTime: '06:00 PM',
          endTime: '07:00 PM',
          workoutType: '1 Week',
          meetingLocation: 'Baner, Pune',
          workoutLocation: const {
            'addressId': 'addr_99',
            'label': 'Home',
            'area': 'Baner',
            'city': 'Pune',
          },
        );

        await tester.pumpWidget(
          const MaterialApp(
            home: ClientMyBookingsScreen(
              clientId: 'client_ui_1',
              isEmbedded: true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('My Bookings'), findsOneWidget);
        // Auto-switched to Pending tab and shows the new booking card
        expect(find.text('Coach Kabir'), findsOneWidget);
        expect(find.text('Pending Approval'), findsOneWidget);
        expect(find.text('06:00 PM - 07:00 PM'), findsOneWidget);
        expect(find.text('Baner, Pune'), findsOneWidget);
      },
    );

    test(
      'createFixedPlanBroadcastBooking fans out to trainers cleanly, hides client PII, and first trainer accept wins',
      () async {
        final created =
            await BookingService.instance.createFixedPlanBroadcastBooking(
          clientId: 'client_bc_1',
          clientName: 'Riya Sharma',
          clientPhone: '+919876543210',
          clientGender: Gender.female,
          packageId: 'pkg_7d',
          packageName: '7 Days Transformation',
          packagePrice: 2999,
          sessionsCount: 7,
          validityDays: 10,
          sessionDate: DateTime.now().add(const Duration(days: 1)),
          startTime: '07:00 AM',
          endTime: '08:00 AM',
          workoutLocation: const {
            'addressId': 'addr_home_1',
            'label': 'Home',
            'area': 'Kalyani Nagar',
            'city': 'Pune',
            'fullAddress': 'Flat 402, Sky Residency',
          },
          cityId: 'pune',
          localCandidateTrainerIds: const ['tr_a', 'tr_b'],
        );

        expect(created.isBroadcastBooking, isTrue);
        expect(created.isAwaitingTrainerAssignment, isTrue);
        expect(created.displayTrainerName, 'Finding Best Coach...');
        expect(created.status, BookingStatus.pending);

        final clientBookings =
            await FirestoreService().streamClientBookings('client_bc_1').first;
        expect(clientBookings.map((b) => b.id), contains(created.id));

        final reqsA = await BookingService.instance
            .streamTrainerFixedBroadcastRequests('tr_a')
            .first;
        final reqsB = await BookingService.instance
            .streamTrainerFixedBroadcastRequests('tr_b')
            .first;

        expect(reqsA.length, 1);
        expect(reqsB.length, 1);
        expect(reqsA.first.packageName, '7 Days Transformation');
        expect(reqsA.first.publicAreaLabel, 'Kalyani Nagar, Pune');

        final combinedPublicText = [
          reqsA.first.publicAreaLabel,
          reqsA.first.area,
          reqsA.first.city,
          reqsA.first.meetingLocation,
          reqsA.first.notes ?? '',
        ].join(' ');
        expect(combinedPublicText, isNot(contains('Riya')));
        expect(combinedPublicText, isNot(contains('Flat 402')));
        expect(combinedPublicText, isNot(contains('9876543210')));

        await BookingService.instance.respondFixedPlanBroadcastBooking(
          bookingId: created.id,
          action: 'ACCEPT',
          trainerId: 'tr_a',
          trainerName: 'Coach Meera',
          trainerGender: Gender.female,
        );

        final updatedBooking =
            await FirestoreService().streamBooking(created.id).first;
        expect(updatedBooking, isNotNull);
        expect(
          updatedBooking!.status,
          AuthConfig.onlinePaymentsEnabled
              ? BookingStatus.reserved
              : BookingStatus.confirmed,
        );
        expect(
          updatedBooking.paymentStatus,
          AuthConfig.onlinePaymentsEnabled
              ? PaymentStatus.pending
              : PaymentStatus.payAfterSession,
        );
        expect(updatedBooking.trainerId, 'tr_a');
        expect(updatedBooking.trainerName, 'Coach Meera');

        final reqsBAfter = await BookingService.instance
            .streamTrainerFixedBroadcastRequests('tr_b')
            .first;
        expect(reqsBAfter, isEmpty);

        await expectLater(
          BookingService.instance.respondFixedPlanBroadcastBooking(
            bookingId: created.id,
            action: 'ACCEPT',
            trainerId: 'tr_b',
            trainerName: 'Coach Sanya',
            trainerGender: Gender.female,
          ),
          throwsA(isA<AuthException>()),
        );
      },
    );

    testWidgets(
      'ClientPlanBookingFlowScreen navigates Step 1 -> Step 2 -> Step 3 and broadcasts booking to confirmation screen',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: ClientPlanBookingFlowScreen(
              clientId: 'client_flow_1',
              clientGender: Gender.male,
              cityId: 'pune',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Choose Plan'), findsOneWidget);
        final step1Cta = find.textContaining('Continue ·');
        expect(step1Cta, findsOneWidget);
        await tester.tap(step1Cta);
        await tester.pumpAndSettle();

        expect(find.text('Select Day & Time'), findsOneWidget);
        final step2Cta = find.text('Review & Send Request');
        expect(step2Cta, findsOneWidget);
        await tester.tap(step2Cta);
        await tester.pumpAndSettle();

        expect(find.text('Confirm & Broadcast'), findsOneWidget);

        // Verify returning to Step 2 and re-entering Step 3 never throws "Stream has already been listened to"
        await tester.tap(find.text('Edit'));
        await tester.pumpAndSettle();
        expect(find.text('Select Day & Time'), findsOneWidget);
        await tester.tap(find.text('Review & Send Request'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Confirm & Broadcast'), findsOneWidget);

        final step3Cta = find.text(
          AuthConfig.onlinePaymentsEnabled
              ? 'Send Booking Request to Coaches'
              : 'Pay After Session · Send Request',
        );
        expect(step3Cta, findsOneWidget);
        await tester.ensureVisible(step3Cta);
        await tester.pumpAndSettle();
        await tester.tap(step3Cta);
        // Pump async submission + page transition without waiting 15 minutes
        // for ClientBookingConfirmationScreen's 1-second countdown timer.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 450));

        expect(tester.takeException(), isNull);
        expect(find.text('Request Sent to All Coaches'), findsOneWidget);

        final savedBookings =
            BookingService.instance.bookingsForClient('client_flow_1');
        expect(savedBookings.length, 1);
        expect(savedBookings.first.isBroadcastBooking, isTrue);
        expect(savedBookings.first.isAwaitingTrainerAssignment, isTrue);
      },
    );

    test(
      'BroadcastBookingRequestModel.fromMap falls back bookingId to doc id for Spark fixed_broadcasts docs',
      () {
        final model = BroadcastBookingRequestModel.fromMap(
          {
            'clientId': 'client_spark_1',
            'trainerId': '',
            'status': 'PENDING',
            'packageId': 'pkg_7d',
            'packageName': '7 Days Transformation',
            'packagePrice': 2999,
            'sessionsCount': 7,
            'validityDays': 10,
            'startTime': '07:00 AM',
            'endTime': '08:00 AM',
            'area': 'Kalyani Nagar',
            'city': 'Pune',
          },
          id: 'book_spark_123',
        );

        expect(model.id, 'book_spark_123');
        expect(model.bookingId, 'book_spark_123');
        expect(model.publicAreaLabel, 'Kalyani Nagar, Pune');
      },
    );

    test(
      'streamBookingsForTrainer isolates claimed First Coach Wins booking to the winning coach only',
      () async {
        final created =
            await BookingService.instance.createFixedPlanBroadcastBooking(
          clientId: 'client_sync_1',
          clientName: 'Riya Deshmukh',
          clientPhone: '+919800000099',
          clientGender: Gender.female,
          packageId: 'plan_1_month',
          packageName: '1 Month',
          packagePrice: 10799,
          sessionsCount: 26,
          validityDays: 30,
          sessionDate: DateTime.now().add(const Duration(days: 2)),
          startTime: '07:00 AM',
          endTime: '08:00 AM',
          workoutLocation: const {
            'addressId': 'addr_sync',
            'label': 'Home',
            'area': 'Kalyani Nagar',
            'city': 'Pune',
          },
          cityId: 'city_pune',
          localCandidateTrainerIds: const ['tr_win', 'tr_lose'],
        );

        await BookingService.instance.respondFixedPlanBroadcastBooking(
          bookingId: created.id,
          action: 'ACCEPT',
          trainerId: 'tr_win',
          trainerName: 'Coach Nisha',
          trainerGender: Gender.female,
        );

        final winningTrainerBookings =
            await BookingService.instance.streamBookingsForTrainer('tr_win').first;
        final losingTrainerBookings =
            await BookingService.instance.streamBookingsForTrainer('tr_lose').first;

        expect(winningTrainerBookings.length, 1);
        expect(winningTrainerBookings.first.id, created.id);
        expect(
          winningTrainerBookings.first.status,
          AuthConfig.onlinePaymentsEnabled
              ? BookingStatus.reserved
              : BookingStatus.confirmed,
        );
        expect(losingTrainerBookings, isEmpty);
      },
    );

    test(
      'First Coach Wins Pay-After-Session confirms RESERVED broadcast cleanly',
      () async {
        final created =
            await BookingService.instance.createFixedPlanBroadcastBooking(
          clientId: 'client_pas_1',
          clientName: 'Riya Deshmukh',
          clientPhone: '+919800000099',
          clientGender: Gender.female,
          packageId: 'plan_7_days',
          packageName: '7 Days Transformation',
          packagePrice: 2999,
          sessionsCount: 7,
          validityDays: 10,
          sessionDate: DateTime.now().add(const Duration(days: 2)),
          startTime: '07:00 AM',
          endTime: '08:00 AM',
          workoutLocation: const {
            'addressId': 'addr_pas',
            'label': 'Home',
            'area': 'Kalyani Nagar',
            'city': 'Pune',
          },
          cityId: 'city_pune',
          localCandidateTrainerIds: const ['tr_win'],
        );

        await BookingService.instance.respondFixedPlanBroadcastBooking(
          bookingId: created.id,
          action: 'ACCEPT',
          trainerId: 'tr_win',
          trainerName: 'Coach Nisha',
          trainerGender: Gender.female,
        );

        final confirmed =
            await BookingService.instance.confirmBookingPayAfterSession(
          bookingId: created.id,
        );

        expect(confirmed.status, BookingStatus.confirmed);
        expect(confirmed.paymentStatus, PaymentStatus.payAfterSession);
        expect(confirmed.hasClientPaid, isTrue);

        final clientBookings =
            await FirestoreService().streamClientBookings('client_pas_1').first;
        final trainerBookings =
            await BookingService.instance.streamBookingsForTrainer('tr_win').first;
        expect(clientBookings.first.status, BookingStatus.confirmed);
        expect(
          clientBookings.first.paymentStatus,
          PaymentStatus.payAfterSession,
        );
        expect(trainerBookings.first.status, BookingStatus.confirmed);
      },
    );

    test(
      'Direct Specific Coach request lifecycle syncs across client and trainer streams',
      () async {
        final direct = await BookingService.instance.createBookingRequest(
          clientId: 'client_dir_1',
          clientName: 'Kabir Mehta',
          clientPhone: '+919811112222',
          trainerId: 'tr_dir_1',
          trainerName: 'Coach Arjun',
          trainerPhotoUrl: '',
          packageId: 'custom_1_session',
          packageName: 'Custom Session',
          packagePrice: 1299,
          sessionsCount: 1,
          validityDays: 7,
          sessionDate: DateTime.now().add(const Duration(days: 1)),
          startTime: '06:00 PM',
          endTime: '07:00 PM',
          workoutType: 'Strength Training',
          meetingLocation: 'Baner, Pune',
          workoutLocation: const {
            'addressId': 'addr_dir',
            'label': 'Home',
            'area': 'Baner',
            'city': 'Pune',
          },
          clientGender: Gender.male,
          trainerGender: Gender.male,
        );

        await BookingService.instance.acceptBooking(direct.id);
        final confirmed =
            await BookingService.instance.confirmBookingPayAfterSession(
          bookingId: direct.id,
        );

        expect(confirmed.status, BookingStatus.confirmed);
        expect(confirmed.paymentStatus, PaymentStatus.payAfterSession);

        final clientBookings =
            await FirestoreService().streamClientBookings('client_dir_1').first;
        final trainerBookings =
            await BookingService.instance.streamBookingsForTrainer('tr_dir_1').first;

        expect(clientBookings.length, 1);
        expect(clientBookings.first.status, BookingStatus.confirmed);
        expect(trainerBookings.length, 1);
        expect(trainerBookings.first.status, BookingStatus.confirmed);
      },
    );

    testWidgets(
      'ClientBookingConfirmationScreen shows Pay After Session CTA when online payments disabled',
      (tester) async {
        expect(AuthConfig.onlinePaymentsEnabled, isFalse);

        final reserved = BookingModel(
          id: 'book_ui_pas_1',
          clientId: 'client_ui_pas',
          clientName: 'Riya Deshmukh',
          trainerId: 'tr_win',
          trainerName: 'Coach Nisha',
          clientGender: Gender.female,
          trainerGender: Gender.female,
          sessionDate: DateTime.now().add(const Duration(days: 2)),
          startTime: '07:00 AM',
          endTime: '08:00 AM',
          packageId: 'plan_7_days',
          packageName: '7 Days Transformation',
          packagePrice: 2999,
          sessionsCount: 7,
          validityDays: 10,
          workoutType: '7 Days Transformation',
          meetingLocation: 'Kalyani Nagar, Pune',
          status: BookingStatus.reserved,
          paymentStatus: PaymentStatus.pending,
          expiresAt: DateTime.now().add(const Duration(minutes: 15)),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: ClientBookingConfirmationScreen(booking: reserved),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        expect(tester.takeException(), isNull);
        expect(
          find.text('Confirm Booking (Pay After Session)'),
          findsOneWidget,
        );
        expect(find.text('Pay ₹2999 & Confirm'), findsNothing);
      },
    );
  });
}
