import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trainuspro/features/client/client_feature.dart';
import 'package:trainuspro/features/trainer/trainer_feature.dart';
import 'package:trainuspro/screens/onboarding/role_auth_choice_screen.dart';
import 'package:trainuspro/screens/onboarding/role_selection_screen.dart';
import 'package:trainuspro/shared/models/user_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RoleSelectionScreen -> RoleAuthChoiceScreen flow', () {
    testWidgets('Client selection opens RoleAuthChoiceScreen and navigates to ClientRegisterScreen & ClientLoginScreen', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: RoleSelectionScreen()),
      );
      await tester.pumpAndSettle();

      // Default is Client/Athlete; tap Continue
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      expect(find.byType(RoleAuthChoiceScreen), findsOneWidget);
      expect(find.text('CLIENT'), findsOneWidget);
      expect(find.text('Sign Up'), findsOneWidget);
      expect(find.text('Log In'), findsOneWidget);

      // Tap Sign Up -> ClientRegisterScreen
      await tester.tap(find.text('Sign Up'));
      await tester.pumpAndSettle();
      expect(find.byType(ClientRegisterScreen), findsOneWidget);

      // Go back to RoleAuthChoiceScreen
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      expect(find.byType(RoleAuthChoiceScreen), findsOneWidget);

      // Tap Log In -> ClientLoginScreen
      await tester.tap(find.text('Log In'));
      await tester.pumpAndSettle();
      expect(find.byType(ClientLoginScreen), findsOneWidget);
    });

    testWidgets('Trainer selection opens RoleAuthChoiceScreen and navigates to TrainerRegisterScreen & TrainerLoginScreen', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(home: RoleSelectionScreen()),
      );
      await tester.pumpAndSettle();

      // Select Personal Trainer and tap Continue
      await tester.tap(find.text('Personal Trainer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      final choiceFinder = find.byType(RoleAuthChoiceScreen);
      expect(choiceFinder, findsOneWidget);
      expect(tester.widget<RoleAuthChoiceScreen>(choiceFinder).role, UserRole.trainer);
      expect(find.text('TRAINER'), findsOneWidget);

      // Tap Sign Up -> TrainerRegisterScreen
      await tester.tap(find.text('Sign Up'));
      await tester.pumpAndSettle();
      expect(find.byType(TrainerRegisterScreen), findsOneWidget);

      // Go back to RoleAuthChoiceScreen
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      expect(find.byType(RoleAuthChoiceScreen), findsOneWidget);

      // Tap Log In -> TrainerLoginScreen
      await tester.tap(find.text('Log In'));
      await tester.pumpAndSettle();
      expect(find.byType(TrainerLoginScreen), findsOneWidget);
    });
  });
}
