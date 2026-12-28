import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trainuspro/core/utils/stream_helpers.dart';
import 'package:trainuspro/features/client/presentation/screens/client_plan_booking_flow_screen.dart';
import 'package:trainuspro/services/auth_service.dart';
import 'package:trainuspro/services/chat_service.dart';
import 'package:trainuspro/services/client_address_service.dart';
import 'package:trainuspro/services/firestore_service.dart';
import 'package:trainuspro/services/review_service.dart';
import 'package:trainuspro/services/support_service.dart';
import 'package:trainuspro/shared/models/user_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('createReplayBroadcastStream & replay helpers', () {
    test('supports sequential listen -> cancel -> re-listen with replay and cleanup', () async {
      int factoryCalls = 0;
      int cancels = 0;
      late StreamController<String> activeUpstream;

      final stream = createReplayBroadcastStream<String>(() {
        factoryCalls++;
        activeUpstream = StreamController<String>(
          onCancel: () {
            cancels++;
          },
        );
        return activeUpstream.stream;
      });

      final firstEvents = <String>[];
      final sub1 = stream.listen(firstEvents.add);
      expect(factoryCalls, 1);

      activeUpstream.add('coach-a');
      await pumpEventQueue();
      expect(firstEvents, ['coach-a']);

      await sub1.cancel();
      expect(cancels, 1);

      // Re-listening after unmount must replay last value AND re-attach upstream
      final secondEvents = <String>[];
      final sub2 = stream.listen(secondEvents.add);
      await pumpEventQueue();
      expect(factoryCalls, 2);
      expect(secondEvents, ['coach-a']);

      activeUpstream.add('coach-b');
      await pumpEventQueue();
      expect(secondEvents, ['coach-a', 'coach-b']);

      await sub2.cancel();
      expect(cancels, 2);
    });

    test('supports concurrent listeners with a single shared upstream subscription', () async {
      int factoryCalls = 0;
      late StreamController<int> upstream;

      final stream = createReplayBroadcastStream<int>(() {
        factoryCalls++;
        upstream = StreamController<int>();
        return upstream.stream;
      });

      final list1 = <int>[];
      final list2 = <int>[];

      final sub1 = stream.listen(list1.add);
      upstream.add(10);
      await pumpEventQueue();

      final sub2 = stream.listen(list2.add);
      upstream.add(20);
      await pumpEventQueue();

      expect(factoryCalls, 1);
      expect(list1, [10, 20]);
      expect(list2, [10, 20]);

      await sub1.cancel();
      await sub2.cancel();
    });

    test('replayValueStream and replayErrorStream support repeated listens', () async {
      final valueStream = replayValueStream<String>('ok');
      expect(await valueStream.first, 'ok');
      expect(await valueStream.first, 'ok');

      final values = <String>[];
      final sub1 = valueStream.listen(values.add);
      final sub2 = valueStream.listen(values.add);
      await pumpEventQueue();
      expect(values, ['ok', 'ok']);
      await sub1.cancel();
      await sub2.cancel();

      final errStream = replayErrorStream<String>(StateError('boom'));
      await expectLater(errStream.first, throwsStateError);
      await expectLater(errStream.first, throwsStateError);
    });

    test('service offline streams support repeated listens without Bad state errors', () async {
      final trainersStream = FirestoreService().streamApprovedTrainersDisplay(
        clientGender: Gender.male,
      );
      expect(await trainersStream.first, isEmpty);
      expect(await trainersStream.first, isEmpty);

      final plansStream = FirestoreService().streamPlatformTrainingPlans();
      expect(await plansStream.first, isNotEmpty);
      expect(await plansStream.first, isNotEmpty);

      final userStream = AuthService().currentUserProfileStream;
      expect(await userStream.first, isNull);
      expect(await userStream.first, isNull);

      final addrStream = ClientAddressService().streamAddresses('c1');
      expect(await addrStream.first, isEmpty);
      expect(await addrStream.first, isEmpty);

      final unreadStream = ChatService().streamClientTotalUnreadCount('c1');
      expect(await unreadStream.first, 0);
      expect(await unreadStream.first, 0);

      final ticketsStream = SupportService().streamClientTickets('c1');
      expect(await ticketsStream.first, isEmpty);
      expect(await ticketsStream.first, isEmpty);

      final reviewsStream = ReviewService().streamTrainerReviews('t1');
      expect(await reviewsStream.first, isEmpty);
      expect(await reviewsStream.first, isEmpty);
    });
  });

  group('ClientPlanBookingFlowScreen step navigation regression', () {
    testWidgets(
      'navigating Step 1 -> Step 2 -> Step 3 -> Edit -> Step 3 never throws Stream already listened to',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 915));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(
            home: ClientPlanBookingFlowScreen(
              clientGender: Gender.male,
              clientId: 'test_client_1',
              cityId: 'city_1',
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Step 1: Choose Plan
        expect(find.text('Choose Plan'), findsOneWidget);
        await tester.tap(find.text('1 Day'));
        await tester.pumpAndSettle();

        await tester.tap(find.textContaining('Continue'));
        await tester.pumpAndSettle();

        // Step 2: Select Day & Time
        expect(find.text('Select Day & Time'), findsOneWidget);
        await tester.tap(find.text('Review & Send Request'));
        await tester.pumpAndSettle();

        // Step 3: Confirm & Broadcast (first mount of _trainersStream)
        expect(find.text('Confirm & Broadcast'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Tap Edit to unmount Step 3 and go back to Step 2
        await tester.tap(find.text('Edit'));
        await tester.pumpAndSettle();
        expect(find.text('Select Day & Time'), findsOneWidget);

        // Return to Step 3 (remounts StreamBuilder on the SAME _trainersStream)
        await tester.tap(find.text('Review & Send Request'));
        await tester.pumpAndSettle();
        expect(find.text('Confirm & Broadcast'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Navigate all the way back to Step 1 (_plansStream remount) and forward again
        await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
        await tester.pumpAndSettle();
        expect(find.text('Choose Plan'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.textContaining('Continue'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Review & Send Request'));
        await tester.pumpAndSettle();
        expect(find.text('Confirm & Broadcast'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
