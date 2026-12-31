import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trainuspro/features/client/presentation/screens/client_account_deletion_screen.dart';
import 'package:trainuspro/screens/trainer/trainer_account_deletion_screen.dart';
import 'package:trainuspro/services/trainer_account_service.dart';
import 'package:trainuspro/services/unified_auth_resolver.dart';
import 'package:trainuspro/shared/models/account_deletion_model.dart';
import 'package:trainuspro/shared/models/user_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void configure360Viewport(WidgetTester tester) {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TrainerAccountService.instance.resetForTest();
  });

  group('Account Deletion Play Store Readiness', () {
    test('UserStatus & UnifiedAuthResolver lock out DELETED and DELETION_REQUESTED users', () {
      expect(UserStatus.fromFirestore('DELETED'), UserStatus.deleted);
      expect(UserStatus.fromFirestore('DELETION_REQUESTED'), UserStatus.deleted);

      final deletedUser = UserModel(
        uid: 'u_del',
        email: 'deleted@trainz.app',
        role: UserRole.client,
        status: UserStatus.deleted,
      );
      expect(deletedUser.isDeleted, isTrue);
      expect(deletedUser.isActive, isFalse);

      final res = resolveUnifiedAuthResolution(
        userModel: deletedUser,
        clientProfile: null,
        trainerProfile: null,
        hasSavedClientAddress: true,
      );
      expect(res.step, UnifiedAuthNextStep.suspended);
    });

    testWidgets(
      'ClientAccountDeletionScreen works without password prompt on Google-only accounts',
      (tester) async {
        configure360Viewport(tester);

        await tester.pumpWidget(
          const MaterialApp(
            home: ClientAccountDeletionScreen(
              clientId: 'client_del_1',
              clientEmail: 'athlete@gmail.com',
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));

        expect(tester.takeException(), isNull);
        expect(find.text('Permanent Account Deletion'), findsOneWidget);
        expect(find.text('Confirm Current Password *'), findsNothing);
        expect(find.textContaining('Verified with Google'), findsOneWidget);

        final buttonBefore = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'Permanently Delete My Account'),
        );
        expect(buttonBefore.onPressed, isNull);

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Type DELETE here'),
          'DELETE',
        );
        await tester.pump();

        final buttonAfter = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'Permanently Delete My Account'),
        );
        expect(buttonAfter.onPressed, isNotNull);
      },
    );

    testWidgets(
      'TrainerAccountDeletionScreen shows blockers when active bookings exist',
      (tester) async {
        configure360Viewport(tester);
        TrainerAccountService.instance.setTestEligibility(
          const TrainerDeletionEligibilityResult(
            canDelete: false,
            activeBookingsCount: 2,
            blockerReason: 'You have 2 active upcoming or held session(s).',
          ),
        );

        await tester.pumpWidget(
          const MaterialApp(
            home: TrainerAccountDeletionScreen(trainerId: 'tr_blocked'),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));

        expect(tester.takeException(), isNull);
        expect(find.text('Account Deletion Restricted'), findsOneWidget);
        expect(
          find.text('You have 2 active upcoming or held session(s).'),
          findsOneWidget,
        );

        await tester.scrollUntilVisible(
          find.text('Permanently Delete Account'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();

        final submitBtn = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'Permanently Delete Account'),
        );
        expect(submitBtn.onPressed, isNull);
      },
    );

    testWidgets(
      'TrainerAccountDeletionScreen requires DELETE safeguard + checkbox when eligible',
      (tester) async {
        configure360Viewport(tester);
        TrainerAccountService.instance.setTestEligibility(
          const TrainerDeletionEligibilityResult(canDelete: true),
        );

        await tester.pumpWidget(
          const MaterialApp(
            home: TrainerAccountDeletionScreen(trainerId: 'tr_ok'),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));

        expect(tester.takeException(), isNull);
        expect(find.text('Account Deletion Restricted'), findsNothing);

        await tester.scrollUntilVisible(
          find.text('Permanently Delete Account'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();

        final btnInitial = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'Permanently Delete Account'),
        );
        expect(btnInitial.onPressed, isNull);

        await tester.enterText(
          find.widgetWithText(TextFormField, 'Type DELETE here'),
          'DELETE',
        );
        await tester.pump();

        await tester.scrollUntilVisible(
          find.text('Permanently Delete Account'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();

        final btnReady = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'Permanently Delete Account'),
        );
        expect(btnReady.onPressed, isNotNull);
      },
    );
  });
}
