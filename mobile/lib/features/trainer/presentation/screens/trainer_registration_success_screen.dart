import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../shared/models/trainer_profile_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';
import 'trainer_email_verification_screen.dart';

class TrainerRegistrationSuccessScreen extends StatelessWidget {
  final String fullName;
  final String email;
  final TrainerCategory category;
  final double experienceYears;

  const TrainerRegistrationSuccessScreen({
    super.key,
    required this.fullName,
    required this.email,
    required this.category,
    required this.experienceYears,
  });

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final w = MediaQuery.of(context).size.width;
    final h = MediaQuery.of(context).size.height;
    final hPad = (w * 0.072).clamp(18.0, 32.0);

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(height: (h * 0.04 * sf).clamp(20.0, 50.0)),

              AppleEntrance(
                index: 0,
                child: Column(
                  children: [
                    // Success Icon Container
                    Container(
                      width: (80.0 * sf).clamp(70.0, 96.0),
                      height: (80.0 * sf).clamp(70.0, 96.0),
                      decoration: BoxDecoration(
                        color: kDark,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.12),
                            blurRadius: 20,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Iconsax.tick_circle,
                        color: kLime,
                        size: 40,
                      ),
                    ),

                    const SizedBox(height: 24),

                    Text(
                      'Application Received!',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (26.0 * sf).clamp(22.0, 32.0),
                        fontWeight: FontWeight.w600,
                        color: kDark,
                        height: 1.2,
                      ),
                    ),

                    const SizedBox(height: 8),

                    Text(
                      'Welcome, $fullName. Your coaching profile is now with our review team.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (13.5 * sf).clamp(12.0, 14.5),
                        color: kGrey,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),

              SizedBox(height: (h * 0.035 * sf).clamp(20.0, 36.0)),

              // Application Summary Card
              AppleEntrance(
                index: 1,
                child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: kField,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: kBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'APPLICATION DETAILS',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: kGrey,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildInfoRow('Email', email),
                    const Divider(height: 18),
                    _buildInfoRow('Coach Tier', category.displayName),
                    if (category == TrainerCategory.advancedTrainer) ...[
                      const Divider(height: 18),
                      _buildInfoRow(
                        'Coaching Experience',
                        '${experienceYears.toStringAsFixed(1)} Years',
                      ),
                    ],
                    const Divider(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Status',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 12.5,
                            color: kGrey,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF3E0),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFFFB74D)),
                          ),
                          child: const Text(
                            'PENDING REVIEW',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFE65100),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              ),

              SizedBox(height: (h * 0.03 * sf).clamp(18.0, 30.0)),

              // Next Steps Checklist
              AppleEntrance(
                index: 2,
                child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: kBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'What Happens Next',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: kDark,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildStepItem(
                      step: '1',
                      title: 'Confirm Your Email',
                      desc:
                          'Open the verification link sent to your inbox, then tap "I\'ve Verified" on the next screen.',
                    ),
                    const SizedBox(height: 10),
                    _buildStepItem(
                      step: '2',
                      title: 'Profile Review',
                      desc:
                          'Our review team checks your selfie, coaching profile, working hours, and preferred rate.',
                    ),
                    const SizedBox(height: 10),
                    _buildStepItem(
                      step: '3',
                      title: 'Go Live on Train Z',
                      desc:
                          'Once approved, your coaching dashboard, calendar, and live client requests unlock automatically.',
                    ),
                  ],
                ),
              ),
              ),

              SizedBox(height: (h * 0.04 * sf).clamp(24.0, 40.0)),

              AppleEntrance(
                index: 3,
                child: ApplePressScale(
                  child: AppPrimaryButton(
                    label: 'Verify Email',
                    onTap: () {
                      Navigator.of(context).pushReplacement(
                        appleRoute(TrainerEmailVerificationScreen(email: email)),
                      );
                    },
                  ),
                ),
              ),

              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontFamily: 'Outfit',
            fontSize: 12.5,
            color: kGrey,
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Outfit',
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: kDark,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStepItem({
    required String step,
    required String title,
    required String desc,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: const BoxDecoration(
            color: kDark,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            step,
            style: const TextStyle(
              fontFamily: 'Outfit',
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: kLime,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: kDark,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                desc,
                style: const TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 11.5,
                  color: kGrey,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
