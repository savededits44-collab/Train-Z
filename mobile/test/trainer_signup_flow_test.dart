import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trainuspro/features/trainer/controllers/trainer_auth_controller.dart';
import 'package:trainuspro/features/trainer/presentation/screens/trainer_category_selection_screen.dart';
import 'package:trainuspro/features/trainer/presentation/screens/trainer_register_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Trainer 2-Step Sign-Up Flow', () {
    test('validatePreSignupInfoStatic enforces name, age >= 18, and valid experience', () {
      expect(
        TrainerAuthController.validatePreSignupInfoStatic(
          name: 'Ayan Shaikh',
          ageText: '16',
          experienceText: '2',
        ),
        isNotNull,
      );

      expect(
        TrainerAuthController.validatePreSignupInfoStatic(
          name: 'Ayan Shaikh',
          ageText: '24',
          experienceText: '-1',
        ),
        isNotNull,
      );

      expect(
        TrainerAuthController.validatePreSignupInfoStatic(
          name: 'Ayan Shaikh',
          ageText: '24',
          experienceText: '3.5',
        ),
        isNull,
      );
    });

    testWidgets('TrainerRegisterScreen asks Name, Age, Experience first, then Google Sign-Up or Create Account', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: TrainerRegisterScreen()),
      );
      await tester.pumpAndSettle();

      // Step 1 visible
      expect(find.text('STEP 1 OF 2'), findsOneWidget);
      expect(find.text('Sign Up with Google'), findsNothing);

      // Enter Name, Age, Experience
      final fields = find.byType(TextFormField);
      expect(fields, findsNWidgets(3));
      await tester.enterText(fields.at(0), 'Ayan Shaikh');
      await tester.enterText(fields.at(1), '25');
      await tester.enterText(fields.at(2), '4');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Step 2 visible: Google Sign-Up + Email/Password Create Account
      expect(find.text('STEP 2 OF 2'), findsOneWidget);
      expect(find.text('Sign Up with Google'), findsOneWidget);
      expect(find.text('OR CREATE ACCOUNT'), findsOneWidget);
      expect(find.text('Select Trainer Category'), findsOneWidget);
    });

    testWidgets('TrainerCategorySelectionScreen renders without horizontal overflow on 360px screen', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: TrainerCategorySelectionScreen(
            fullName: 'Ayan Shaikh',
            email: 'ayan@trainz.app',
            phoneNumber: '+919876543210',
            password: 'password123',
            confirmPassword: 'password123',
            age: 25,
            initialExperienceYears: 4.0,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Select Trainer Category.'), findsOneWidget);
      expect(find.text('Professional Trainer'), findsOneWidget);
      expect(find.text('Coming Soon'), findsOneWidget);
    });
  });
}
