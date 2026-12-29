import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../core/config/auth_config.dart';
import '../../../../routing/auth_entry.dart';
import '../../../../services/auth_service.dart';
import '../../../../shared/models/trainer_profile_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';
import '../../controllers/trainer_auth_controller.dart';
import 'trainer_approved_screen.dart';
import 'trainer_login_screen.dart';
import 'trainer_pending_approval_screen.dart';
import 'trainer_rejected_screen.dart';

class TrainerEmailVerificationScreen extends StatefulWidget {
  final String email;

  const TrainerEmailVerificationScreen({
    super.key,
    required this.email,
  });

  @override
  State<TrainerEmailVerificationScreen> createState() =>
      _TrainerEmailVerificationScreenState();
}

class _TrainerEmailVerificationScreenState
    extends State<TrainerEmailVerificationScreen> {
  final _trainerAuthController = TrainerAuthController();

  bool _isVerifying = false;
  bool _isResending = false;
  String? _statusMessage;
  bool _isSuccessMessage = false;
  int _resendCooldown = 0;
  Timer? _timer;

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
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleResendEmail(silentInitial: true);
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
    _trainerAuthController.dispose();
    super.dispose();
  }

  Future<void> _handleCheckVerified() async {
    if (_isVerifying) return;
    setState(() {
      _isVerifying = true;
      _statusMessage = null;
    });

    final verified = await _trainerAuthController.checkEmailVerification();

    if (!mounted) return;
    setState(() => _isVerifying = false);

    if (verified) {
      HapticFeedback.mediumImpact();
      final profile = await _trainerAuthController.refreshTrainerStatus();
      if (!mounted) return;

      if (profile == null ||
          profile.verificationStatus == TrainerVerificationStatus.pending) {
        Navigator.of(context).pushReplacement(
          appleRoute(const TrainerPendingApprovalScreen()),
        );
      } else if (profile.verificationStatus ==
          TrainerVerificationStatus.approved) {
        Navigator.of(context).pushReplacement(
          appleRoute(TrainerApprovedScreen(profile: profile)),
        );
      } else if (profile.verificationStatus ==
          TrainerVerificationStatus.rejected) {
        Navigator.of(context).pushReplacement(
          appleRoute(TrainerRejectedScreen(profile: profile)),
        );
      }
    } else {
      HapticFeedback.heavyImpact();
      setState(() {
        _statusMessage = _trainerAuthController.errorMessage ??
            'Email not verified yet. Please tap the verification link sent to $_effectiveEmail (check spam too).';
        _isSuccessMessage = false;
      });
    }
  }

  Future<void> _handleResendEmail({bool silentInitial = false}) async {
    if (_resendCooldown > 0 || _isResending) return;
    setState(() {
      _isResending = true;
      if (!silentInitial) _statusMessage = null;
    });

    final sent = await _trainerAuthController.resendVerificationEmail();

    if (!mounted) return;
    setState(() {
      _isResending = false;
      if (sent) {
        _startCooldown();
        if (!silentInitial) {
          _statusMessage = 'A new verification link has been sent to $_effectiveEmail.';
          _isSuccessMessage = true;
        }
      } else if (!silentInitial) {
        _statusMessage = _trainerAuthController.errorMessage ??
            'Failed to resend verification email.';
        _isSuccessMessage = false;
      }
    });
  }

  Future<void> _handleSignOut() async {
    await _trainerAuthController.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      appleRoute(
        AuthConfig.unifiedGetInFlow
            ? authEntryScreen()
            : const TrainerLoginScreen(),
      ),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final w = MediaQuery.of(context).size.width;
    final h = MediaQuery.of(context).size.height;
    final hPad = (w * 0.072).clamp(18.0, 32.0);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        actions: [
          TextButton.icon(
            onPressed: _handleSignOut,
            icon: const Icon(Iconsax.logout, size: 16, color: kGrey),
            label: const Text(
              'Sign Out',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 12,
                color: kGrey,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(height: (h * 0.03 * sf).clamp(16.0, 40.0)),

              AppleEntrance(
                index: 0,
                child: Column(
                  children: [
                    Container(
                      width: (80.0 * sf).clamp(70.0, 96.0),
                      height: (80.0 * sf).clamp(70.0, 96.0),
                      decoration: BoxDecoration(
                        color: kField,
                        shape: BoxShape.circle,
                        border: Border.all(color: kBorder),
                      ),
                      child: const Icon(
                        Iconsax.sms_tracking,
                        color: kDark,
                        size: 38,
                      ),
                    ),

                    const SizedBox(height: 24),

                    Text(
                      'Verify your email.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (26.0 * sf).clamp(22.0, 32.0),
                        fontWeight: FontWeight.w600,
                        color: kDark,
                        height: 1.2,
                      ),
                    ),

                    const SizedBox(height: 10),

                    Text(
                      'We sent a verification link to:',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (13.0 * sf).clamp(12.0, 14.0),
                        color: kGrey,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 6),

              Text(
                _effectiveEmail,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: (14.0 * sf).clamp(12.5, 15.0),
                  fontWeight: FontWeight.w700,
                  color: kDark,
                ),
              ),

              SizedBox(height: (h * 0.03 * sf).clamp(18.0, 28.0)),

              if (_statusMessage != null) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 18),
                  decoration: BoxDecoration(
                    color: _isSuccessMessage
                        ? const Color(0xFFE8F5E9)
                        : const Color(0xFFFFEBEE),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _isSuccessMessage
                          ? const Color(0xFFA5D6A7)
                          : const Color(0xFFFFCDD2),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _isSuccessMessage ? Iconsax.tick_circle : Iconsax.warning_2,
                        color: _isSuccessMessage
                            ? const Color(0xFF2E7D32)
                            : const Color(0xFFD32F2F),
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _statusMessage!,
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 12,
                            color: _isSuccessMessage
                                ? const Color(0xFF2E7D32)
                                : const Color(0xFFD32F2F),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              AppleEntrance(
                index: 1,
                child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: kField,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: kBorder),
                ),
                child: Text(
                  '1. Open your email inbox (check Spam if needed).\n'
                  '2. Tap the verification link from TRAIN Z.\n'
                  '3. Return here and tap "I\'ve Verified — Continue".',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (12.5 * sf).clamp(11.5, 13.5),
                    color: const Color(0xFF444444),
                    height: 1.55,
                  ),
                ),
              ),
              ),

              const SizedBox(height: 24),

              AppleEntrance(
                index: 2,
                child: Column(
                  children: [
                    ApplePressScale(
                      child: AppPrimaryButton(
                        label: "I've Verified — Continue",
                        loading: _isVerifying,
                        onTap: _handleCheckVerified,
                      ),
                    ),

                    const SizedBox(height: 14),

                    ApplePressScale(
                      child: SizedBox(
                        width: double.infinity,
                        height: (54.0 * sf).clamp(48.0, 60.0),
                        child: OutlinedButton(
                          onPressed: (_resendCooldown > 0 || _isResending)
                              ? null
                              : () => _handleResendEmail(),
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(
                              color: _resendCooldown > 0
                                  ? kGrey.withValues(alpha: 0.5)
                                  : kDark,
                              width: 1.5,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: _isResending
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: kDark,
                                  ),
                                )
                              : Text(
                                  _resendCooldown > 0
                                      ? 'Resend email in ${_resendCooldown}s'
                                      : 'Resend Verification Email',
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: _resendCooldown > 0 ? kGrey : kDark,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 28),

              Text(
                'Verifying your email keeps your coaching account secure and ensures booking updates reach you.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: (11.5 * sf).clamp(10.5, 12.5),
                  color: kGrey,
                  height: 1.4,
                ),
              ),

              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
