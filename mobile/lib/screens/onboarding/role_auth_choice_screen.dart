import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/config/auth_config.dart';
import '../../features/client/client_feature.dart';
import '../../features/trainer/trainer_feature.dart';
import '../../shared/models/user_model.dart';
import '../../widgets/app_widgets.dart';

/// Choice screen shown right after selecting Client or Trainer on [RoleSelectionScreen].
/// Lets the user choose between creating a new account (Sign Up) or signing in (Log In)
/// using the role-specific auth screens.
class RoleAuthChoiceScreen extends StatelessWidget {
  final UserRole role;

  const RoleAuthChoiceScreen({
    super.key,
    required this.role,
  });

  bool get _isTrainer => role == UserRole.trainer;

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final w = MediaQuery.of(context).size.width;
    final h = MediaQuery.of(context).size.height;
    final hPad = (w * 0.072).clamp(18.0, 32.0);
    final btnHeight = (50.0 * sf).clamp(44.0, 56.0);
    final btnRadius = (14.0 * sf).clamp(10.0, 18.0);

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: hPad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(height: (h * 0.02 * sf).clamp(12.0, 24.0)),

              // Top bar: back button + logo + role pill
              Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Iconsax.arrow_left_2, color: kDark),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                  const SizedBox(width: 12),
                  const AppLogo(fontSize: 16),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: kField,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: kBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _isTrainer ? Iconsax.teacher : Iconsax.user,
                          size: 13,
                          color: kDark,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          _isTrainer ? 'TRAINER' : 'CLIENT',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: (10.5 * sf).clamp(9.5, 12.0),
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: kDark,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              SizedBox(height: (h * 0.05 * sf).clamp(24.0, 48.0)),

              Text(
                _isTrainer
                    ? 'Coach with\nTRAIN Z.'
                    : 'Start your\nfitness journey.',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: (30.0 * sf).clamp(24.0, 38.0),
                  fontWeight: FontWeight.w600,
                  color: kDark,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _isTrainer
                    ? 'Create a trainer account to get verified and accept bookings, or log in to manage your clients.'
                    : 'Create an account to find certified personal trainers, or log in to continue your sessions.',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: (13.0 * sf).clamp(11.5, 14.5),
                  color: kGrey,
                  height: 1.5,
                ),
              ),

              SizedBox(height: (h * 0.04 * sf).clamp(20.0, 36.0)),

              // Role highlight card
              Container(
                width: double.infinity,
                padding: EdgeInsets.all((18.0 * sf).clamp(14.0, 22.0)),
                decoration: BoxDecoration(
                  color: kField,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: kBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: (40.0 * sf).clamp(34.0, 46.0),
                          height: (40.0 * sf).clamp(34.0, 46.0),
                          decoration: BoxDecoration(
                            color: kDark,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            _isTrainer ? Iconsax.teacher : Iconsax.activity,
                            color: kLime,
                            size: (20.0 * sf).clamp(16.0, 22.0),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _isTrainer ? 'Personal Trainer Portal' : 'Athlete & Client Portal',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: (15.0 * sf).clamp(13.0, 17.0),
                                  fontWeight: FontWeight.w700,
                                  color: kDark,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _isTrainer
                                    ? 'Packages, schedule & earnings'
                                    : 'Verified trainers & flexible bookings',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: (12.0 * sf).clamp(10.5, 13.5),
                                  color: kGrey,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (AuthConfig.googleOnlyMode) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: kBorder),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const GoogleLogo(size: 14),
                            const SizedBox(width: 7),
                            Text(
                              'One-Tap Google Sign-In Enabled',
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: (11.0 * sf).clamp(10.0, 12.5),
                                fontWeight: FontWeight.w600,
                                color: kDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              const Spacer(),

              // Primary CTA: Sign Up
              AppPrimaryButton(
                label: 'Sign Up',
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => _isTrainer
                          ? const TrainerRegisterScreen()
                          : const ClientRegisterScreen(),
                    ),
                  );
                },
              ),

              SizedBox(height: (12.0 * sf).clamp(10.0, 16.0)),

              // Secondary CTA: Log In
              SizedBox(
                width: double.infinity,
                height: btnHeight,
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => _isTrainer
                            ? const TrainerLoginScreen()
                            : const ClientLoginScreen(),
                      ),
                    );
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: kDark,
                    side: const BorderSide(color: kDark, width: 1.5),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(btnRadius),
                    ),
                  ),
                  child: Text(
                    'Log In',
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: (14.5 * sf).clamp(12.5, 16.0),
                      fontWeight: FontWeight.w700,
                      color: kDark,
                    ),
                  ),
                ),
              ),

              SizedBox(height: (h * 0.03 * sf).clamp(18.0, 32.0)),
            ],
          ),
        ),
      ),
    );
  }
}
