import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../core/utils/validators.dart';
import '../../../../routing/auth_entry.dart';
import '../../../../services/auth_service.dart';
import '../../../../services/client_address_service.dart';
import '../../../../services/firestore_service.dart';
import '../../../../shared/models/client_profile_model.dart';
import '../../../../shared/models/user_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';
import '../../../../widgets/design_system.dart';
import '../widgets/client_gender_selector.dart';
import '../widgets/client_workout_time_selector.dart';
import 'client_home_screen.dart';
import 'workout_location_screen.dart';

/// Focused onboarding & completeness screen for clients.
/// Ensures every client (new Google sign-in, new email user, or returning client
/// with missing data) has all 6 required details saved before entering the app:
/// Name, Age, Gender, and Preferred Workout Time.
class ClientRequiredProfileScreen extends StatefulWidget {
  final UserModel? initialUser;
  final ClientProfileModel? initialProfile;

  const ClientRequiredProfileScreen({
    super.key,
    this.initialUser,
    this.initialProfile,
  });

  @override
  State<ClientRequiredProfileScreen> createState() =>
      _ClientRequiredProfileScreenState();
}

class _ClientRequiredProfileScreenState
    extends State<ClientRequiredProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _ageController = TextEditingController();
  final _phoneController = TextEditingController();

  final AuthService _authService = AuthService();
  final FirestoreService _firestoreService = FirestoreService();

  UserModel? _user;
  Gender? _selectedGender;
  String? _selectedWorkoutTime;
  bool _genderLocked = false;
  List<String> _missingFields = const [];

  bool _isLoading = true;
  bool _isSaving = false;
  String? _loadError;
  DateTime? _lastBackPressedAt;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _ageController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    try {
      final uid = _authService.currentUser?.uid;
      if (uid == null || uid.isEmpty) {
        if (!mounted) return;
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => authEntryScreen()),
          (route) => false,
        );
        return;
      }

      final user = widget.initialUser ?? await _authService.getUserModel(uid);
      final profile =
          widget.initialProfile ?? await _firestoreService.getClientProfile(uid);

      if (!mounted) return;

      if (user == null) {
        setState(() {
          _isLoading = false;
          _loadError = 'Unable to load your account profile. Please try again.';
        });
        return;
      }

      final missing = ClientProfileModel.missingRequiredDetails(
        user: user,
        profile: profile,
      );

      // If all required details are already saved, verify workout location is also saved.
      if (missing.isEmpty) {
        final existingDefault = await ClientAddressService.instance
            .getDefaultAddress(uid)
            .catchError((_) => null);
        if (!mounted) return;
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(
            builder: (_) => existingDefault != null
                ? const ClientHomeScreen()
                : const WorkoutLocationScreen(isOnboardingStep: true),
          ),
          (route) => false,
        );
        return;
      }

      _user = user;
      _missingFields = missing;

      final existingName = (user.displayName ?? '').trim();
      if (existingName.isNotEmpty) {
        _nameController.text = existingName;
      }

      final existingAge = user.age ??
          profile?.age ??
          ClientProfileModel.computeAgeFromDob(profile?.dateOfBirth);
      if (existingAge != null) {
        _ageController.text = existingAge.toString();
      }

      final existingPhone = (user.phoneNumber ?? '').trim();
      if (existingPhone.isNotEmpty) {
        _phoneController.text = existingPhone;
      }

      _selectedGender = user.gender;
      _genderLocked = user.gender != null;

      if ((profile?.preferredWorkoutTime ?? '').trim().isNotEmpty) {
        _selectedWorkoutTime = profile!.preferredWorkoutTime!.trim();
      }

      setState(() => _isLoading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = 'Could not verify your profile data. Please check your connection.';
      });
    }
  }

  String? _validateAge(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Age is required.';
    }
    final parsed = int.tryParse(trimmed);
    if (parsed == null) {
      return 'Enter a valid age.';
    }
    if (parsed < 12 || parsed > 100) {
      return 'Age must be between 12 and 100.';
    }
    return null;
  }

  Future<void> _handleSubmit() async {
    if (_isSaving) return;
    FocusScope.of(context).unfocus();

    if (!(_formKey.currentState?.validate() ?? false)) {
      HapticFeedback.heavyImpact();
      _showToast('Please complete all required fields.');
      return;
    }

    if (_selectedGender == null) {
      HapticFeedback.heavyImpact();
      _showToast('Please select your gender to continue.');
      return;
    }

    if (_selectedWorkoutTime == null || _selectedWorkoutTime!.trim().isEmpty) {
      HapticFeedback.heavyImpact();
      _showToast('Please select your preferred workout time.');
      return;
    }

    final uid = _authService.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      _showToast('Session expired. Please sign in again.');
      return;
    }

    final cleanName = Validators.sanitizeName(_nameController.text);
    final age = int.parse(_ageController.text.trim());
    final cleanPhone = _phoneController.text.trim();

    setState(() => _isSaving = true);
    try {
      await _firestoreService.saveClientRequiredDetails(
        uid: uid,
        fullName: cleanName,
        age: age,
        gender: _selectedGender!,
        preferredWorkoutTime: _selectedWorkoutTime!.trim(),
      );
      if (cleanPhone.isNotEmpty) {
        await FirebaseFirestore.instance.collection('users').doc(uid).set({
          'phoneNumber': cleanPhone,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      if (!mounted) return;
      HapticFeedback.mediumImpact();

      // Check if client already has a saved workout location; if not, offer the optional onboarding step.
      final existingDefault = await ClientAddressService.instance
          .getDefaultAddress(uid)
          .catchError((_) => null);
      if (!mounted) return;

      if (existingDefault == null) {
        Navigator.of(context).pushAndRemoveUntil(
          appleRoute(const WorkoutLocationScreen(isOnboardingStep: true)),
          (route) => false,
        );
      } else {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const ClientHomeScreen()),
          (route) => false,
        );
      }
    } catch (e) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      setState(() => _isSaving = false);
      _showToast('Failed to save your details. Please try again.');
    }
  }

  Future<void> _handleSignOut() async {
    await _authService.signOut();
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
            style: const TextStyle(
              fontFamily: 'Outfit',
              fontSize: 13,
              color: Colors.white,
            ),
          ),
          backgroundColor: const Color(0xFF1E1E24),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          margin: const EdgeInsets.all(16),
        ),
      );
  }

  InputDecoration _fieldDecoration({
    required String label,
    required String hint,
    required IconData icon,
    required double sf,
  }) {
    final fontSize = (13.0 * sf).clamp(11.0, 15.0);
    final iconSize = (17.0 * sf).clamp(14.0, 20.0);
    final radius = (13.0 * sf).clamp(10.0, 16.0);
    final vPad = (14.0 * sf).clamp(12.0, 18.0);

    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: TextStyle(
        fontFamily: 'Outfit',
        fontSize: fontSize - 1,
        color: kGrey,
      ),
      hintStyle: TextStyle(
        fontFamily: 'Outfit',
        fontSize: fontSize - 1,
        color: const Color(0xFFBBBBBB),
      ),
      prefixIcon: Icon(icon, size: iconSize, color: const Color(0xFFAAAAAA)),
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius),
        borderSide: const BorderSide(color: kBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius),
        borderSide: const BorderSide(color: kBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius),
        borderSide: const BorderSide(color: kDark, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius),
        borderSide: const BorderSide(color: Color(0xFFE53935), width: 1.5),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius),
        borderSide: const BorderSide(color: Color(0xFFE53935), width: 1.5),
      ),
      contentPadding: EdgeInsets.symmetric(vertical: vPad, horizontal: 14),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final w = MediaQuery.of(context).size.width;
    final h = MediaQuery.of(context).size.height;
    final hPad = (w * 0.072).clamp(18.0, 32.0);
    final isReturningPartial =
        (_user?.isOnboarded ?? false) && _missingFields.length < 6;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final now = DateTime.now();
        if (_lastBackPressedAt == null ||
            now.difference(_lastBackPressedAt!) > const Duration(seconds: 2)) {
          _lastBackPressedAt = now;
          _showToast('Press back again to exit');
          return;
        }
        SystemNavigator.pop();
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          automaticallyImplyLeading: false,
          title: const AppLogo(fontSize: 16),
          centerTitle: true,
          actions: [
            TextButton.icon(
              onPressed: _isSaving ? null : _handleSignOut,
              icon: const Icon(Iconsax.logout, size: 16, color: kGrey),
              label: const Text(
                'Sign Out',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: kGrey,
                ),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: _isLoading
              ? const Center(
                  child: CircularProgressIndicator(color: kDark, strokeWidth: 2),
                )
              : _loadError != null
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: hPad),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.error_outline,
                              size: 40,
                              color: Color(0xFFEF4444),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _loadError!,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: (14.0 * sf).clamp(12.5, 16.0),
                                color: kDark,
                              ),
                            ),
                            const SizedBox(height: 16),
                            AppPrimaryButton(
                              label: 'Retry',
                              onTap: _loadData,
                            ),
                          ],
                        ),
                      ),
                    )
                  : SingleChildScrollView(
                      padding: EdgeInsets.symmetric(horizontal: hPad),
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(height: (h * 0.015 * sf).clamp(10.0, 20.0)),

                            // Portal & Step Header (matches Trainer onboarding)
                            SizedBox(
                              width: double.infinity,
                              child: Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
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
                                        const Flexible(
                                          child: Text(
                                            'ATHLETE / CLIENT PORTAL',
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontFamily: 'Outfit',
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: kLime,
                                              letterSpacing: 0.8,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    isReturningPartial
                                        ? 'UPDATE REQUIRED'
                                        : 'FINAL STEP',
                                    style: const TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: kGrey,
                                      letterSpacing: 0.8,
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 14),

                            Text(
                              isReturningPartial
                                  ? 'Almost there!'
                                  : 'Complete your\nprofile.',
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: (28.0 * sf).clamp(24.0, 34.0),
                                fontWeight: FontWeight.w700,
                                color: kDark,
                                height: 1.12,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              isReturningPartial
                                  ? 'Please add your missing details (${_missingFields.join(', ')}) so we can match you with the right trainers.'
                                  : 'Tell us a few quick details so we can match you with verified 1-on-1 personal trainers at your preferred schedule.',
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: (13.0 * sf).clamp(11.5, 14.0),
                                color: kGrey,
                                height: 1.4,
                              ),
                            ),

                            const SizedBox(height: 18),

                            // Obsidian Identity Banner Card
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(15),
                              decoration: BoxDecoration(
                                color: kDark,
                                borderRadius: BorderRadius.circular(18),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.1),
                                    blurRadius: 16,
                                    offset: const Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(2),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: kLime,
                                        width: 1.6,
                                      ),
                                    ),
                                    child: AppCachedAvatar(
                                      imageUrl: _user?.photoUrl,
                                      fallbackText: _nameController.text
                                              .trim()
                                              .isNotEmpty
                                          ? _nameController.text.trim()
                                          : (_user?.displayName ?? 'A'),
                                      radius: 23,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'VERIFIED ACCOUNT',
                                          style: TextStyle(
                                            fontFamily: 'Outfit',
                                            fontSize:
                                                (9.5 * sf).clamp(8.5, 11.0),
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.9,
                                            color: kLime,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          (_user?.email ?? '').isNotEmpty
                                              ? _user!.email
                                              : 'Athlete Account Active',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: 'Outfit',
                                            fontSize:
                                                (13.0 * sf).clamp(11.5, 14.5),
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 16),

                            // Card 1: Personal Details
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFAFAFA),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: kBorder),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Personal Details',
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: (13.0 * sf).clamp(12.0, 14.5),
                                      fontWeight: FontWeight.w700,
                                      color: kDark,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Used on your bookings & coach matching',
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: (11.0 * sf).clamp(10.0, 12.0),
                                      color: kGrey,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextFormField(
                                    controller: _nameController,
                                    textCapitalization: TextCapitalization.words,
                                    textInputAction: TextInputAction.next,
                                    validator: Validators.validateName,
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: (13.0 * sf).clamp(11.0, 15.0),
                                      fontWeight: FontWeight.w500,
                                      color: kDark,
                                    ),
                                    decoration: _fieldDecoration(
                                      label: 'Full Name *',
                                      hint: 'Enter your full name',
                                      icon: Iconsax.user,
                                      sf: sf,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextFormField(
                                    controller: _ageController,
                                    keyboardType: TextInputType.number,
                                    textInputAction: TextInputAction.next,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(3),
                                    ],
                                    validator: _validateAge,
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: (13.0 * sf).clamp(11.0, 15.0),
                                      fontWeight: FontWeight.w500,
                                      color: kDark,
                                    ),
                                    decoration: _fieldDecoration(
                                      label: 'Age *',
                                      hint: 'Enter your age (12 - 100)',
                                      icon: Iconsax.cake,
                                      sf: sf,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  TextFormField(
                                    controller: _phoneController,
                                    keyboardType: TextInputType.phone,
                                    textInputAction: TextInputAction.done,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(10),
                                    ],
                                    validator: Validators.validatePhone,
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: (13.0 * sf).clamp(11.0, 15.0),
                                      fontWeight: FontWeight.w500,
                                      color: kDark,
                                    ),
                                    decoration: _fieldDecoration(
                                      label: 'Contact Number *',
                                      hint: '10-digit mobile number',
                                      icon: Iconsax.call,
                                      sf: sf,
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 16),

                            // Card 2: Training Preferences
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFAFAFA),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: kBorder),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Training Preferences',
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: (13.0 * sf).clamp(12.0, 14.5),
                                      fontWeight: FontWeight.w700,
                                      color: kDark,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Pairs you with compatible trainers & slots',
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: (11.0 * sf).clamp(10.0, 12.0),
                                      color: kGrey,
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  if (_genderLocked && _selectedGender != null)
                                    Container(
                                      padding: const EdgeInsets.all(14),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(color: kBorder),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            _selectedGender == Gender.female
                                                ? Icons.female_rounded
                                                : Icons.male_rounded,
                                            size: 20,
                                            color: kDark,
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Text(
                                                      'Gender: ${_selectedGender == Gender.female ? 'Female' : 'Male'}',
                                                      style: TextStyle(
                                                        fontFamily: 'Outfit',
                                                        fontSize: (13.0 * sf)
                                                            .clamp(12.0, 14.5),
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: kDark,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    const Icon(
                                                      Icons.lock,
                                                      size: 13,
                                                      color: Color(0xFF888888),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  'Saved from your account for trainer matching.',
                                                  style: TextStyle(
                                                    fontFamily: 'Outfit',
                                                    fontSize: (10.5 * sf)
                                                        .clamp(9.5, 12.0),
                                                    color: kGrey,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  else
                                    ClientGenderSelector(
                                      selectedGender: _selectedGender,
                                      onGenderSelected: (g) {
                                        setState(() => _selectedGender = g);
                                      },
                                    ),
                                  const SizedBox(height: 18),
                                  ClientWorkoutTimeSelector(
                                    selectedTime: _selectedWorkoutTime,
                                    onTimeSelected: (time) {
                                      setState(() => _selectedWorkoutTime = time);
                                    },
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 26),

                            AppPrimaryButton(
                              label: 'Save & Continue',
                              loading: _isSaving,
                              onTap: _handleSubmit,
                            ),

                            SizedBox(height: (h * 0.04 * sf).clamp(24.0, 40.0)),
                          ],
                        ),
                      ),
                    ),
        ),
      ),
    );
  }
}
