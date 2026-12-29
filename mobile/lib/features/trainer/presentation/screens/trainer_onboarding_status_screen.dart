import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../routing/auth_entry.dart';
import '../../../../screens/trainer/trainer_dashboard.dart';
import '../../../../services/auth_service.dart';
import '../../../../services/trainer_onboarding_service.dart';
import '../../../../shared/models/trainer_profile_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';
import 'trainer_application_form_screen.dart';

/// Real-time status screen covering every trainer onboarding lifecycle state:
/// Draft, Pending Review, Changes Requested (with admin notes),
/// Rejected (with reason), and Suspended (with reason).
/// Automatically unlocks [TrainerDashboard] the instant Admin approves.
class TrainerOnboardingStatusScreen extends StatelessWidget {
  final String? trainerId;

  const TrainerOnboardingStatusScreen({super.key, this.trainerId});

  @override
  Widget build(BuildContext context) {
    final uid = trainerId ?? AuthService().currentUser?.uid ?? '';
    final onboarding = TrainerOnboardingService.instance;

    if (uid.isEmpty) {
      return const Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: Text('Please sign in again.', style: TextStyle(fontFamily: 'Outfit')),
        ),
      );
    }

    return StreamBuilder<DocumentSnapshot>(
      stream: onboarding.streamTrainerPublicDoc(uid),
      builder: (context, pubSnap) {
        if (pubSnap.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            backgroundColor: Colors.white,
            body: Center(
              child: CircularProgressIndicator(color: kDark, strokeWidth: 2),
            ),
          );
        }

        final pubData = pubSnap.data?.data() as Map<String, dynamic>? ?? {};
        final status = TrainerVerificationStatus.fromFirestore(
          pubData['verificationStatus'],
        );
        final isActive = pubData['isActive'] as bool? ?? false;

        if (status == TrainerVerificationStatus.approved && isActive) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!context.mounted) return;
            Navigator.of(context).pushAndRemoveUntil(
              appleRoute(TrainerDashboard(trainerId: uid)),
              (route) => false,
            );
          });
        }

        return StreamBuilder<TrainerPrivateData?>(
          stream: onboarding.streamPrivateData(uid),
          builder: (context, privSnap) {
            final priv = privSnap.data;

            String title;
            String subtitle;
            String? noteText;
            IconData icon;
            Color accent;
            bool canEdit;

            switch (status) {
              case TrainerVerificationStatus.draft:
                title = 'Finish your application';
                subtitle =
                    'Complete your profile, upload your ID proof & certification, and submit for review to unlock bookings.';
                icon = Iconsax.edit;
                accent = kDark;
                canEdit = true;
                break;
              case TrainerVerificationStatus.changesRequested:
                title = 'Updates requested';
                subtitle =
                    'Our review team requested a quick update before activating your coaching profile.';
                noteText = priv?.changesRequestedNotes ?? priv?.adminReviewNotes;
                icon = Iconsax.info_circle;
                accent = const Color(0xFFD97706);
                canEdit = true;
                break;
              case TrainerVerificationStatus.rejected:
                title = 'Application not approved';
                subtitle =
                    'Review the feedback below, update your details or documents, and resubmit anytime.';
                noteText = priv?.rejectionReason ?? priv?.adminReviewNotes;
                icon = Iconsax.close_circle;
                accent = const Color(0xFFDC2626);
                canEdit = true;
                break;
              case TrainerVerificationStatus.suspended:
                title = 'Account paused';
                subtitle =
                    'Your profile is temporarily hidden from clients and bookings are paused. Contact trainers@trainz.app for assistance.';
                noteText = priv?.suspensionReason ?? priv?.adminReviewNotes;
                icon = Icons.block_rounded;
                accent = const Color(0xFFDC2626);
                canEdit = false;
                break;
              case TrainerVerificationStatus.pending:
              case TrainerVerificationStatus.approved:
                title = 'Application under review';
                subtitle =
                    'Your profile has been received. Once approved, your bookings, schedule, and earnings unlock automatically.';
                icon = Iconsax.clock;
                accent = const Color(0xFFD97706);
                canEdit = false;
                break;
            }

            return Scaffold(
              backgroundColor: Colors.white,
              appBar: AppBar(
                backgroundColor: Colors.white,
                elevation: 0,
                automaticallyImplyLeading: false,
                title: const AppLogo(fontSize: 16),
                centerTitle: true,
                actions: [
                  TextButton(
                    onPressed: () async {
                      await AuthService().signOut();
                      if (!context.mounted) return;
                      Navigator.of(context).pushAndRemoveUntil(
                        appleRoute(authEntryScreen()),
                        (route) => false,
                      );
                    },
                    child: const Text(
                      'Sign Out',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 12.5,
                        color: kGrey,
                      ),
                    ),
                  ),
                ],
              ),
              body: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AppleEntrance(
                        index: 0,
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(icon, size: 44, color: accent),
                        ),
                      ),
                      const SizedBox(height: 22),
                      AppleEntrance(
                        index: 1,
                        child: Column(
                          children: [
                            Text(
                              title,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                color: kDark,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              subtitle,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 13.5,
                                color: kGrey,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (noteText != null && noteText.trim().isNotEmpty) ...[
                        const SizedBox(height: 20),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: kField,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: kBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'REVIEW NOTES',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: kGrey,
                                  letterSpacing: 0.6,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                noteText,
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 13,
                                  color: kDark,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 28),
                      if (canEdit)
                        AppleEntrance(
                          index: 2,
                          child: ApplePressScale(
                            child: AppPrimaryButton(
                              label: status == TrainerVerificationStatus.draft
                                  ? 'Complete Application'
                                  : 'Edit & Resubmit',
                              onTap: () {
                                Navigator.push(
                                  context,
                                  appleRoute(
                                    TrainerApplicationFormScreen(trainerId: uid),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
