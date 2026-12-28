import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../routing/auth_entry.dart';
import '../../../../services/auth_service.dart';
import '../../../../services/client_address_service.dart';
import '../../../../services/firestore_service.dart';
import '../../../../shared/models/client_profile_model.dart';
import '../../../../shared/models/user_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../controllers/client_auth_controller.dart';
import 'client_home_screen.dart';
import 'client_required_profile_screen.dart';
import 'workout_location_screen.dart';

/// Screen requiring the client to verify their email address via Firebase Auth's
/// built-in verification link before accessing protected trainer features.
class ClientEmailVerificationScreen extends StatefulWidget {
  final String email;

  const ClientEmailVerificationScreen({
    super.key,
    required this.email,
  });

  @override
  State<ClientEmailVerificationScreen> createState() =>
      _ClientEmailVerificationScreenState();
}

class _ClientEmailVerificationScreenState
    extends State<ClientEmailVerificationScreen> {
  final ClientAuthController _authController = ClientAuthController();

  int _resendCooldown = 0;
  Timer? _timer;
  bool _verifying = false;
  bool _resending = false;

  String get _effectiveEmail {
    if (widget.email.isNotEmpty) return widget.email;
    return AuthService.instance.currentUser?.email ?? 'your registered email';
  }

  @override
  void initState() {
    super.initState();
    final remaining = AuthService.instance.resendCooldownRemaining;
    if (remaining > 0) {
      _startCooldown(seconds: remaining);
    } else {
      // Returning unverified user: dispatch a fresh verification email automatically
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _resendEmail(silentInitial: true);
      });
    }
  }

  void _startCooldown({int seconds = 60}) {
    setState(() => _resendCooldown = seconds);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendCooldown > 0) {
        setState(() => _resendCooldown--);
      } else {
        timer.cancel();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _authController.dispose();
    super.dispose();
  }

  Future<void> _checkVerified() async {
    if (_verifying) return;
    setState(() => _verifying = true);
    final verified = await _authController.checkEmailVerification();
    if (!mounted) return;
    setState(() => _verifying = false);

    if (verified) {
      HapticFeedback.mediumImpact();
      _showToast('Email verified successfully! Welcome to TRAIN Z.');

      final user = AuthService.instance.currentUser;
      bool hasAllDetails = false;
      bool hasWorkoutAddress = false;
      UserModel? userModel;
      ClientProfileModel? clientProfile;
      if (user != null) {
        final rawProfile = await AuthService.instance.getUserProfile(user.uid);
        if (rawProfile != null) {
          userModel = UserModel.fromMap(rawProfile, uid: user.uid);
          clientProfile = await FirestoreService().getClientProfile(user.uid);
          hasAllDetails = ClientProfileModel.hasRequiredDetails(
            user: userModel,
            profile: clientProfile,
          );
          if (hasAllDetails) {
            final addr = await ClientAddressService.instance
                .getDefaultAddress(user.uid)
                .catchError((_) => null);
            hasWorkoutAddress = addr != null;
          }
        }
      }

      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => !hasAllDetails
              ? ClientRequiredProfileScreen(
                  initialUser: userModel,
                  initialProfile: clientProfile,
                )
              : (hasWorkoutAddress
                  ? const ClientHomeScreen()
                  : const WorkoutLocationScreen(isOnboardingStep: true)),
        ),
        (route) => false,
      );
    } else {
      HapticFeedback.heavyImpact();
      _showToast(
        _authController.errorMessage ??
            'Email not verified yet. Please tap the link sent to $_effectiveEmail (check spam too).',
      );
    }
  }

  Future<void> _resendEmail({bool silentInitial = false}) async {
    if (_resendCooldown > 0 || _resending) return;
    if (!silentInitial) HapticFeedback.lightImpact();

    setState(() => _resending = true);
    final sent = await _authController.resendVerificationEmail();
    if (!mounted) return;
    setState(() => _resending = false);

    if (sent) {
      _startCooldown();
      if (!silentInitial) {
        _showToast('Verification link sent to $_effectiveEmail.');
      }
    } else if (!silentInitial) {
      _showToast(_authController.errorMessage ?? 'Unable to send verification email.');
    }
  }

  Future<void> _handleSignOut() async {
    await _authController.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => authEntryScreen()),
      (route) => false,
    );
  }

  void _showToast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: const TextStyle(fontFamily: 'Outfit', fontSize: 13, color: Colors.white),
          ),
          backgroundColor: const Color(0xFF1E1E24),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          margin: const EdgeInsets.all(16),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final w = MediaQuery.of(context).size.width;
    final hPad = (w * 0.08).clamp(20.0, 36.0);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        actions: [
          TextButton.icon(
            onPressed: _handleSignOut,
            icon: const Icon(Iconsax.logout, size: 16, color: kDark),
            label: Text(
              'Sign Out',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: (12.0 * sf).clamp(11.0, 13.5),
                fontWeight: FontWeight.w500,
                color: kDark,
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const SizedBox(height: 20),

              Container(
                width: (84.0 * sf).clamp(70.0, 98.0),
                height: (84.0 * sf).clamp(70.0, 98.0),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7F7F7),
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFFEEEEEE), width: 1.5),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Icon(
                      Iconsax.sms_tracking,
                      size: (38.0 * sf).clamp(30.0, 44.0),
                      color: kDark,
                    ),
                    Positioned(
                      right: 16,
                      bottom: 16,
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: kLime,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 22),

              Text(
                'Verify your email',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: (25.0 * sf).clamp(21.0, 30.0),
                  fontWeight: FontWeight.w600,
                  color: kDark,
                ),
              ),

              const SizedBox(height: 8),

              Text(
                'We sent a verification link to:',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: (12.5 * sf).clamp(11.0, 14.0),
                  color: kGrey,
                ),
              ),

              const SizedBox(height: 10),

              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7F7F7),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE5E5E5)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Iconsax.verify, size: 16, color: Color(0xFF16A34A)),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        _effectiveEmail,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: (13.0 * sf).clamp(11.5, 14.5),
                          fontWeight: FontWeight.w600,
                          color: kDark,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: kField,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: kBorder),
                ),
                child: Text(
                  '1. Open your Gmail inbox (check Spam / Junk if not visible).\n'
                  '2. Tap the verification link from TRAIN Z.\n'
                  '3. Come back here and tap "I\'ve Verified — Continue".',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (12.5 * sf).clamp(11.5, 13.5),
                    color: const Color(0xFF444444),
                    height: 1.55,
                  ),
                ),
              ),

              const SizedBox(height: 28),

              AppPrimaryButton(
                label: "I've Verified — Continue",
                loading: _verifying,
                onTap: _checkVerified,
              ),

              const SizedBox(height: 14),

              TextButton(
                onPressed: (_resendCooldown > 0 || _resending) ? null : () => _resendEmail(),
                child: Text(
                  _resending
                      ? 'Sending email...'
                      : _resendCooldown > 0
                          ? 'Resend email in ${_resendCooldown}s'
                          : 'Resend Verification Email',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (13.0 * sf).clamp(11.5, 14.5),
                    fontWeight: FontWeight.w600,
                    color: (_resendCooldown > 0 || _resending) ? kGrey : kDark,
                    decoration: (_resendCooldown > 0 || _resending)
                        ? null
                        : TextDecoration.underline,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
