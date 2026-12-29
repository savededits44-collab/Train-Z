import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trainuspro/core/config/auth_config.dart';
import 'package:trainuspro/features/client/presentation/screens/client_login_screen.dart';
import 'package:trainuspro/features/client/presentation/screens/client_register_screen.dart';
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

    test('validateServiceAreaStatic, validateBioStatic, and validatePreferredRateStatic enforce clean bounds', () {
      expect(TrainerAuthController.validateServiceAreaStatic(''), isNotNull);
      expect(TrainerAuthController.validateServiceAreaStatic('Kalyani Nagar, Pune'), isNull);

      expect(TrainerAuthController.validateBioStatic('Too short'), isNotNull);
      expect(
        TrainerAuthController.validateBioStatic('Certified strength and fat loss coach with 4 years exp.'),
        isNull,
      );

      expect(TrainerAuthController.validatePreferredRateStatic(''), isNull);
      expect(TrainerAuthController.validatePreferredRateStatic('150'), isNotNull);
      expect(TrainerAuthController.validatePreferredRateStatic('9000'), isNotNull);
      expect(TrainerAuthController.validatePreferredRateStatic('800'), isNull);
    });

    testWidgets('TrainerRegisterScreen walks through 3-step Hybrid onboarding cleanly on 360px screen', (tester) async {
      tester.view.physicalSize = const Size(360, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Verify missing selfie shows validation notice before proceeding
      await tester.pumpWidget(
        const MaterialApp(home: TrainerRegisterScreen()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Coach Selfie *'), findsOneWidget);
      expect(find.text('Take Selfie'), findsOneWidget);
      expect(find.text('Gallery'), findsOneWidget);

      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Please take a coach selfie or choose a photo — clients see it with your profile.',
        ),
        findsOneWidget,
      );

      // Pump fresh widget with a provided selfie image and verify full 3-step Hybrid flow
      await tester.pumpWidget(
        const MaterialApp(
          home: TrainerRegisterScreen(
            key: ValueKey('with-selfie'),
            initialSelfiePath: 'test_selfie.png',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Step 1 visible (Profile, Phone, Age, Exp, Bio, Gender)
      expect(find.text('Step 1 of 3'), findsOneWidget);
      expect(find.text('Sign Up with Google'), findsNothing);
      expect(find.text('Added'), findsOneWidget);

      final step1Fields = find.byType(TextFormField);
      expect(step1Fields, findsNWidgets(5));
      await tester.enterText(step1Fields.at(0), 'Ayan Shaikh');
      await tester.enterText(step1Fields.at(1), '9876543210');
      await tester.enterText(step1Fields.at(2), '25');
      await tester.enterText(step1Fields.at(3), '4');
      await tester.enterText(
        step1Fields.at(4),
        'Strength and fat-loss home coach with structured plans.',
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Male'));
      await tester.tap(find.text('Male'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Step 2 visible (Service Area, Specialties, Schedule, Hybrid Pricing)
      expect(find.text('Step 2 of 3'), findsOneWidget);
      expect(find.text('Working Area & City'), findsOneWidget);
      expect(find.text('Your Specialties'), findsOneWidget);
      expect(find.text('Working Days'), findsOneWidget);
      expect(find.text('Working Hours'), findsOneWidget);
      expect(find.text('Hybrid Pricing & Fixed Plans'), findsOneWidget);

      final step2Fields = find.byType(TextFormField);
      expect(step2Fields, findsNWidgets(2));
      await tester.enterText(step2Fields.at(0), 'Kalyani Nagar, Pune');
      await tester.ensureVisible(find.text('₹700'));
      await tester.tap(find.text('₹700'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Review & Preview'));
      await tester.tap(find.text('Review & Preview'));
      await tester.pumpAndSettle();

      // Step 3 visible (Hybrid Model Guide + Preview + Submit)
      expect(find.text('Step 3 of 3'), findsOneWidget);
      expect(find.text('TRAIN Z HYBRID MODEL'), findsOneWidget);
      expect(find.text('CLIENT-FACING PREVIEW'), findsOneWidget);
      expect(find.text('Ayan Shaikh'), findsOneWidget);
      expect(find.text('Kalyani Nagar, Pune'), findsOneWidget);
      expect(find.text('₹700 / session req.'), findsOneWidget);
      expect(tester.takeException(), isNull);

      if (AuthConfig.googleOnlyMode) {
        expect(find.text('Submit Application with Google'), findsOneWidget);
        expect(find.byType(TextFormField), findsNothing);
      } else {
        expect(find.text('Sign Up with Google'), findsOneWidget);
        expect(find.text('OR CREATE ACCOUNT'), findsOneWidget);
        expect(find.text('Select Trainer Category'), findsOneWidget);
      }
    });

    testWidgets('Client Google-only screens render cleanly without overflow on 360px screen', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: ClientLoginScreen()));
      await tester.pumpAndSettle();

      if (AuthConfig.googleOnlyMode) {
        expect(find.text('ONE-TAP GOOGLE ACCESS'), findsOneWidget);
        expect(find.text('Continue with Google'), findsOneWidget);
        expect(find.byType(TextFormField), findsNothing);
      }

      await tester.pumpWidget(const MaterialApp(home: ClientRegisterScreen()));
      await tester.pumpAndSettle();

      if (AuthConfig.googleOnlyMode) {
        expect(find.text('EXPRESS GOOGLE ONBOARDING'), findsOneWidget);
        expect(find.text('Continue with Google'), findsOneWidget);
        expect(find.byType(TextFormField), findsNothing);
      }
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
