import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/config/auth_config.dart';
import '../../features/client/presentation/screens/client_home_screen.dart';
import '../../features/client/presentation/screens/client_required_profile_screen.dart';
import '../../features/client/presentation/screens/workout_location_screen.dart';
import '../../features/trainer/presentation/screens/trainer_register_screen.dart';
import '../../features/trainer/presentation/screens/trainer_rejected_screen.dart';
import '../../services/app_startup_permissions_service.dart';
import '../../services/auth_service.dart';
import '../../services/unified_auth_resolver.dart';
import '../../widgets/app_widgets.dart';
import '../../widgets/apple_motion.dart';
import 'email_otp_verification_screen.dart';
import '../../widgets/luxury_google_auth_widgets.dart';
import '../trainer/trainer_dashboard.dart';
import 'role_selection_screen.dart';

/// Unified single-button ("Get In") Google authentication landing screen.
/// First asks the user to continue with Google, then inspects Firestore to
/// send returning users straight into their portal and new users to quick setup.
class GetInScreen extends StatefulWidget {
  const GetInScreen({super.key});

  @override
  State<GetInScreen> createState() => _GetInScreenState();
}

class _GetInScreenState extends State<GetInScreen> {
  final AuthService _authService = AuthService();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _isEmailLoading = false;
  bool _isCreateAccountMode = false;
  bool _obscurePassword = true;
  String? _inlineError;
  String? _inlineInfo;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppStartupPermissionsService.maybeRequestOnFirstLaunch();
      }
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleEmailAuth() async {
    if (_isLoading || _isEmailLoading) return;
    FocusScope.of(context).unfocus();
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (email.isEmpty || !email.contains('@')) {
      setState(() {
        _inlineError = 'Please enter a valid email address.';
        _inlineInfo = null;
      });
      return;
    }
    if (_isCreateAccountMode ? password.length < 6 : password.isEmpty) {
      setState(() {
        _inlineError = _isCreateAccountMode
            ? 'Password must be at least 6 characters.'
            : 'Please enter your password.';
        _inlineInfo = null;
      });
      return;
    }

    setState(() {
      _isEmailLoading = true;
      _inlineError = null;
      _inlineInfo = null;
    });

    try {
      final resolution = _isCreateAccountMode
          ? await _authService.createAccountWithEmailAndResolveFlow(
              email: email,
              password: password,
            )
          : await _authService.signInWithEmailAndResolveFlow(
              email: email,
              password: password,
            );
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() => _isEmailLoading = false);
      _navigateForResolution(resolution);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isEmailLoading = false;
        _inlineError = e
            .toString()
            .replaceAll('AuthException: ', '')
            .replaceAll('RolePermissionException: ', '');
      });
    }
  }

  Future<void> _handleSendOtpLogin() async {
    if (_isLoading || _isEmailLoading) return;
    final email = _emailController.text.trim().toLowerCase();
    if (email.isEmpty || !email.contains('@') || !email.contains('.')) {
      setState(() {
        _inlineError = 'Please enter a valid email address.';
        _inlineInfo = null;
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _isEmailLoading = true;
      _inlineError = null;
      _inlineInfo = null;
    });

    try {
      final res = await _authService.sendEmailOtpForAuth(
        email: email,
        purpose: 'auto',
      );
      if (!mounted) return;
      setState(() => _isEmailLoading = false);

      final resolution = await Navigator.of(context).push<UnifiedAuthResolution>(
        appleRoute(
          EmailOtpVerificationScreen(
            email: email,
            initialCooldownSeconds: res.resendCooldownSeconds,
            purpose: 'auto',
          ),
        ),
      );
      if (!mounted || resolution == null) return;
      HapticFeedback.mediumImpact();
      _navigateForResolution(resolution);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isEmailLoading = false;
        _inlineError = e
            .toString()
            .replaceAll('EmailOtpException: ', '')
            .replaceAll('AuthException: ', '');
      });
    }
  }

  Future<void> _handleForgotPassword() async {
    if (_isLoading || _isEmailLoading) return;
    FocusScope.of(context).unfocus();
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      setState(() {
        _inlineError = 'Enter your email address first to reset your password.';
        _inlineInfo = null;
      });
      return;
    }
    setState(() {
      _isEmailLoading = true;
      _inlineError = null;
      _inlineInfo = null;
    });
    try {
      await _authService.sendPasswordResetEmail(email);
      if (!mounted) return;
      setState(() {
        _isEmailLoading = false;
        _inlineInfo =
            'Password reset link sent to $email. Check your inbox or spam folder.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isEmailLoading = false;
        _inlineError = e
            .toString()
            .replaceAll('AuthException: ', '')
            .replaceAll('firebase_auth/', '');
      });
    }
  }

  Future<void> _handleGetIn() async {
    if (_isLoading || _isEmailLoading) return;
    setState(() {
      _isLoading = true;
      _inlineError = null;
      _inlineInfo = null;
    });

    try {
      final resolution = await _authService.signInWithGoogleAndResolveFlow();
      if (!mounted) return;

      if (resolution == null) {
        setState(() => _isLoading = false);
        return; // User cancelled Google picker
      }

      HapticFeedback.mediumImpact();
      setState(() => _isLoading = false);
      _navigateForResolution(resolution);
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      final msg = e.message ?? '';
      if (e.code == 'sign_in_canceled') return;
      if (msg.contains('ApiException: 10') || msg.contains('DEVELOPER_ERROR')) {
        setState(() {
          _inlineError =
              'Google Sign-In is not configured for this build (missing SHA-1 / OAuth client).';
        });
      } else if (e.code == 'network_error' || msg.contains('ApiException: 7')) {
        setState(() {
          _inlineError =
              'Network error during Google Sign-In. Please check your internet connection.';
        });
      } else {
        setState(() {
          _inlineError = 'Google Sign-In failed (${e.code}). Please try again.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _inlineError = e
            .toString()
            .replaceAll('AuthException: ', '')
            .replaceAll('RolePermissionException: ', '');
      });
    }
  }

  void _navigateForResolution(UnifiedAuthResolution resolution) {
    switch (resolution.step) {
      case UnifiedAuthNextStep.pickRole:
        Navigator.of(context).push(
          appleRoute(const RoleSelectionScreen(isPostAuthRolePick: true)),
        );
        break;

      case UnifiedAuthNextStep.clientProfileSetup:
        Navigator.of(context).pushAndRemoveUntil(
          appleRoute(
            ClientRequiredProfileScreen(
              initialUser: resolution.userModel,
              initialProfile: resolution.clientProfile,
            ),
          ),
          (route) => false,
        );
        break;

      case UnifiedAuthNextStep.clientLocationSetup:
        Navigator.of(context).pushAndRemoveUntil(
          appleRoute(const WorkoutLocationScreen(isOnboardingStep: true)),
          (route) => false,
        );
        break;

      case UnifiedAuthNextStep.clientHome:
        Navigator.of(context).pushAndRemoveUntil(
          appleRoute(const ClientHomeScreen()),
          (route) => false,
        );
        break;

      case UnifiedAuthNextStep.trainerOnboarding:
        Navigator.of(context).push(
          appleRoute(const TrainerRegisterScreen(fromUnifiedGetIn: true)),
        );
        break;

      case UnifiedAuthNextStep.trainerPendingApproval:
        Navigator.of(context).pushAndRemoveUntil(
          appleRoute(const TrainerDashboard()),
          (route) => false,
        );
        break;

      case UnifiedAuthNextStep.trainerApprovedDashboard:
        final uid =
            resolution.trainerProfile?.uid ?? resolution.userModel?.uid;
        Navigator.of(context).pushAndRemoveUntil(
          appleRoute(TrainerDashboard(trainerId: uid)),
          (route) => false,
        );
        break;

      case UnifiedAuthNextStep.trainerRejected:
        final prof = resolution.trainerProfile;
        if (prof != null) {
          Navigator.of(context).pushAndRemoveUntil(
            appleRoute(TrainerRejectedScreen(profile: prof)),
            (route) => false,
          );
        } else {
          Navigator.of(context).push(
            appleRoute(const TrainerRegisterScreen(fromUnifiedGetIn: true)),
          );
        }
        break;

      case UnifiedAuthNextStep.suspended:
        setState(() {
          _inlineError =
              'Your account is currently suspended. Please contact support@trainz.app.';
        });
        break;

      case UnifiedAuthNextStep.adminBlocked:
        setState(() {
          _inlineError =
              'Admin accounts must sign in through the Train Z Admin web portal.';
        });
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final w = MediaQuery.of(context).size.width;
    final h = MediaQuery.of(context).size.height;
    final hPad = (w * 0.072).clamp(18.0, 32.0);

    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          // Subtle ambient lime top-right halo for depth without visual noise
          Positioned(
            top: -80,
            right: -60,
            child: IgnorePointer(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      kLime.withValues(alpha: 0.14),
                      kLime.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: hPad),
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: IntrinsicHeight(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(height: (h * 0.025 * sf).clamp(14.0, 28.0)),

                        // Top Brand & Portal Pill (wrap-safe at 360px)
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              const AppLogo(fontSize: 19),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: kDark,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: const BoxDecoration(
                                        color: kLime,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      '1-ON-1 TRAINING',
                                      style: TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: (9.8 * sf).clamp(9.0, 11.5),
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 1.0,
                                        color: kLime,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        SizedBox(height: (h * 0.04 * sf).clamp(22.0, 42.0)),

                        // Expressive Luxury Typography
                        TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0.0, end: 1.0),
                          duration: const Duration(milliseconds: 450),
                          curve: Curves.easeOutCubic,
                          builder: (context, value, child) => Opacity(
                            opacity: value,
                            child: Transform.translate(
                              offset: Offset(0, 14 * (1 - value)),
                              child: child,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'PERSONAL FITNESS AT HOME',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: (10.5 * sf).clamp(9.5, 12.0),
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1.6,
                                  color: kGrey,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'Train Better.\nGet In.',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: (38.0 * sf).clamp(32.0, 46.0),
                                  fontWeight: FontWeight.w700,
                                  color: kDark,
                                  height: 1.05,
                                  letterSpacing: -0.9,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                AuthConfig.googleOnlyMode
                                    ? 'One Google sign-in for athletes and coaches — start fresh or pick up right where you left off.'
                                    : 'Sign in with Google or email for athletes and coaches — start fresh or pick up right where you left off.',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: (13.5 * sf).clamp(12.0, 15.0),
                                  color: const Color(0xFF5C626B),
                                  height: 1.48,
                                ),
                              ),
                            ],
                          ),
                        ),

                        SizedBox(height: (h * 0.03 * sf).clamp(18.0, 30.0)),

                        // Bespoke Obsidian Membership Card
                        _LuxuryMembershipCard(sf: sf),

                        const Spacer(),
                        SizedBox(height: (h * 0.025 * sf).clamp(16.0, 26.0)),

                        if (_inlineError != null) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(13),
                            margin: const EdgeInsets.only(bottom: 14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFEBEE),
                              borderRadius: BorderRadius.circular(14),
                              border:
                                  Border.all(color: const Color(0xFFFFCDD2)),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Iconsax.warning_2,
                                  color: Color(0xFFD32F2F),
                                  size: 18,
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    _inlineError!,
                                    style: const TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 12,
                                      color: Color(0xFFD32F2F),
                                      fontWeight: FontWeight.w500,
                                      height: 1.35,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        if (_inlineInfo != null) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(13),
                            margin: const EdgeInsets.only(bottom: 14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFECFDF5),
                              borderRadius: BorderRadius.circular(14),
                              border:
                                  Border.all(color: const Color(0xFFA7F3D0)),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Iconsax.tick_circle,
                                  color: Color(0xFF059669),
                                  size: 18,
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    _inlineInfo!,
                                    style: const TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 12,
                                      color: Color(0xFF065F46),
                                      fontWeight: FontWeight.w500,
                                      height: 1.35,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        // Google CTA
                        LuxuryGoogleContinueButton(
                          label: _isLoading
                              ? 'Signing you in...'
                              : 'Get In with Google',
                          loading: _isLoading,
                          onTap: _handleGetIn,
                          securityCaption: AuthConfig.googleOnlyMode
                              ? 'Safe & password-free · Protected by Google'
                              : 'Fastest way in · Protected by Google',
                        ),

                        if (!AuthConfig.googleOnlyMode) ...[
                          const SizedBox(height: 18),
                          Row(
                            children: [
                              Expanded(
                                child: Divider(
                                  color: const Color(0xFFE5E7EB),
                                  height: 1,
                                ),
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 12),
                                child: Text(
                                  'OR WITH EMAIL',
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: (10.5 * sf).clamp(9.5, 11.5),
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 1.1,
                                    color: kGrey,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Divider(
                                  color: const Color(0xFFE5E7EB),
                                  height: 1,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8F9FA),
                              borderRadius: BorderRadius.circular(20),
                              border:
                                  Border.all(color: const Color(0xFFEAECEF)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // Sign In / Create Account pill toggle
                                Container(
                                  padding: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFECEEF2),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: GestureDetector(
                                          onTap: () => setState(() {
                                            _isCreateAccountMode = false;
                                            _inlineError = null;
                                            _inlineInfo = null;
                                          }),
                                          child: AnimatedContainer(
                                            duration: const Duration(
                                                milliseconds: 180),
                                            padding: const EdgeInsets.symmetric(
                                                vertical: 9),
                                            decoration: BoxDecoration(
                                              color: !_isCreateAccountMode
                                                  ? kDark
                                                  : Colors.transparent,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            alignment: Alignment.center,
                                            child: Text(
                                              'Sign In',
                                              style: TextStyle(
                                                fontFamily: 'Outfit',
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                color: !_isCreateAccountMode
                                                    ? kLime
                                                    : kGrey,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: GestureDetector(
                                          onTap: () => setState(() {
                                            _isCreateAccountMode = true;
                                            _inlineError = null;
                                            _inlineInfo = null;
                                          }),
                                          child: AnimatedContainer(
                                            duration: const Duration(
                                                milliseconds: 180),
                                            padding: const EdgeInsets.symmetric(
                                                vertical: 9),
                                            decoration: BoxDecoration(
                                              color: _isCreateAccountMode
                                                  ? kDark
                                                  : Colors.transparent,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            alignment: Alignment.center,
                                            child: Text(
                                              'Create Account',
                                              style: TextStyle(
                                                fontFamily: 'Outfit',
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w700,
                                                color: _isCreateAccountMode
                                                    ? kLime
                                                    : kGrey,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 14),
                                TextField(
                                  controller: _emailController,
                                  keyboardType: TextInputType.emailAddress,
                                  textInputAction: TextInputAction.next,
                                  autocorrect: false,
                                  style: const TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 13.5,
                                    color: kDark,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: 'Email address',
                                    prefixIcon: const Icon(
                                      Iconsax.sms,
                                      size: 18,
                                      color: kGrey,
                                    ),
                                    filled: true,
                                    fillColor: Colors.white,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 13),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: const BorderSide(
                                          color: Color(0xFFE5E7EB)),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: const BorderSide(
                                          color: Color(0xFFE5E7EB)),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide:
                                          const BorderSide(color: kDark),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _passwordController,
                                  obscureText: _obscurePassword,
                                  textInputAction: TextInputAction.done,
                                  onSubmitted: (_) => _handleEmailAuth(),
                                  style: const TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 13.5,
                                    color: kDark,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: _isCreateAccountMode
                                        ? 'Password (min 6 characters)'
                                        : 'Password',
                                    prefixIcon: const Icon(
                                      Iconsax.lock_1,
                                      size: 18,
                                      color: kGrey,
                                    ),
                                    suffixIcon: IconButton(
                                      icon: Icon(
                                        _obscurePassword
                                            ? Iconsax.eye_slash
                                            : Iconsax.eye,
                                        size: 18,
                                        color: kGrey,
                                      ),
                                      onPressed: () => setState(() =>
                                          _obscurePassword = !_obscurePassword),
                                    ),
                                    filled: true,
                                    fillColor: Colors.white,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 13),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: const BorderSide(
                                          color: Color(0xFFE5E7EB)),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: const BorderSide(
                                          color: Color(0xFFE5E7EB)),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide:
                                          const BorderSide(color: kDark),
                                    ),
                                  ),
                                ),
                                if (!_isCreateAccountMode)
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: TextButton(
                                      onPressed: _isEmailLoading
                                          ? null
                                          : _handleForgotPassword,
                                      style: TextButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 4, vertical: 6),
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      child: const Text(
                                        'Forgot Password?',
                                        style: TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: kDark,
                                        ),
                                      ),
                                    ),
                                  )
                                else
                                  const SizedBox(height: 12),
                                const SizedBox(height: 4),
                                SizedBox(
                                  height: 48,
                                  child: ElevatedButton(
                                    onPressed: (_isLoading || _isEmailLoading)
                                        ? null
                                        : _handleEmailAuth,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: kDark,
                                      foregroundColor: kLime,
                                      elevation: 0,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(13),
                                      ),
                                    ),
                                    child: _isEmailLoading
                                        ? const SizedBox(
                                            width: 20,
                                            height: 20,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2.2,
                                              color: kLime,
                                            ),
                                          )
                                        : Text(
                                            _isCreateAccountMode
                                                ? 'Create Account with Email'
                                                : 'Sign In with Email',
                                            style: const TextStyle(
                                              fontFamily: 'Outfit',
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                              color: kLime,
                                            ),
                                          ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                SizedBox(
                                  height: 44,
                                  child: OutlinedButton(
                                    onPressed: (_isLoading || _isEmailLoading)
                                        ? null
                                        : _handleSendOtpLogin,
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: kDark,
                                      side: const BorderSide(
                                        color: Color(0xFFD1D5DB),
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(13),
                                      ),
                                    ),
                                    child: const Text(
                                      'Send OTP (Passwordless)',
                                      style: TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        SizedBox(height: (h * 0.03 * sf).clamp(18.0, 30.0)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LuxuryMembershipCard extends StatelessWidget {
  final double sf;

  const _LuxuryMembershipCard({required this.sf});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 560),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - value)),
          child: child,
        ),
      ),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: kDark,
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.16),
              blurRadius: 26,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Stack(
            children: [
              // Subtle ambient lime radial glow
              Positioned(
                top: -54,
                right: -36,
                child: Container(
                  width: 175,
                  height: 175,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        kLime.withValues(alpha: 0.22),
                        kLime.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
              // Subtle architectural monogram watermark
              Positioned(
                right: 16,
                bottom: -14,
                child: IgnorePointer(
                  child: Text(
                    'Z',
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 110,
                      fontWeight: FontWeight.w800,
                      color: Colors.white.withValues(alpha: 0.035),
                      height: 1,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.all((20.0 * sf).clamp(16.0, 24.0)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Card header row
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Text(
                            'ATHLETES & COACHES',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (10.0 * sf).clamp(9.0, 11.5),
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.3,
                              color: kLime,
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Iconsax.verify,
                                size: 13,
                                color: Colors.white70,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'VERIFIED NETWORK',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: (9.5 * sf).clamp(8.5, 11.0),
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.8,
                                  color: Colors.white.withValues(alpha: 0.7),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: (14.0 * sf).clamp(10.0, 18.0)),
                    Text(
                      'Home Workouts.\nVerified Coaches.',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (22.0 * sf).clamp(19.0, 26.0),
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        height: 1.16,
                      ),
                    ),
                    SizedBox(height: (16.0 * sf).clamp(12.0, 20.0)),

                    // Two clear glass role tiles inside the card
                    Row(
                      children: [
                        Expanded(
                          child: _CardAudienceTile(
                            icon: Iconsax.user,
                            title: 'Clients',
                            caption: 'Book trusted trainers',
                            sf: sf,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _CardAudienceTile(
                            icon: Iconsax.teacher,
                            title: 'Trainers',
                            caption: 'Coach & grow income',
                            sf: sf,
                          ),
                        ),
                      ],
                    ),

                    SizedBox(height: (14.0 * sf).clamp(10.0, 16.0)),
                    Container(
                      width: double.infinity,
                      height: 1,
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 1),
                          child: Icon(
                            Iconsax.flash_1,
                            size: 13,
                            color: kLime,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            'New here? Set up in a minute. Been here before? Go straight in.',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (11.2 * sf).clamp(10.2, 12.5),
                              color: Colors.white.withValues(alpha: 0.78),
                              height: 1.38,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CardAudienceTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String caption;
  final double sf;

  const _CardAudienceTile({
    required this.icon,
    required this.title,
    required this.caption,
    required this.sf,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: kLime),
          const SizedBox(height: 7),
          Text(
            title,
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (13.0 * sf).clamp(11.5, 14.5),
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            caption,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (10.5 * sf).clamp(9.5, 11.8),
              color: Colors.white.withValues(alpha: 0.65),
              height: 1.25,
            ),
          ),
        ],
      ),
    );
  }
}
