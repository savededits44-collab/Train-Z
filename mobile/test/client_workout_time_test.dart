import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trainuspro/features/client/presentation/screens/client_register_screen.dart';
import 'package:trainuspro/features/client/presentation/widgets/client_workout_time_selector.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ClientWorkoutTimeSelector', () {
    test('formatTimeOfDay formats AM/PM and edge hours properly', () {
      expect(
        ClientWorkoutTimeSelector.formatTimeOfDay(const TimeOfDay(hour: 0, minute: 5)),
        '12:05 AM',
      );
      expect(
        ClientWorkoutTimeSelector.formatTimeOfDay(const TimeOfDay(hour: 6, minute: 30)),
        '6:30 AM',
      );
      expect(
        ClientWorkoutTimeSelector.formatTimeOfDay(const TimeOfDay(hour: 12, minute: 0)),
        '12:00 PM',
      );
      expect(
        ClientWorkoutTimeSelector.formatTimeOfDay(const TimeOfDay(hour: 19, minute: 45)),
        '7:45 PM',
      );
    });

    testWidgets('renders preset slots without overflow on 360px screen and notifies selection', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? selected;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(20),
              child: StatefulBuilder(
                builder: (context, setState) {
                  return ClientWorkoutTimeSelector(
                    selectedTime: selected,
                    onTimeSelected: (time) => setState(() => selected = time),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Preferred Workout Time *'), findsOneWidget);
      expect(find.text('Morning'), findsOneWidget);
      expect(find.text('Midday'), findsOneWidget);
      expect(find.text('Afternoon'), findsOneWidget);
      expect(find.text('Evening'), findsOneWidget);
      expect(find.text('Or pick an exact workout time'), findsOneWidget);

      await tester.tap(find.text('Evening'));
      await tester.pumpAndSettle();
      expect(selected, 'Evening (6 PM - 10 PM)');
    });

    testWidgets('displays custom exact time cleanly when selected', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ClientWorkoutTimeSelector(
              selectedTime: '6:30 AM',
              onTimeSelected: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Exact Time: 6:30 AM'), findsOneWidget);
      expect(find.text('Change'), findsOneWidget);
    });

    testWidgets('ClientRegisterScreen includes Preferred Workout Time selector', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: ClientRegisterScreen()));
      await tester.pumpAndSettle();

      expect(find.byType(ClientWorkoutTimeSelector), findsOneWidget);
      expect(find.text('Preferred Workout Time *'), findsOneWidget);
    });
  });
}
