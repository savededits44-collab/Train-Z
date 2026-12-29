import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../core/config/auth_config.dart';
import '../../../../core/utils/validators.dart';
import '../../../../services/auth_service.dart';
import '../../../../services/storage_service.dart';
import '../../../../shared/models/trainer_profile_model.dart';
import '../../../../shared/models/training_plan_model.dart';
import '../../../../shared/models/user_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';
import '../../../../widgets/luxury_google_auth_widgets.dart';
import '../../controllers/trainer_auth_controller.dart';
import 'trainer_category_selection_screen.dart';
import 'trainer_login_screen.dart';
import 'trainer_pending_approval_screen.dart';

class TrainerRegisterScreen extends StatefulWidget {
  final bool fromUnifiedGetIn;
  final String? initialSelfiePath;

  const TrainerRegisterScreen({
    super.key,
    this.fromUnifiedGetIn = false,
    this.initialSelfiePath,
  });

  @override
  State<TrainerRegisterScreen> createState() => _TrainerRegisterScreenState();
}

class _TrainerRegisterScreenState extends State<TrainerRegisterScreen> {
  final _formKey = GlobalKey<FormState>();

  // Step 1: Personal Coach Profile
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _ageController = TextEditingController();
  final _experienceController = TextEditingController();
  final _bioController = TextEditingController();

  // Step 2: Area & Preferred Direct Session Rate
  final _serviceAreaController = TextEditingController();
  final _rateController = TextEditingController(text: '500');

  // Step 3 (Email/Password fallback when Google-only mode is disabled)
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  final _trainerAuthController = TrainerAuthController();

  static const Color _cardBorder = Color(0xFFEAECEF);
  static const Color _surfaceBg = Color(0xFFF9FAFB);

  static const List<({String code, String label})> _dayOptions = [
    (code: 'MON', label: 'Mon'),
    (code: 'TUE', label: 'Tue'),
    (code: 'WED', label: 'Wed'),
    (code: 'THU', label: 'Thu'),
    (code: 'FRI', label: 'Fri'),
    (code: 'SAT', label: 'Sat'),
    (code: 'SUN', label: 'Sun'),
  ];

  static const List<String> _specialtyOptions = [
    'Strength & Conditioning',
    'Fat Loss',
    'Muscle Gain',
    'Functional Training',
    'Yoga & Mobility',
    'HIIT & Cardio',
    'Calisthenics',
    'Posture & Rehab',
  ];

  static const List<({String label, TimeOfDay start, TimeOfDay end})>
      _hourPresets = [
    (
      label: 'All Day (6 AM – 9 PM)',
      start: TimeOfDay(hour: 6, minute: 0),
      end: TimeOfDay(hour: 21, minute: 0),
    ),
    (
      label: 'Morning (6 AM – 12 PM)',
      start: TimeOfDay(hour: 6, minute: 0),
      end: TimeOfDay(hour: 12, minute: 0),
    ),
    (
      label: 'Evening (4 PM – 9 PM)',
      start: TimeOfDay(hour: 16, minute: 0),
      end: TimeOfDay(hour: 21, minute: 0),
    ),
  ];

  static const List<int> _ratePresets = [500, 700, 1000, 1500];

  int _step = 0; // 0 = Profile & Bio; 1 = Area, Schedule & Hybrid Pricing; 2 = Hybrid Guide & Submit
  bool _movingForward = true;
  final ImagePicker _imagePicker = ImagePicker();
  File? _selfieFile;
  bool _pickingSelfie = false;
  Gender? _selectedGender;
  TrainsGenderPreference _trainsGenderPreference = TrainsGenderPreference.anyone;
  final Set<String> _selectedSpecialties = {'Strength & Conditioning'};
  final Set<String> _selectedWorkingDays = {'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'};
  TimeOfDay _startTime = const TimeOfDay(hour: 6, minute: 0);
  TimeOfDay _endTime = const TimeOfDay(hour: 21, minute: 0);
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _googleLoading = false;
  String? _inlineError;

  int get _parsedHourlyRate {
    final parsed = int.tryParse(_rateController.text.trim());
    if (parsed == null || parsed <= 0) return 500;
    return parsed;
  }

  Future<void> _pickSelfie(ImageSource source) async {
    if (_pickingSelfie) return;
    setState(() {
      _pickingSelfie = true;
      _inlineError = null;
    });
    try {
      final XFile? picked = await _imagePicker.pickImage(
        source: source,
        preferredCameraDevice: CameraDevice.front,
        maxWidth: 640,
        maxHeight: 640,
        imageQuality: 60,
      );
      if (!mounted) return;
      if (picked == null) {
        setState(() => _pickingSelfie = false);
        return;
      }
      final file = File(picked.path);
      final bytes = await file.length();
      if (!mounted) return;
      if (bytes > StorageService.maxProfileImageBytes) {
        setState(() {
          _pickingSelfie = false;
          _inlineError = 'Selfie image must be smaller than 5 MB.';
        });
        return;
      }
      setState(() {
        _selfieFile = file;
        _pickingSelfie = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _pickingSelfie = false;
        _inlineError =
            'Could not access camera or gallery. Please check permissions and try again.';
      });
    }
  }

  static int _timeToMinutes(TimeOfDay t) => t.hour * 60 + t.minute;

  static String _formatTime12h(TimeOfDay t) {
    final hour12 = t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod;
    final hh = hour12.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    final suffix = t.period == DayPeriod.am ? 'AM' : 'PM';
    return '$hh:$mm $suffix';
  }

  String get _formattedWorkingHours =>
      '${_formatTime12h(_startTime)} - ${_formatTime12h(_endTime)}';

  List<String> get _orderedWorkingDays => [
    for (final d in _dayOptions)
      if (_selectedWorkingDays.contains(d.code)) d.code,
  ];

  Future<void> _pickWorkingTime({required bool isStart}) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: isStart ? _startTime : _endTime,
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: kDark,
              onPrimary: kLime,
              onSurface: kDark,
              secondary: kLime,
              onSecondary: kDark,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked == null || !mounted) return;
    setState(() {
      _inlineError = null;
      if (isStart) {
        _startTime = picked;
      } else {
        _endTime = picked;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialSelfiePath != null &&
        widget.initialSelfiePath!.trim().isNotEmpty) {
      _selfieFile = File(widget.initialSelfiePath!.trim());
    }
    if (widget.fromUnifiedGetIn) {
      final googleName = AuthService().currentUser?.displayName?.trim() ?? '';
      if (googleName.isNotEmpty) {
        _nameController.text = googleName;
      }
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _ageController.dispose();
    _experienceController.dispose();
    _bioController.dispose();
    _serviceAreaController.dispose();
    _rateController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _trainerAuthController.dispose();
    super.dispose();
  }

  void _proceedFromProfileStep() {
    setState(() => _inlineError = null);
    if (_selfieFile == null) {
      setState(
        () => _inlineError =
            'Please take a coach selfie or choose a photo — clients see it with your profile.',
      );
      return;
    }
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

    final phoneError = Validators.validatePhone(_phoneController.text.trim());
    if (phoneError != null) {
      setState(() => _inlineError = phoneError);
      return;
    }

    final bioError = TrainerAuthController.validateBioStatic(_bioController.text);
    if (bioError != null) {
      setState(() => _inlineError = bioError);
      return;
    }

    if (_selectedGender == null) {
      setState(() => _inlineError = 'Please select your gender.');
      return;
    }

    HapticFeedback.selectionClick();
    setState(() {
      _movingForward = true;
      _step = 1;
    });
  }

  void _proceedFromScheduleAndPayStep() {
    setState(() => _inlineError = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final areaError =
        TrainerAuthController.validateServiceAreaStatic(_serviceAreaController.text);
    if (areaError != null) {
      setState(() => _inlineError = areaError);
      return;
    }

    if (_selectedSpecialties.isEmpty) {
      setState(() => _inlineError = 'Please select at least one specialty.');
      return;
    }
    if (_selectedWorkingDays.isEmpty) {
      setState(() => _inlineError = 'Please select at least one working day.');
      return;
    }
    if (_timeToMinutes(_endTime) <= _timeToMinutes(_startTime)) {
      setState(
        () => _inlineError = 'End working time must be after start time.',
      );
      return;
    }

    final rateError =
        TrainerAuthController.validatePreferredRateStatic(_rateController.text);
    if (rateError != null) {
      setState(() => _inlineError = rateError);
      return;
    }

    HapticFeedback.selectionClick();
    setState(() {
      _movingForward = true;
      _step = 2;
    });
  }

  Future<void> _handleGoogleSignUp() async {
    if (_googleLoading) return;
    setState(() {
      _inlineError = null;
      _googleLoading = true;
    });

    final age = int.tryParse(_ageController.text.trim()) ?? 18;
    final exp = double.tryParse(_experienceController.text.trim()) ?? 0.0;
    final cleanPhone = _phoneController.text.trim();
    final cleanBio = _bioController.text.trim();
    final cleanArea = _serviceAreaController.text.trim();

    final success = widget.fromUnifiedGetIn
        ? await _trainerAuthController.submitUnifiedGoogleTrainerProfile(
            name: _nameController.text.trim(),
            age: age,
            experienceYears: exp,
            gender: _selectedGender,
            trainsGenderPreference: _trainsGenderPreference,
            specialties: _selectedSpecialties.toList(),
            workingDays: _orderedWorkingDays,
            workingHours: _formattedWorkingHours,
            phoneNumber: cleanPhone,
            bio: cleanBio,
            serviceArea: cleanArea,
            hourlyRate: _parsedHourlyRate,
            selfieFile: _selfieFile,
          )
        : await _trainerAuthController.signUpWithGoogle(
            name: _nameController.text.trim(),
            age: age,
            experienceYears: exp,
            gender: _selectedGender,
            trainsGenderPreference: _trainsGenderPreference,
            specialties: _selectedSpecialties.toList(),
            workingDays: _orderedWorkingDays,
            workingHours: _formattedWorkingHours,
            phoneNumber: cleanPhone,
            bio: cleanBio,
            serviceArea: cleanArea,
            hourlyRate: _parsedHourlyRate,
            selfieFile: _selfieFile,
          );

    if (!mounted) return;
    setState(() => _googleLoading = false);

    if (success) {
      Navigator.of(context).pushAndRemoveUntil(
        appleRoute(const TrainerPendingApprovalScreen()),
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
      appleRoute(
        TrainerCategorySelectionScreen(
          fullName: _nameController.text.trim(),
          email: _emailController.text.trim(),
          phoneNumber: _phoneController.text.trim(),
          password: _passwordController.text,
          confirmPassword: _confirmPasswordController.text,
          age: age,
          initialExperienceYears: exp,
          gender: _selectedGender,
          trainsGenderPreference: _trainsGenderPreference,
          specialties: _selectedSpecialties.toList(),
          workingDays: _orderedWorkingDays,
          workingHours: _formattedWorkingHours,
          bio: _bioController.text.trim(),
          serviceArea: _serviceAreaController.text.trim(),
          hourlyRate: _parsedHourlyRate,
          selfieFile: _selfieFile,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final w = MediaQuery.of(context).size.width;
    final h = MediaQuery.of(context).size.height;
    final hPad = (w * 0.065).clamp(18.0, 28.0);
    final btnHeight = (50.0 * sf).clamp(44.0, 56.0);
    final btnRadius = (14.0 * sf).clamp(10.0, 18.0);

    return Scaffold(
      backgroundColor: _surfaceBg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: kDark, size: 19),
          onPressed: () {
            if (_step > 0) {
              HapticFeedback.selectionClick();
              setState(() {
                _movingForward = false;
                _step -= 1;
                _inlineError = null;
              });
            } else {
              Navigator.of(context).pop();
            }
          },
        ),
        title: const AppLogo(fontSize: 16),
        centerTitle: true,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Text(
                'Step ${_step + 1} of 3',
                style: const TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: kGrey,
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Smooth 3-Step Progress Bar (matches Client guided booking flow)
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Row(
                children: List.generate(3, (index) {
                  final active = index <= _step;
                  return Expanded(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 280),
                      curve: kAppleCurve,
                      height: 3.5,
                      margin: EdgeInsets.only(right: index < 2 ? 6 : 0),
                      decoration: BoxDecoration(
                        color: active ? kDark : const Color(0xFFE5E7EB),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  );
                }),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 16),
                physics: const BouncingScrollPhysics(),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppleStepSwitcher(
                        stepKey: _step,
                        forward: _movingForward,
                        child: _buildStepHeader(sf),
                      ),

                      SizedBox(height: (h * 0.022 * sf).clamp(14.0, 24.0)),

                      if (_inlineError != null) _buildErrorBanner(),

                      AppleStepSwitcher(
                        stepKey: _step,
                        forward: _movingForward,
                        child: _step == 0
                            ? _buildStep1Profile(sf)
                            : _step == 1
                                ? _buildStep2ScheduleAndPricing(sf)
                                : _buildStep3HybridAndSubmit(
                                    sf: sf,
                                    h: h,
                                    btnHeight: btnHeight,
                                    btnRadius: btnRadius,
                                  ),
                      ),

                      if (!AuthConfig.unifiedGetInFlow &&
                          !widget.fromUnifiedGetIn) ...[
                        SizedBox(height: (h * 0.025 * sf).clamp(14.0, 24.0)),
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
                                    appleRoute(const TrainerLoginScreen()),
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
                      ],
                      const SizedBox(height: 28),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepHeader(double sf) {
    final (String eyebrow, String title, String subtitle) = switch (_step) {
      0 => (
        'STEP 1 OF 3 • COACH PROFILE',
        'Craft your coach\nprofile.',
        'Clients see your selfie, experience, and coaching style when choosing a trainer.',
      ),
      1 => (
        'STEP 2 OF 3 • SCHEDULE & RATES',
        'Set your hours,\narea & rate.',
        'Choose when and where you train, plus your preferred direct 1-on-1 session rate.',
      ),
      _ => (
        'STEP 3 OF 3 • REVIEW & SUBMIT',
        'Preview & go live\nwith Train Z.',
        'Review how your coaching profile appears to clients, then submit for approval.',
      ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: kDark,
            borderRadius: BorderRadius.circular(8),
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
              Flexible(
                child: Text(
                  eyebrow,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: kLime,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          title,
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: (26.0 * sf).clamp(22.0, 32.0),
            fontWeight: FontWeight.w700,
            color: kDark,
            height: 1.12,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: (13.0 * sf).clamp(11.5, 14.0),
            color: kGrey,
            height: 1.4,
          ),
        ),
      ],
    );
  }

  Widget _buildErrorBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFCA5A5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Iconsax.warning_2, color: Color(0xFFDC2626), size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _inlineError!,
              style: const TextStyle(
                fontFamily: 'Outfit',
                fontSize: 12,
                color: Color(0xFFB91C1C),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCardContainer({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _cardBorder),
      ),
      child: child,
    );
  }

  Widget _buildStep1Profile(double sf) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSelfieCaptureCard(sf),
        const SizedBox(height: 14),
        _buildCardContainer(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionTitle(
                'Personal Details',
                'Shared with our review team and booked clients',
                sf,
              ),
              const SizedBox(height: 14),
              AppTextField(
                controller: _nameController,
                label: 'Full Name',
                icon: Iconsax.user,
                keyboardType: TextInputType.name,
                validator: Validators.validateName,
              ),
              const SizedBox(height: 12),
              AppTextField(
                controller: _phoneController,
                label: 'Mobile Number (10-digit Indian mobile)',
                icon: Iconsax.call,
                keyboardType: TextInputType.phone,
                validator: Validators.validatePhone,
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: AppTextField(
                      controller: _ageController,
                      label: 'Age (18–80)',
                      icon: Iconsax.calendar_1,
                      keyboardType: TextInputType.number,
                      validator: Validators.validateTrainerAge,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AppTextField(
                      controller: _experienceController,
                      label: 'Experience (yrs)',
                      icon: Iconsax.medal_star,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      validator: Validators.validateTrainerExperience,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              AppTextField(
                controller: _bioController,
                label: 'Short Coaching Bio (e.g. Strength & fat-loss specialist...)',
                icon: Iconsax.document_text,
                maxLines: 3,
                keyboardType: TextInputType.multiline,
                validator: TrainerAuthController.validateBioStatic,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _buildCardContainer(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionTitle(
                'Your Gender',
                'Matches your coach badge cleanly',
                sf,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _buildSelectablePill(
                      label: 'Male',
                      selected: _selectedGender == Gender.male,
                      onTap: () => setState(() {
                        _inlineError = null;
                        _selectedGender = Gender.male;
                      }),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildSelectablePill(
                      label: 'Female',
                      selected: _selectedGender == Gender.female,
                      onTap: () => setState(() {
                        _inlineError = null;
                        _selectedGender = Gender.female;
                      }),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _buildSectionTitle(
                'Who You Train',
                'Controls which clients see & book you',
                sf,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  for (final entry in [
                    (TrainsGenderPreference.men, 'Men'),
                    (TrainsGenderPreference.women, 'Women'),
                    (TrainsGenderPreference.anyone, 'Anyone'),
                  ]) ...[
                    Expanded(
                      child: _buildSelectablePill(
                        label: entry.$2,
                        selected: _trainsGenderPreference == entry.$1,
                        onTap: () => setState(() {
                          _inlineError = null;
                          _trainsGenderPreference = entry.$1;
                        }),
                      ),
                    ),
                    if (entry.$1 != TrainsGenderPreference.anyone)
                      const SizedBox(width: 8),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        AppPrimaryButton(
          label: 'Continue',
          onTap: _proceedFromProfileStep,
        ),
      ],
    );
  }

  Widget _buildStep2ScheduleAndPricing(double sf) {
    final fixedPreview = TrainingPlanModel.platformPackages.take(4).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildCardContainer(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionTitle(
                'Working Area & City',
                'Area where you travel for home workout sessions',
                sf,
              ),
              const SizedBox(height: 12),
              AppTextField(
                controller: _serviceAreaController,
                label: 'Area, City (e.g. Kalyani Nagar, Pune)',
                icon: Iconsax.location,
                keyboardType: TextInputType.streetAddress,
                validator: TrainerAuthController.validateServiceAreaStatic,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _buildCardContainer(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionTitle(
                'Your Specialties',
                'Shown on your profile & search cards',
                sf,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _specialtyOptions.map((spec) {
                  final active = _selectedSpecialties.contains(spec);
                  return _buildSelectablePill(
                    label: spec,
                    selected: active,
                    onTap: () => setState(() {
                      _inlineError = null;
                      if (active) {
                        _selectedSpecialties.remove(spec);
                      } else {
                        _selectedSpecialties.add(spec);
                      }
                    }),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              _buildSectionTitle(
                'Working Days',
                'Days clients can book you',
                sf,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _dayOptions.map((day) {
                  final active = _selectedWorkingDays.contains(day.code);
                  return _buildSelectablePill(
                    label: day.label,
                    selected: active,
                    onTap: () => setState(() {
                      _inlineError = null;
                      if (active) {
                        _selectedWorkingDays.remove(day.code);
                      } else {
                        _selectedWorkingDays.add(day.code);
                      }
                    }),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              _buildSectionTitle(
                'Working Hours',
                'Clients only see slots inside this window',
                sf,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _hourPresets.map((preset) {
                  final active =
                      _timeToMinutes(_startTime) ==
                          _timeToMinutes(preset.start) &&
                      _timeToMinutes(_endTime) == _timeToMinutes(preset.end);
                  return _buildSelectablePill(
                    label: preset.label,
                    selected: active,
                    onTap: () => setState(() {
                      _inlineError = null;
                      _startTime = preset.start;
                      _endTime = preset.end;
                    }),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _buildTimeSelectorCard(
                      label: 'From',
                      value: _formatTime12h(_startTime),
                      onTap: () => _pickWorkingTime(isStart: true),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildTimeSelectorCard(
                      label: 'To',
                      value: _formatTime12h(_endTime),
                      onTap: () => _pickWorkingTime(isStart: false),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // Hybrid Pricing & Fixed Plans Card
        _buildCardContainer(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _buildSectionTitle(
                      'Hybrid Pricing & Fixed Plans',
                      'Standard broadcasts + your Admin-reviewed session rate',
                      sf,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: const Text(
                      'Admin Reviewed',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF15803D),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _surfaceBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '1. Fixed Plans ("First Coach Wins")',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: kDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Matched nearby requests use standardized platform rates—the first coach to accept claims the session.',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 11.5,
                        color: kGrey,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: fixedPreview.map((p) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: _cardBorder),
                          ),
                          child: Text(
                            '${p.title} • ${p.formattedPrice}',
                            style: const TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: kDark,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                '2. Preferred Session Price (₹ / 60-min)',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: kDark,
                ),
              ),
              const SizedBox(height: 3),
              const Text(
                'Requested 60-minute rate for Direct Coach bookings, reviewed by Admin (standard rate is ₹500).',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 11.5,
                  color: kGrey,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _ratePresets.map((preset) {
                  final active = _parsedHourlyRate == preset;
                  return _buildSelectablePill(
                    label: '₹$preset',
                    selected: active,
                    onTap: () => setState(() {
                      _inlineError = null;
                      _rateController.text = '$preset';
                    }),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              AppTextField(
                controller: _rateController,
                label: 'Preferred Session Rate in ₹ (300–5000)',
                icon: Iconsax.wallet_2,
                keyboardType: TextInputType.number,
                validator: TrainerAuthController.validatePreferredRateStatic,
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        AppPrimaryButton(
          label: 'Review & Preview',
          onTap: _proceedFromScheduleAndPayStep,
        ),
      ],
    );
  }

  Widget _buildStep3HybridAndSubmit({
    required double sf,
    required double h,
    required double btnHeight,
    required double btnRadius,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHybridGuideHero(sf),
        const SizedBox(height: 16),
        _buildCoachPreviewCard(sf),
        SizedBox(height: (h * 0.028 * sf).clamp(18.0, 28.0)),
        if (AuthConfig.googleOnlyMode) ...[
          if (widget.fromUnifiedGetIn)
            AppPrimaryButton(
              label: 'Submit Coach Application',
              loading: _googleLoading,
              onTap: _handleGoogleSignUp,
            )
          else
            LuxuryGoogleContinueButton(
              label: 'Submit Application with Google',
              loading: _googleLoading,
              onTap: _handleGoogleSignUp,
              securityCaption:
                  'Submitted directly for review • Protected by Google Sign-In',
            ),
        ] else ...[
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
          const SizedBox(height: 16),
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
          const SizedBox(height: 16),
          AppTextField(
            controller: _emailController,
            label: 'Email Address',
            icon: Iconsax.sms,
            keyboardType: TextInputType.emailAddress,
            validator: Validators.validateEmail,
          ),
          const SizedBox(height: 12),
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
          const SizedBox(height: 12),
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
          const SizedBox(height: 20),
          AppPrimaryButton(
            label: 'Select Trainer Category',
            onTap: _proceedToCategorySelection,
          ),
        ],
      ],
    );
  }

  Widget _buildHybridGuideHero(double sf) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF121318), Color(0xFF1B1D24)],
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: kLime.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
            ),
            child: const Text(
              'TRAIN Z HYBRID MODEL',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: kLime,
                letterSpacing: 0.8,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Two ways clients train with you.',
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (19.0 * sf).clamp(17.0, 22.0),
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 12),
          _buildHybridGuideRow(
            icon: Iconsax.flash_1,
            title: '1. Fixed Plan Broadcasts',
            body:
                'Nearby requests go to verified coaches. The first coach to accept secures the client.',
          ),
          const SizedBox(height: 10),
          _buildHybridGuideRow(
            icon: Iconsax.user_tick,
            title: '2. Direct Coach Bookings',
            body:
                'Clients explore your profile & hours and book you directly at your approved rate.',
          ),
        ],
      ),
    );
  }

  Widget _buildHybridGuideRow({
    required IconData icon,
    required String title,
    required String body,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 15, color: kLime),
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
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                body,
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 11.5,
                  color: Colors.white.withValues(alpha: 0.72),
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSectionTitle(String title, String subtitle, double sf) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: (13.5 * sf).clamp(12.0, 15.0),
            fontWeight: FontWeight.w700,
            color: kDark,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: (11.0 * sf).clamp(10.0, 12.0),
            color: kGrey,
          ),
        ),
      ],
    );
  }

  Widget _buildSelectablePill({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return ApplePressScale(
      scaleDown: 0.95,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: kAppleCurve,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? kDark : _surfaceBg,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected ? kDark : _cardBorder,
              width: 1.1,
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? Colors.white : kDark,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTimeSelectorCard({
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: _surfaceBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _cardBorder),
        ),
        child: Row(
          children: [
            const Icon(Iconsax.clock, size: 16, color: kDark),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 10.5,
                      color: kGrey,
                    ),
                  ),
                  Text(
                    value,
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: kDark,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCoachPreviewCard(double sf) {
    final name = _nameController.text.trim().isEmpty
        ? 'Your Coach Name'
        : _nameController.text.trim();
    final exp = _experienceController.text.trim().isEmpty
        ? '0'
        : _experienceController.text.trim();
    final area = _serviceAreaController.text.trim().isEmpty
        ? 'Service Area Pending'
        : _serviceAreaController.text.trim();
    final bio = _bioController.text.trim();
    final genderLabel = _selectedGender == Gender.female ? 'Female' : 'Male';
    final specs = _selectedSpecialties.toList();
    final days = _orderedWorkingDays;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 12 * (1 - value)),
            child: child,
          ),
        );
      },
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _cardBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.045),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    const Text(
                      'CLIENT-FACING PREVIEW',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.9,
                        color: kGrey,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: kDark,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '₹$_parsedHourlyRate / session req.',
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: kLime,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      color: _surfaceBg,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: _cardBorder, width: 1.2),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _selfieFile != null
                        ? Image.file(
                            _selfieFile!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Center(
                              child: Text(
                                name.isNotEmpty ? name[0].toUpperCase() : 'T',
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: kDark,
                                ),
                              ),
                            ),
                          )
                        : Center(
                            child: Text(
                              name.isNotEmpty ? name[0].toUpperCase() : 'T',
                              style: const TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: kDark,
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: (17.5 * sf).clamp(16.0, 20.0),
                            fontWeight: FontWeight.w700,
                            color: kDark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$exp+ yrs exp • $genderLabel • Trains ${_trainsGenderPreference.displayName}',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: (11.5 * sf).clamp(10.5, 13.0),
                            color: kGrey,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (bio.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  bio,
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 12,
                    color: Color(0xFF374151),
                    height: 1.4,
                  ),
                ),
              ],
              const Divider(height: 22, color: Color(0xFFF3F4F6)),
              _buildPreviewInfoRow(Iconsax.location, area),
              const SizedBox(height: 7),
              _buildPreviewInfoRow(Iconsax.clock, _formattedWorkingHours),
              const SizedBox(height: 7),
              _buildPreviewInfoRow(Iconsax.calendar_1, days.join(' • ')),
              if (specs.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: specs.map((spec) {
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: _surfaceBg,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: _cardBorder),
                      ),
                      child: Text(
                        spec,
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: kDark,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPreviewInfoRow(IconData icon, String text) {
    return Row(
      children: [
        Icon(icon, size: 14, color: kDark),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontFamily: 'Outfit',
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: kDark,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSelfieCaptureCard(double sf) {
    final hasSelfie = _selfieFile != null;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF121318), Color(0xFF1B1D24)],
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          GestureDetector(
            onTap: _pickingSelfie ? null : () => _pickSelfie(ImageSource.camera),
            child: Container(
              width: 70,
              height: 70,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: hasSelfie ? kLime : Colors.white.withValues(alpha: 0.25),
                  width: hasSelfie ? 2.0 : 1.2,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: hasSelfie
                  ? Image.file(
                      _selfieFile!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Icon(
                        Iconsax.user_tick,
                        size: 28,
                        color: kLime,
                      ),
                    )
                  : const Icon(Iconsax.camera, size: 28, color: kLime),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Coach Selfie *',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: (14.5 * sf).clamp(13.0, 16.0),
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    if (hasSelfie) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: kLime.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'Added',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: kLime,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  'Shown to clients along with your schedule & specialties.',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (11.5 * sf).clamp(10.0, 12.5),
                    color: Colors.white.withValues(alpha: 0.72),
                    height: 1.32,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    GestureDetector(
                      onTap: _pickingSelfie
                          ? null
                          : () => _pickSelfie(ImageSource.camera),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: kLime,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Iconsax.camera, size: 14, color: kDark),
                            const SizedBox(width: 5),
                            Text(
                              hasSelfie ? 'Retake' : 'Take Selfie',
                              style: const TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: kDark,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: _pickingSelfie
                          ? null
                          : () => _pickSelfie(ImageSource.gallery),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.2),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Iconsax.gallery, size: 14, color: Colors.white),
                            SizedBox(width: 5),
                            Text(
                              'Gallery',
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ],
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
    );
  }
}
