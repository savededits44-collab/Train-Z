import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trainuspro/features/trainer/presentation/screens/trainer_approved_screen.dart';
import 'package:trainuspro/features/trainer/presentation/screens/trainer_pending_approval_screen.dart';
import 'package:trainuspro/features/trainer/presentation/screens/trainer_registration_success_screen.dart';
import 'package:trainuspro/screens/trainer/trainer_bookings_screen.dart';
import 'package:trainuspro/screens/trainer/trainer_clients_screen.dart';
import 'package:trainuspro/screens/trainer/trainer_dashboard.dart';
import 'package:trainuspro/screens/trainer/trainer_messages_screen.dart';
import 'package:trainuspro/screens/trainer/trainer_package_management_screen.dart';
import 'package:trainuspro/services/booking_service.dart';
import 'package:trainuspro/services/trainer_profile_service.dart';
import 'package:trainuspro/shared/models/trainer_profile_model.dart';
import 'package:trainuspro/shared/models/user_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  void configure360Viewport(WidgetTester tester) {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(360, 760);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  void seedApprovedTrainer() {
    TrainerProfileService.instance.populateFromModel(
      TrainerProfileModel(
        uid: 'tr_test',
        fullName: 'Coach Vikram',
        phoneNumber: '+919800000099',
        gender: Gender.male,
        bio: 'Strength and mobility coach.',
        specialties: const ['Strength & Conditioning', 'Mobility'],
        experienceYears: 5.0,
        category: TrainerCategory.trainer,
        verificationStatus: TrainerVerificationStatus.approved,
        hourlyRate: 700,
        serviceAreas: const ['Kalyani Nagar, Pune'],
        workingDays: const ['MON', 'TUE', 'WED', 'THU', 'FRI'],
        workingHours: '07:00 AM - 08:00 PM',
        isProfileCompleted: true,
        profileCompletionScore: 100,
      ),
    );
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    BookingService.instance.resetForTest();
  });

  group('Redesigned Trainer embedded screens (360px)', () {
    testWidgets('TrainerBookingsScreen embedded mode renders My Bookings cleanly', (
      tester,
    ) async {
      configure360Viewport(tester);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: TrainerBookingsScreen(
              trainerId: 'tr_test',
              showAppBar: false,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(tester.takeException(), isNull);
      expect(find.text('My Bookings'), findsOneWidget);
    });

    testWidgets('TrainerClientsScreen embedded mode renders My Clients cleanly', (
      tester,
    ) async {
      configure360Viewport(tester);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: TrainerClientsScreen(
              trainerId: 'tr_test',
              showAppBar: false,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(tester.takeException(), isNull);
      expect(find.text('My Clients'), findsOneWidget);
    });

    testWidgets('TrainerMessagesScreen embedded mode renders Messages cleanly without clutter', (
      tester,
    ) async {
      configure360Viewport(tester);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: TrainerMessagesScreen(
              trainerId: 'tr_test',
              showAppBar: false,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(tester.takeException(), isNull);
      expect(find.text('Messages'), findsOneWidget);
      expect(find.text('Unread Messages'), findsNothing);
    });

    testWidgets('TrainerPendingApprovalScreen renders Hybrid review timeline without overflow', (
      tester,
    ) async {
      configure360Viewport(tester);
      seedApprovedTrainer();
      await tester.pumpWidget(
        const MaterialApp(home: TrainerPendingApprovalScreen()),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(tester.takeException(), isNull);
      expect(find.text('UNDER ADMIN REVIEW'), findsOneWidget);
      expect(find.text('WHAT UNLOCKS AFTER APPROVAL'), findsOneWidget);
      expect(find.text('Check Approval Status'), findsOneWidget);
    });

    testWidgets('TrainerApprovedScreen renders Hybrid launch status without overflow', (
      tester,
    ) async {
      configure360Viewport(tester);
      await tester.pumpWidget(
        const MaterialApp(
          home: TrainerApprovedScreen(
            profile: TrainerProfileModel(
              uid: 'tr_test',
              fullName: 'Coach Vikram',
              verificationStatus: TrainerVerificationStatus.approved,
              hourlyRate: 700,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(tester.takeException(), isNull);
      expect(find.text('Application Approved!'), findsOneWidget);
      expect(find.text('Go to Trainer Dashboard'), findsOneWidget);
    });

    testWidgets('TrainerPackageManagementScreen Standard Hybrid view renders cleanly without overflow', (
      tester,
    ) async {
      configure360Viewport(tester);
      seedApprovedTrainer();
      await tester.pumpWidget(
        const MaterialApp(
          home: TrainerPackageManagementScreen(
            trainerId: 'tr_test',
            isAdvanced: false,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(tester.takeException(), isNull);
      expect(find.text('HYBRID LAUNCH PLANS'), findsOneWidget);
      expect(find.text('Fixed Platform Plans (6)'), findsOneWidget);
    });

    testWidgets(
      'TrainerRegistrationSuccessScreen renders luxury summary & AppleEntrance cleanly on 360px',
      (tester) async {
        configure360Viewport(tester);
        await tester.pumpWidget(
          const MaterialApp(
            home: TrainerRegistrationSuccessScreen(
              fullName: 'Coach Vikram',
              email: 'vikram@trainz.app',
              category: TrainerCategory.trainer,
              experienceYears: 4.0,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));

        expect(tester.takeException(), isNull);
        expect(find.text('Application Received!'), findsOneWidget);
        expect(find.text('What Happens Next'), findsOneWidget);
        expect(find.text('PENDING REVIEW'), findsOneWidget);
        expect(find.text('Verify Email'), findsOneWidget);
      },
    );
  });

  group('TrainerDashboard luxury redesign (360px)', () {
    testWidgets(
      'renders editorial Home, 5-tab pill nav, omits gym clutter, and switches tabs cleanly',
      (tester) async {
        configure360Viewport(tester);
        SharedPreferences.setMockInitialValues({
          'trainer_duty_perm_prompted_v1': true,
        });
        seedApprovedTrainer();

        await tester.pumpWidget(
          const MaterialApp(
            home: TrainerDashboard(trainerId: 'tr_test'),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(tester.takeException(), isNull);
        expect(find.text('ON DUTY'), findsOneWidget);

        // Luxury Hero Card & metrics
        expect(find.text('1-ON-1 PRIVATE COACHING'), findsOneWidget);
        expect(find.text('Coach with precision,\ngrow every session.'), findsOneWidget);
        expect(find.text('Confirmed & completed sessions'), findsOneWidget);
        expect(find.text('Today'), findsOneWidget);
        expect(find.text('Upcoming'), findsOneWidget);
        expect(find.text('Clients'), findsAtLeastNWidgets(1));

        // Overview section & 4 focused action tiles
        expect(find.text('OVERVIEW'), findsOneWidget);
        expect(find.text('Availability'), findsOneWidget);
        expect(find.text('Bookings'), findsAtLeastNWidgets(1));
        expect(find.text('Packages'), findsOneWidget);
        expect(find.text('Earnings'), findsNWidgets(2));

        // 5-tab pill bottom navigation matching ClientBottomNav
        // (active tab displays pill label; inactive tabs show icon pills)
        expect(find.text('Home'), findsOneWidget);
        expect(find.byIcon(Iconsax.calendar_1), findsWidgets);
        expect(find.byIcon(Iconsax.people), findsWidgets);
        expect(find.byIcon(Iconsax.message), findsWidgets);
        expect(find.byIcon(Iconsax.user), findsWidgets);

        // Clutter removed
        expect(find.textContaining('Gym / Fitness Studio'), findsNothing);
        expect(find.text('TRAIN Z Platform Packages'), findsNothing);
        expect(find.text('Recent Updates'), findsNothing);

        // Switch to Bookings tab
        await tester.tap(find.byIcon(Iconsax.calendar_1).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        expect(find.text('Bookings'), findsAtLeastNWidgets(1));
        expect(find.text('My Bookings'), findsOneWidget);

        // Switch to Clients tab
        await tester.tap(find.byIcon(Iconsax.people).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        expect(find.text('Clients'), findsAtLeastNWidgets(1));
        expect(find.text('My Clients'), findsOneWidget);

        // Switch to Messages tab
        await tester.tap(find.byIcon(Iconsax.message).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        expect(find.text('Messages'), findsAtLeastNWidgets(1));

        // Switch to Profile tab
        await tester.tap(find.byIcon(Iconsax.user).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        expect(find.text('Profile'), findsOneWidget);
        expect(find.text('My Profile'), findsOneWidget);
        expect(find.text('Coaching Focus'), findsOneWidget);
        expect(find.text('Log Out'), findsOneWidget);
        expect(find.textContaining('Gym / Fitness Studio'), findsNothing);
      },
    );
  });
}
