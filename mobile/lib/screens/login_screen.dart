import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../core/config/auth_config.dart';
import '../features/client/client_feature.dart';
import '../features/trainer/trainer_feature.dart';
import '../services/auth_service.dart';
import '../services/client_address_service.dart';
import '../services/firestore_service.dart';
import '../services/trainer_profile_service.dart';
import '../shared/models/client_profile_model.dart';
import '../shared/models/trainer_profile_model.dart';
import '../shared/models/user_model.dart';
import '../widgets/app_widgets.dart';
import '../widgets/luxury_google_auth_widgets.dart';
import 'onboarding/role_selection_screen.dart';
import 'trainer/trainer_dashboard.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _fadeSlide;

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _loading = false;

  @override
  void initState() {
    super.initState();

    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
        systemNavigationBarContrastEnforced: false,
      ),
    );

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _fadeSlide = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _navigateAfterAuth({
    String? role,
    required bool isOnboarded,
  }) {
    if (!mounted) return;
    if (isOnboarded && role != null) {
      if (role.toLowerCase() == 'trainer') {
        final uid = AuthService().currentUser?.uid;
        if (uid != null) {
          AuthService().getTrainerProfile(uid).then((prof) {
            if (!mounted) return;
            if (prof == null || prof.verificationStatus == TrainerVerificationStatus.pending) {
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => const TrainerPendingApprovalScreen()),
              );
            } else if (prof.verificationStatus == TrainerVerificationStatus.rejected) {
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => TrainerRejectedScreen(profile: prof)),
              );
            } else {
              TrainerProfileService.instance.populateFromModel(prof);
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => TrainerDashboard(trainerId: uid)),
              );
            }
          });
          return;
        }
      }
      if (role.toLowerCase() == 'client') {
        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid != null && uid.isNotEmpty) {
          Future.wait([
            AuthService().getUserModel(uid),
            FirestoreService().getClientProfile(uid),
            ClientAddressService.instance.getDefaultAddress(uid).catchError((_) => null),
          ]).then((results) {
            if (!mounted) return;
            final userModel = results[0] as UserModel?;
            final clientProfile = results[1] as ClientProfileModel?;
            final defaultAddress = results[2];
            final hasAllDetails = ClientProfileModel.hasRequiredDetails(
              user: userModel,
              profile: clientProfile,
            );
            Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute(
                builder: (_) => !hasAllDetails
                    ? ClientRequiredProfileScreen(
                        initialUser: userModel,
                        initialProfile: clientProfile,
                      )
                    : (defaultAddress != null
                        ? const ClientHomeScreen()
                        : const WorkoutLocationScreen(isOnboardingStep: true)),
              ),
              (route) => false,
            );
          }).catchError((_) {
            if (!mounted) return;
            Navigator.of(context).pushAndRemoveUntil(
              MaterialPageRoute(
                builder: (_) => const ClientRequiredProfileScreen(),
              ),
              (route) => false,
            );
          });
          return;
        }
      }
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => const ClientHomeScreen(),
        ),
        (route) => false,
      );
    } else if (role?.toLowerCase() == 'client') {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => const ClientRequiredProfileScreen(),
        ),
        (route) => false,
      );
    } else {
      // Role selection and onboarding needed
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => const RoleSelectionScreen(),
        ),
      );
    }
  }

  void _handleLogin() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    if (email.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter both email and password.'),
          backgroundColor: Color(0xFF111111),
        ),
      );
      return;
    }

    setState(() => _loading = true);
    try {
      final credential = await AuthService().signInWithEmail(
        email: email,
        password: password,
      );

      final user = credential.user;
      String? role;
      bool isOnboarded = false;

      if (user != null) {
        final isGoogle = user.providerData.any((p) => p.providerId == 'google.com');
        final profile = await AuthService().getUserProfile(user.uid);
        final isVerified = user.emailVerified ||
            isGoogle ||
            (profile?['isEmailVerified'] == true);

        if (!isVerified) {
          if (!mounted) return;
          setState(() => _loading = false);
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => ClientEmailVerificationScreen(email: user.email ?? ''),
            ),
          );
          return;
        }

        if (profile != null) {
          role = profile['role'] as String?;
          isOnboarded = profile['onboarded'] == true || profile['isOnboarded'] == true;
        }
      }

      if (!mounted) return;
      setState(() => _loading = false);

      _navigateAfterAuth(
        role: role,
        isOnboarded: isOnboarded,
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      String msg = 'Authentication failed. Please check your credentials.';
      if (e.code == 'user-not-found') {
        msg = 'No user found for that email.';
      } else if (e.code == 'wrong-password') {
        msg = 'Incorrect password.';
      } else if (e.code == 'invalid-email') {
        msg = 'The email address is badly formatted.';
      } else if (e.code == 'invalid-credential') {
        msg = 'Invalid email or password.';
      } else if (e.message != null) {
        msg = e.message!;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: const Color(0xFFE53935),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Sign-in error: $e'),
          backgroundColor: const Color(0xFFE53935),
        ),
      );
    }
  }

  void _handleGoogleLogin() async {
    setState(() => _loading = true);
    try {
      final credential = await AuthService().signInWithGoogle();
      if (!mounted) return;
      setState(() => _loading = false);

      if (credential == null) return; // User cancelled

      final user = credential.user;
      String? role;
      bool isOnboarded = false;

      if (user != null) {
        final isGoogle = user.providerData.any((p) => p.providerId == 'google.com');
        final profile = await AuthService().getUserProfile(user.uid);
        final isVerified = user.emailVerified ||
            isGoogle ||
            (profile?['isEmailVerified'] == true);

        if (!isVerified) {
          if (!mounted) return;
          setState(() => _loading = false);
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => ClientEmailVerificationScreen(email: user.email ?? ''),
            ),
          );
          return;
        }

        if (profile != null) {
          role = profile['role'] as String?;
          isOnboarded = profile['onboarded'] == true || profile['isOnboarded'] == true;
        }
      }

      if (!mounted) return;
      _navigateAfterAuth(
        role: role,
        isOnboarded: isOnboarded,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Google Sign-In: $e'),
          backgroundColor: const Color(0xFFE53935),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final double w = mq.size.width;
    final double h = mq.size.height;
    final double sf = scaleFactor(context);

    final double hPad = (w * 0.072).clamp(18.0, 32.0);
    final double topGap = (h * 0.045 * sf).clamp(24.0, 48.0);
    final double headingTop = (h * 0.04 * sf).clamp(20.0, 40.0);
    final double afterSub = (h * 0.04 * sf).clamp(20.0, 38.0);
    final double fieldGap = (h * 0.016 * sf).clamp(10.0, 16.0);
    final double btnTop = (h * 0.030 * sf).clamp(16.0, 30.0);
    final double divGap = (h * 0.018 * sf).clamp(10.0, 18.0);
    final double headingSize = (32.0 * sf).clamp(24.0, 38.0);
    final double subSize = (13.0 * sf).clamp(11.0, 14.0);

    return Scaffold(
      backgroundColor: Colors.white,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: _fadeSlide,
          builder: (context, child) => Opacity(
            opacity: _fadeSlide.value,
            child: Transform.translate(
              offset: Offset(0, 20 * (1 - _fadeSlide.value)),
              child: child,
            ),
          ),
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: hPad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(height: topGap),

                const AppLogo(fontSize: 16),

                SizedBox(height: headingTop),

                Text(
                  'Welcome\nback.',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: headingSize,
                    fontWeight: FontWeight.w600,
                    color: kDark,
                    height: 1.15,
                  ),
                ),

                const SizedBox(height: 6),

                Text(
                  'Sign in to access your workouts & sessions.',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: subSize,
                    fontWeight: FontWeight.w400,
                    color: kGrey,
                  ),
                ),

                SizedBox(height: afterSub),

                if (AuthConfig.googleOnlyMode) ...[
                  LuxuryAuthShowcaseCard(
                    eyebrow: 'GOOGLE-ONLY SIGN IN',
                    title: 'Pick up right\nwhere you left off.',
                    subtitle:
                        'Connect your Google account to jump straight into your workouts, trainer schedule & sessions.',
                    highlights: const [
                      (icon: Iconsax.flash_1, label: 'Instant Sync'),
                      (icon: Iconsax.shield_tick, label: 'Google Secured'),
                    ],
                    sf: sf,
                  ),
                  SizedBox(height: btnTop),
                  LuxuryGoogleContinueButton(
                    label: 'Continue with Google',
                    loading: _loading,
                    onTap: _handleGoogleLogin,
                  ),
                ] else ...[
                  AppTextField(
                    controller: _emailController,
                    label: 'Email',
                    keyboardType: TextInputType.emailAddress,
                    icon: Iconsax.sms,
                  ),

                  SizedBox(height: fieldGap),

                  AppTextField(
                    controller: _passwordController,
                    label: 'Password',
                    obscure: _obscurePassword,
                    icon: Iconsax.lock,
                    suffixIcon: IconButton(
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                      icon: Icon(
                        _obscurePassword ? Iconsax.eye_slash : Iconsax.eye,
                        size: 18,
                        color: const Color(0xFFAAAAAA),
                      ),
                    ),
                  ),

                  const SizedBox(height: 8),

                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ClientForgotPasswordScreen(
                              initialEmail: _emailController.text.trim(),
                            ),
                          ),
                        );
                      },
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        'Forgot password?',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: subSize - 1,
                          fontWeight: FontWeight.w500,
                          color: kDark,
                        ),
                      ),
                    ),
                  ),

                  SizedBox(height: btnTop),

                  AppPrimaryButton(
                    label: 'Log In',
                    loading: _loading,
                    onTap: _handleLogin,
                  ),

                  SizedBox(height: divGap),
                  const OrDivider(),
                  SizedBox(height: divGap),

                  GoogleSignInButton(
                    onTap: _handleGoogleLogin,
                  ),
                ],

                SizedBox(height: (h * 0.045 * sf).clamp(20.0, 38.0)),

                Center(
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        "Don't have an account?  ",
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: subSize - 1,
                          color: kGrey,
                        ),
                      ),
                      GestureDetector(
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const ClientRegisterScreen(),
                            ),
                          );
                        },
                        child: Text(
                          'Sign up',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: subSize - 1,
                            fontWeight: FontWeight.w500,
                            color: kDark,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
