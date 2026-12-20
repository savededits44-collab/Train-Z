import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../core/utils/validators.dart';
import '../../../../widgets/app_widgets.dart';
import '../../controllers/trainer_auth_controller.dart';
import 'trainer_category_selection_screen.dart';
import 'trainer_login_screen.dart';
import 'trainer_pending_approval_screen.dart';

class TrainerRegisterScreen extends StatefulWidget {
  const TrainerRegisterScreen({super.key});

  @override
  State<TrainerRegisterScreen> createState() => _TrainerRegisterScreenState();
}

class _TrainerRegisterScreenState extends State<TrainerRegisterScreen> {
  final _formKey = GlobalKey<FormState>();

  // Step 1: Trainer pre-signup details (Name, Age, Experience)
  final _nameController = TextEditingController();
  final _ageController = TextEditingController();
  final _experienceController = TextEditingController();

  // Step 2: Account credentials (Email/Password) or Google Sign-Up
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  final _trainerAuthController = TrainerAuthController();

  int _step = 0; // 0 = Name, Age, Experience; 1 = Google Sign-Up or Create Account
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _googleLoading = false;
  String? _inlineError;

  @override
  void dispose() {
    _nameController.dispose();
    _ageController.dispose();
    _experienceController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _trainerAuthController.dispose();
    super.dispose();
  }

  void _proceedToAccountStep() {
    setState(() => _inlineError = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final error = _trainerAuthController.validatePreSignupInfo(
      name: _nameController.text.trim(),
      ageText: _ageController.text.trim(),
      experienceText: _experienceController.text.trim(),
    );

    if (error != null) {
      setState(() => _inlineError = error);
      return;
    }

    setState(() => _step = 1);
  }

  Future<void> _handleGoogleSignUp() async {
    if (_googleLoading) return;
    setState(() {
      _inlineError = null;
      _googleLoading = true;
    });

    final age = int.tryParse(_ageController.text.trim()) ?? 18;
    final exp = double.tryParse(_experienceController.text.trim()) ?? 0.0;

    final success = await _trainerAuthController.signUpWithGoogle(
      name: _nameController.text.trim(),
      age: age,
      experienceYears: exp,
    );

    if (!mounted) return;
    setState(() => _googleLoading = false);

    if (success) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const TrainerPendingApprovalScreen()),
        (route) => false,
      );
    } else if (_trainerAuthController.errorMessage != null) {
      setState(() => _inlineError = _trainerAuthController.errorMessage);
    }
  }

  void _proceedToCategorySelection() {
    setState(() => _inlineError = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final error = _trainerAuthController.validateRegistrationForm(
      name: _nameController.text.trim(),
      email: Validators.sanitizeEmail(_emailController.text),
      phoneNumber: _phoneController.text.trim(),
      password: _passwordController.text,
      confirmPassword: _confirmPasswordController.text,
    );

    if (error != null) {
      setState(() => _inlineError = error);
      return;
    }

    final age = int.tryParse(_ageController.text.trim());
    final exp = double.tryParse(_experienceController.text.trim());

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TrainerCategorySelectionScreen(
          fullName: _nameController.text.trim(),
          email: _emailController.text.trim(),
          phoneNumber: _phoneController.text.trim(),
          password: _passwordController.text,
          confirmPassword: _confirmPasswordController.text,
          age: age,
          initialExperienceYears: exp,
        ),
      ),
    );
  }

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
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: kDark, size: 20),
          onPressed: () {
            if (_step == 1) {
              setState(() {
                _step = 0;
                _inlineError = null;
              });
            } else {
              Navigator.of(context).pop();
            }
          },
        ),
        title: const AppLogo(fontSize: 16),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 12),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(height: (h * 0.015 * sf).clamp(8.0, 20.0)),

                // Step & Portal Badge
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: kDark,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'COACH / TRAINER PORTAL',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: kLime,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      _step == 0 ? 'STEP 1 OF 2' : 'STEP 2 OF 2',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: kGrey,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                Text(
                  _step == 0 ? 'Tell us about\nyour experience.' : 'Create your\ntrainer account.',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (28.0 * sf).clamp(24.0, 34.0),
                    fontWeight: FontWeight.w600,
                    color: kDark,
                    height: 1.15,
                  ),
                ),

                const SizedBox(height: 6),

                Text(
                  _step == 0
                      ? 'Share your name, age, and coaching experience before submitting your hiring request.'
                      : 'Sign up with Google or create an email account to send your hiring request to Super Admin.',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (13.0 * sf).clamp(11.5, 14.0),
                    color: kGrey,
                    height: 1.35,
                  ),
                ),

                SizedBox(height: (h * 0.03 * sf).clamp(18.0, 30.0)),

                if (_inlineError != null) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFEBEE),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFFFCDD2)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Iconsax.warning_2,
                          color: Color(0xFFD32F2F),
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _inlineError!,
                            style: const TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 12,
                              color: Color(0xFFD32F2F),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                if (_step == 0) ...[
                  // Step 1: Full Name
                  AppTextField(
                    controller: _nameController,
                    label: 'Full Name',
                    icon: Iconsax.user,
                    keyboardType: TextInputType.name,
                    validator: Validators.validateName,
                  ),

                  SizedBox(height: (12.0 * sf).clamp(10.0, 16.0)),

                  // Step 1: Age
                  AppTextField(
                    controller: _ageController,
                    label: 'Age (18–80 years)',
                    icon: Iconsax.calendar_1,
                    keyboardType: TextInputType.number,
                    validator: Validators.validateTrainerAge,
                  ),

                  SizedBox(height: (12.0 * sf).clamp(10.0, 16.0)),

                  // Step 1: Years of Experience
                  AppTextField(
                    controller: _experienceController,
                    label: 'Years of Training Experience (e.g. 2.5)',
                    icon: Iconsax.medal_star,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    validator: Validators.validateTrainerExperience,
                  ),

                  SizedBox(height: (h * 0.04 * sf).clamp(24.0, 42.0)),

                  AppPrimaryButton(
                    label: 'Continue',
                    onTap: _proceedToAccountStep,
                  ),
                ] else ...[
                  // Step 2: Google Sign-Up
                  SizedBox(
                    width: double.infinity,
                    height: btnHeight,
                    child: OutlinedButton.icon(
                      onPressed: _googleLoading ? null : _handleGoogleSignUp,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: kDark,
                        side: const BorderSide(color: kDark, width: 1.5),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(btnRadius),
                        ),
                      ),
                      icon: _googleLoading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: kDark,
                              ),
                            )
                          : const Icon(Iconsax.global, size: 18, color: kDark),
                      label: Text(
                        _googleLoading ? 'Signing up...' : 'Sign Up with Google',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: (14.0 * sf).clamp(12.5, 15.5),
                          fontWeight: FontWeight.w700,
                          color: kDark,
                        ),
                      ),
                    ),
                  ),

                  SizedBox(height: (18.0 * sf).clamp(14.0, 22.0)),

                  Row(
                    children: [
                      const Expanded(child: Divider(color: kBorder)),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          'OR CREATE ACCOUNT',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: kGrey,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      const Expanded(child: Divider(color: kBorder)),
                    ],
                  ),

                  SizedBox(height: (18.0 * sf).clamp(14.0, 22.0)),

                  // Email Address
                  AppTextField(
                    controller: _emailController,
                    label: 'Email Address',
                    icon: Iconsax.sms,
                    keyboardType: TextInputType.emailAddress,
                    validator: Validators.validateEmail,
                  ),

                  SizedBox(height: (12.0 * sf).clamp(10.0, 16.0)),

                  // Phone Number
                  AppTextField(
                    controller: _phoneController,
                    label: 'Phone Number (e.g. +91 9876543210)',
                    icon: Iconsax.call,
                    keyboardType: TextInputType.phone,
                    validator: Validators.validatePhone,
                  ),

                  SizedBox(height: (12.0 * sf).clamp(10.0, 16.0)),

                  // Password
                  AppTextField(
                    controller: _passwordController,
                    label: 'Password (8+ chars, Aa1@)',
                    icon: Iconsax.lock,
                    obscure: _obscurePassword,
                    validator: Validators.validatePassword,
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePassword ? Iconsax.eye_slash : Iconsax.eye,
                        size: 18,
                        color: kGrey,
                      ),
                      onPressed: () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                    ),
                  ),

                  const SizedBox(height: 6),
                  Text(
                    'Use at least 8 characters with uppercase, lowercase, number, and symbol.',
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: (11.0 * sf).clamp(10.0, 12.0),
                      color: kGrey,
                    ),
                  ),

                  SizedBox(height: (12.0 * sf).clamp(10.0, 16.0)),

                  // Confirm Password
                  AppTextField(
                    controller: _confirmPasswordController,
                    label: 'Confirm Password',
                    icon: Iconsax.lock_1,
                    obscure: _obscureConfirmPassword,
                    validator: (val) => Validators.validateConfirmPassword(
                      _passwordController.text,
                      val,
                    ),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscureConfirmPassword ? Iconsax.eye_slash : Iconsax.eye,
                        size: 18,
                        color: kGrey,
                      ),
                      onPressed: () => setState(
                        () => _obscureConfirmPassword = !_obscureConfirmPassword,
                      ),
                    ),
                  ),

                  SizedBox(height: (h * 0.035 * sf).clamp(20.0, 36.0)),

                  AppPrimaryButton(
                    label: 'Select Trainer Category',
                    onTap: _proceedToCategorySelection,
                  ),
                ],

                SizedBox(height: (h * 0.03 * sf).clamp(16.0, 28.0)),

                // Already registered link
                Center(
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Already registered as trainer? ',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: (12.5 * sf).clamp(11.0, 13.5),
                          color: kGrey,
                        ),
                      ),
                      GestureDetector(
                        onTap: () {
                          Navigator.of(context).pushReplacement(
                            MaterialPageRoute(
                              builder: (_) => const TrainerLoginScreen(),
                            ),
                          );
                        },
                        child: Text(
                          'Log in',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: (12.5 * sf).clamp(11.0, 13.5),
                            fontWeight: FontWeight.w700,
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
