import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trainuspro/core/config/auth_config.dart';
import 'package:trainuspro/features/trainer/presentation/screens/trainer_login_screen.dart';
import 'package:trainuspro/features/trainer/presentation/screens/trainer_register_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TrainerLoginScreen Tests', () {
    testWidgets('Renders portal UI matching AuthConfig.googleOnlyMode and navigates to Apply to Join', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: TrainerLoginScreen()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Welcome Back,\nCoach.'), findsOneWidget);

      if (AuthConfig.googleOnlyMode) {
        expect(find.text('GOOGLE COACH ACCESS'), findsOneWidget);
        expect(find.text('Continue with Google'), findsOneWidget);
        expect(find.byType(TextFormField), findsNothing);
      } else {
        expect(find.text('Log In to Trainer Portal'), findsOneWidget);
        expect(find.text('Log In with Google'), findsOneWidget);
        expect(find.text('Forgot Password?'), findsOneWidget);

        await tester.tap(find.text('Log In to Trainer Portal'));
        await tester.pumpAndSettle();
        expect(find.text('Email address is required.'), findsOneWidget);

        await tester.enterText(find.byType(TextFormField).first, 'coach@trainz.app');
        await tester.tap(find.text('Log In to Trainer Portal'));
        await tester.pumpAndSettle();
        expect(find.text('Password is required.'), findsOneWidget);
      }

      // Tap Apply to Join -> TrainerRegisterScreen
      await tester.ensureVisible(find.text('Apply to Join'));
      await tester.tap(find.text('Apply to Join'));
      await tester.pumpAndSettle();
      expect(find.byType(TrainerRegisterScreen), findsOneWidget);
    });
  });
}
