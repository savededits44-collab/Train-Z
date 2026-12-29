import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../screens/trainer/trainer_dashboard.dart';
import '../../../../shared/models/trainer_profile_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';

class TrainerApprovedScreen extends StatelessWidget {
  final TrainerProfileModel profile;

  const TrainerApprovedScreen({
    super.key,
    required this.profile,
  });

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final w = MediaQuery.of(context).size.width;
    final h = MediaQuery.of(context).size.height;
    final hPad = (w * 0.072).clamp(18.0, 32.0);

    final isAdvanced = profile.category == TrainerCategory.advancedTrainer;

    return Scaffold(
      backgroundColor: const Color(0xFFF9FAFB),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 24),
          physics: const BouncingScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(height: (h * 0.03 * sf).clamp(18.0, 42.0)),

              AppleEntrance(
                index: 0,
                child: Column(
                  children: [
                    Container(
                      width: (84.0 * sf).clamp(72.0, 96.0),
                      height: (84.0 * sf).clamp(72.0, 96.0),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF121318), Color(0xFF1B1D24)],
                        ),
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
                        Iconsax.verify,
                        color: kLime,
                        size: 42,
                      ),
                    ),

                    const SizedBox(height: 22),

                    Text(
                      'Application Approved!',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (26.0 * sf).clamp(22.0, 32.0),
                        fontWeight: FontWeight.w700,
                        color: kDark,
                        height: 1.2,
                      ),
                    ),

                    const SizedBox(height: 8),

                    Text(
                      'Welcome to Train Z. Your profile is live for both Fixed Plan requests and Direct Coach bookings.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (13.0 * sf).clamp(11.5, 14.5),
                        color: kGrey,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),

              SizedBox(height: (h * 0.035 * sf).clamp(20.0, 32.0)),

              // Partner Status Card
              AppleEntrance(
                index: 1,
                child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFEAECEF)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'PARTNER STATUS',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: kGrey,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0FDF4),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: const Color(0xFFBBF7D0)),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.check_circle_rounded,
                                size: 12,
                                color: Color(0xFF15803D),
                              ),
                              SizedBox(width: 4),
                              Text(
                                'ACTIVE & LIVE',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF15803D),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 22, color: Color(0xFFF3F4F6)),
                    _buildFeatureLine(
                      'Verified Tier',
                      profile.category.displayName,
                    ),
                    const Divider(height: 20, color: Color(0xFFF3F4F6)),
                    _buildFeatureLine(
                      'Fixed Plan Broadcasts',
                      'First Coach Wins Active',
                    ),
                    const Divider(height: 20, color: Color(0xFFF3F4F6)),
                    _buildFeatureLine(
                      'Direct Coach Bookings',
                      isAdvanced
                          ? 'Custom Plans & Flexible Rates'
                          : '₹${profile.hourlyRate} / session · Fixed Plans',
                    ),
                  ],
                ),
              ),
              ),

              SizedBox(height: (h * 0.04 * sf).clamp(24.0, 42.0)),

              AppleEntrance(
                index: 2,
                child: ApplePressScale(
                  child: AppPrimaryButton(
                    label: 'Go to Trainer Dashboard',
                    onTap: () {
                      Navigator.of(context).pushAndRemoveUntil(
                        appleRoute(TrainerDashboard(trainerId: profile.uid)),
                        (route) => false,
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

  Widget _buildFeatureLine(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            style: const TextStyle(
              fontFamily: 'Outfit',
              fontSize: 12.5,
              color: kGrey,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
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
}
