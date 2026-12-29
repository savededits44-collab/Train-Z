import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trainuspro/features/trainer/presentation/screens/trainer_register_screen.dart';
import 'package:trainuspro/screens/onboarding/get_in_screen.dart';
import 'package:trainuspro/services/unified_auth_resolver.dart';
import 'package:trainuspro/shared/models/client_profile_model.dart';
import 'package:trainuspro/shared/models/trainer_profile_model.dart';
import 'package:trainuspro/shared/models/user_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('resolveUnifiedAuthResolution (OLD vs NEW Google check)', () {
    test('brand-new Google account without profile resolves to pickRole', () {
      final res = resolveUnifiedAuthResolution(
        userModel: null,
        clientProfile: null,
        trainerProfile: null,
      );
      expect(res.step, UnifiedAuthNextStep.pickRole);
      expect(res.isExistingCompleteUser, isFalse);
    });

    test('complete OLD Client with address goes straight to clientHome', () {
      const user = UserModel(
        uid: 'c1',
        email: 'c1@gmail.com',
        displayName: 'Aarav Patel',
        role: UserRole.client,
        gender: Gender.male,
        age: 26,
      );
      const profile = ClientProfileModel(
        uid: 'c1',
        age: 26,
        preferredWorkoutTime: '07:00 AM',
      );
      final res = resolveUnifiedAuthResolution(
        userModel: user,
        clientProfile: profile,
        trainerProfile: null,
        hasSavedClientAddress: true,
      );
      expect(res.step, UnifiedAuthNextStep.clientHome);
      expect(res.isExistingCompleteUser, isTrue);
    });

    test('complete OLD Client without saved address goes to clientLocationSetup', () {
      const user = UserModel(
        uid: 'c2',
        email: 'c2@gmail.com',
        displayName: 'Meera Joshi',
        role: UserRole.client,
        gender: Gender.female,
        age: 29,
      );
      const profile = ClientProfileModel(
        uid: 'c2',
        age: 29,
        preferredWorkoutTime: 'Evening (6 PM - 10 PM)',
      );
      final res = resolveUnifiedAuthResolution(
        userModel: user,
        clientProfile: profile,
        trainerProfile: null,
        hasSavedClientAddress: false,
      );
      expect(res.step, UnifiedAuthNextStep.clientLocationSetup);
    });

    test('incomplete Client missing details goes to clientProfileSetup', () {
      const user = UserModel(
        uid: 'c3',
        email: 'c3@gmail.com',
        displayName: 'New User',
        role: UserRole.client,
      );
      const profile = ClientProfileModel(uid: 'c3');
      final res = resolveUnifiedAuthResolution(
        userModel: user,
        clientProfile: profile,
        trainerProfile: null,
      );
      expect(res.step, UnifiedAuthNextStep.clientProfileSetup);
    });

    test('OLD Trainer routes accurately by verification status', () {
      const user = UserModel(
        uid: 't1',
        email: 'coach@gmail.com',
        displayName: 'Coach Kabir',
        role: UserRole.trainer,
      );

      final approvedRes = resolveUnifiedAuthResolution(
        userModel: user,
        clientProfile: null,
        trainerProfile: const TrainerProfileModel(
          uid: 't1',
          fullName: 'Coach Kabir',
          verificationStatus: TrainerVerificationStatus.approved,
          workingDays: ['MON', 'WED', 'FRI'],
          workingHours: '06:00 AM - 09:00 PM',
        ),
      );
      expect(approvedRes.step, UnifiedAuthNextStep.trainerApprovedDashboard);

      final pendingRes = resolveUnifiedAuthResolution(
        userModel: user,
        clientProfile: null,
        trainerProfile: const TrainerProfileModel(
          uid: 't1',
          fullName: 'Coach Kabir',
          verificationStatus: TrainerVerificationStatus.pending,
          workingDays: ['MON', 'WED'],
          workingHours: '07:00 AM - 11:00 AM',
        ),
      );
      expect(pendingRes.step, UnifiedAuthNextStep.trainerPendingApproval);

      final rejectedRes = resolveUnifiedAuthResolution(
        userModel: user,
        clientProfile: null,
        trainerProfile: const TrainerProfileModel(
          uid: 't1',
          fullName: 'Coach Kabir',
          verificationStatus: TrainerVerificationStatus.rejected,
        ),
      );
      expect(rejectedRes.step, UnifiedAuthNextStep.trainerRejected);

      final incompleteRes = resolveUnifiedAuthResolution(
        userModel: user,
        clientProfile: null,
        trainerProfile: null,
      );
      expect(incompleteRes.step, UnifiedAuthNextStep.trainerOnboarding);
    });

    test('suspended and admin accounts are blocked cleanly', () {
      final suspendedRes = resolveUnifiedAuthResolution(
        userModel: const UserModel(
          uid: 's1',
          email: 's1@gmail.com',
          role: UserRole.client,
          status: UserStatus.suspended,
        ),
        clientProfile: null,
        trainerProfile: null,
      );
      expect(suspendedRes.step, UnifiedAuthNextStep.suspended);

      final adminRes = resolveUnifiedAuthResolution(
        userModel: const UserModel(
          uid: 'a1',
          email: 'admin@trainz.app',
          role: UserRole.admin,
        ),
        clientProfile: null,
        trainerProfile: null,
      );
      expect(adminRes.step, UnifiedAuthNextStep.adminBlocked);
    });
  });

  group('Unified GetInScreen & Onboarding UI', () {
    testWidgets('GetInScreen renders single Get In flow without overflow on 360px screen', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: GetInScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Train Better.\nGet In.'), findsOneWidget);
      expect(find.text('Home Workouts.\nVerified Coaches.'), findsOneWidget);
      expect(find.text('Get In with Google'), findsOneWidget);
      expect(find.text('Sign Up'), findsNothing);
      expect(find.text('Log In'), findsNothing);
      expect(find.byType(TextFormField), findsNothing);
    });

    testWidgets('TrainerRegisterScreen(fromUnifiedGetIn: true) shows direct Submit Coach Application on Step 3', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: TrainerRegisterScreen(
            fromUnifiedGetIn: true,
            initialSelfiePath: 'test_selfie.png',
          ),
        ),
      );
      await tester.pumpAndSettle();

      final step1Fields = find.byType(TextFormField);
      await tester.enterText(step1Fields.at(0), 'Ayan Shaikh');
      await tester.enterText(step1Fields.at(1), '9876543210');
      await tester.enterText(step1Fields.at(2), '25');
      await tester.enterText(step1Fields.at(3), '4');
      await tester.enterText(
        step1Fields.at(4),
        'Dedicated personal home trainer for fat loss and strength.',
      );
      await tester.tap(find.text('Male'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      final step2Fields = find.byType(TextFormField);
      await tester.enterText(step2Fields.at(0), 'Kalyani Nagar, Pune');
      await tester.ensureVisible(find.text('Review & Preview'));
      await tester.tap(find.text('Review & Preview'));
      await tester.pumpAndSettle();

      expect(find.text('Step 3 of 3'), findsOneWidget);
      expect(find.text('Submit Coach Application'), findsOneWidget);
      expect(find.text('Log in'), findsNothing);
    });
  });
}
