import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../services/auth_service.dart';
import '../../../../services/location_service.dart';
import '../../../../shared/models/client_address_model.dart';
import '../../../../theme/app_theme.dart';
import '../../../../widgets/app_widgets.dart';
import '../../controllers/client_address_controller.dart';
import 'client_home_screen.dart';

/// Client-only Workout Location picker & address editor.
/// Supports lazy GPS permission, fixed center-pin Google Map, editable auto-fill,
/// service-area checks, offline/retry resilience, light & dark mode, and success checkmark.
class WorkoutLocationScreen extends StatefulWidget {
  final ClientAddressModel? existingAddress;
  final bool isOnboardingStep;
  final bool popWithAddress;

  const WorkoutLocationScreen({
    super.key,
    this.existingAddress,
    this.isOnboardingStep = false,
    this.popWithAddress = false,
  });

  @override
  State<WorkoutLocationScreen> createState() => _WorkoutLocationScreenState();
}

class _WorkoutLocationScreenState extends State<WorkoutLocationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _scrollController = ScrollController();
  late final ClientAddressController _controller;

  final _flatNoController = TextEditingController();
  final _buildingController = TextEditingController();
  final _areaController = TextEditingController();
  final _cityController = TextEditingController();
  final _pincodeController = TextEditingController();
  final _landmarkController = TextEditingController();
  final _customLabelController = TextEditingController();

  bool _showSuccessCheck = false;
  bool _isHomeSelected = true;
  bool _isDefault = true;

  bool get _isEditing => widget.existingAddress != null;

  @override
  void initState() {
    super.initState();
    _controller = ClientAddressController();
    _controller.addListener(_onControllerChange);

    final existing = widget.existingAddress;
    if (existing != null) {
      _controller.setCoordinates(existing.latitude, existing.longitude, notify: false);
      _flatNoController.text = existing.flatNo;
      _buildingController.text = existing.building;
      _areaController.text = existing.area;
      _cityController.text = existing.city;
      _pincodeController.text = existing.pincode;
      _landmarkController.text = existing.landmark ?? '';
      _isHomeSelected = existing.isHomeLabel;
      if (!_isHomeSelected) {
        _customLabelController.text = existing.label;
      }
      _isDefault = existing.isDefault;
      _controller.checkServiceArea(existing.city);
    } else {
      final defaultCity = LocationService.instance.currentCity;
      _controller.setCoordinates(
        defaultCity.latitude ?? 18.5204,
        defaultCity.longitude ?? 73.8567,
        notify: false,
      );
      _cityController.text = defaultCity.name;
      _isDefault = true;
    }
  }

  void _onControllerChange() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChange);
    _controller.dispose();
    _scrollController.dispose();
    _flatNoController.dispose();
    _buildingController.dispose();
    _areaController.dispose();
    _cityController.dispose();
    _pincodeController.dispose();
    _landmarkController.dispose();
    _customLabelController.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (_controller.isSaving || _showSuccessCheck) return;
    FocusScope.of(context).unfocus();
    _controller.clearSaveError();

    final formValid = _formKey.currentState?.validate() ?? false;
    final inServiceArea = _controller.checkServiceArea(_cityController.text);

    if (!formValid || !inServiceArea) {
      HapticFeedback.heavyImpact();
      return;
    }

    final uid = AuthService.instance.currentUser?.uid;
    if (uid == null || uid.trim().isEmpty) {
      _showToast('Session expired. Please sign in again.');
      return;
    }

    final label = _isHomeSelected ? 'Home' : _customLabelController.text.trim();
    final saved = await _controller.saveAddress(
      uid: uid,
      existingId: widget.existingAddress?.id ?? '',
      label: label,
      flatNo: _flatNoController.text,
      building: _buildingController.text,
      area: _areaController.text,
      city: _cityController.text,
      pincode: _pincodeController.text,
      landmark: _landmarkController.text,
      isDefault: _isDefault,
      existingCreatedAt: widget.existingAddress?.createdAt,
    );

    if (!mounted) return;

    if (saved == null) {
      HapticFeedback.heavyImpact();
      return;
    }

    HapticFeedback.mediumImpact();
    setState(() => _showSuccessCheck = true);
    await Future<void>.delayed(const Duration(milliseconds: 850));
    if (!mounted) return;

    if (widget.isOnboardingStep) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const ClientHomeScreen()),
        (route) => false,
      );
    } else if (widget.popWithAddress) {
      Navigator.of(context).pop<ClientAddressModel>(saved);
    } else {
      Navigator.of(context).pop<ClientAddressModel>(saved);
    }
  }

  void _handleSkip() {
    HapticFeedback.selectionClick();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const ClientHomeScreen()),
      (route) => false,
    );
  }

  void _showToast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final sf = scaleFactor(context);
    final hPad = (MediaQuery.of(context).size.width * 0.056).clamp(16.0, 28.0);
    final keyboardInset = MediaQuery.of(context).viewInsets.bottom;

    final bgColor = isDark ? const Color(0xFF0B0B0F) : Colors.white;
    final cardColor = isDark ? const Color(0xFF141419) : const Color(0xFFF7F7F7);
    final borderColor = isDark ? const Color(0xFF2B2B35) : const Color(0xFFE5E7EB);
    final primaryText = isDark ? const Color(0xFFF9FAFB) : kDark;
    final mutedText = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF6B7280);
    final accentFill = isDark ? AppTheme.accentLime : kDark;
    final accentInk = isDark ? kDark : Colors.white;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark ? AppTheme.darkOverlayStyle : AppTheme.lightOverlayStyle,
      child: Stack(
      children: [
        Scaffold(
          backgroundColor: bgColor,
          resizeToAvoidBottomInset: true,
          appBar: AppBar(
            backgroundColor: bgColor,
            foregroundColor: primaryText,
            systemOverlayStyle:
                isDark ? AppTheme.darkOverlayStyle : AppTheme.lightOverlayStyle,
            elevation: 0,
            scrolledUnderElevation: 0,
            automaticallyImplyLeading: !widget.isOnboardingStep,
            leading: widget.isOnboardingStep
                ? null
                : IconButton(
                    icon: Icon(Iconsax.arrow_left, color: primaryText),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
            title: AppLogo(fontSize: 16, textColor: primaryText),
            centerTitle: true,
            actions: widget.isOnboardingStep
                ? [
                    TextButton(
                      onPressed: _controller.isSaving ? null : _handleSkip,
                      child: Text(
                        'Skip for now',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: mutedText,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ]
                : null,
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              controller: _scrollController,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              padding: EdgeInsets.fromLTRB(
                hPad,
                8,
                hPad,
                28 + (keyboardInset > 0 ? 16 : 0),
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── Header ──
                    Text(
                      'Where do you want\nto train?',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (26.0 * sf).clamp(22.0, 32.0),
                        fontWeight: FontWeight.w600,
                        color: primaryText,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Your trainer will come to this location.',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (13.0 * sf).clamp(11.5, 14.5),
                        color: mutedText,
                      ),
                    ),

                    // ── Out of Service Area Banner ──
                    if (_controller.isOutsideServiceArea) ...[
                      const SizedBox(height: 14),
                      _InlineNoticeBanner(
                        message: ClientAddressModel.outOfServiceAreaMessage,
                        isError: true,
                        isDark: isDark,
                      ),
                    ],

                    const SizedBox(height: 18),

                    // ── Address Form Fields (all editable) ──
                    _AddressTextField(
                      controller: _flatNoController,
                      label: 'Flat / House no. *',
                      hint: 'e.g. Flat 402, 4th Floor',
                      icon: Iconsax.home_2,
                      validator: ClientAddressModel.validateFlatNo,
                      isDark: isDark,
                    ),
                    const SizedBox(height: 12),

                    _AddressTextField(
                      controller: _buildingController,
                      label: 'Building / Society *',
                      hint: 'e.g. Palm Residency',
                      icon: Iconsax.building,
                      validator: ClientAddressModel.validateBuilding,
                      isDark: isDark,
                    ),
                    const SizedBox(height: 12),

                    _AddressTextField(
                      controller: _areaController,
                      label: 'Area *',
                      hint: 'e.g. Kalyani Nagar',
                      icon: Iconsax.location,
                      validator: ClientAddressModel.validateArea,
                      isDark: isDark,
                    ),
                    const SizedBox(height: 12),

                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 6,
                          child: _AddressTextField(
                            controller: _cityController,
                            label: 'City *',
                            hint: 'e.g. Pune',
                            icon: Iconsax.buildings,
                            isDark: isDark,
                            onChanged: (val) {
                              _controller.checkServiceArea(val);
                            },
                            validator: (val) => ClientAddressModel.validateCity(
                              val,
                              activeCities: LocationService.instance.activeCities,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 5,
                          child: _AddressTextField(
                            controller: _pincodeController,
                            label: 'PIN code *',
                            hint: '6 digits',
                            icon: Iconsax.hashtag,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(6),
                            ],
                            validator: ClientAddressModel.validatePincode,
                            isDark: isDark,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    _AddressTextField(
                      controller: _landmarkController,
                      label: 'Landmark (optional)',
                      hint: 'e.g. Opposite Central Mall',
                      icon: Iconsax.signpost,
                      textInputAction: _isHomeSelected
                          ? TextInputAction.done
                          : TextInputAction.next,
                      isDark: isDark,
                    ),

                    const SizedBox(height: 18),

                    // ── Save as: Home / Other ──
                    Text(
                      'Save as',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: primaryText,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _LabelChoiceChip(
                            label: 'Home',
                            icon: Iconsax.home_2,
                            selected: _isHomeSelected,
                            isDark: isDark,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _isHomeSelected = true);
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _LabelChoiceChip(
                            label: 'Other',
                            icon: Iconsax.tag,
                            selected: !_isHomeSelected,
                            isDark: isDark,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _isHomeSelected = false);
                            },
                          ),
                        ),
                      ],
                    ),

                    if (!_isHomeSelected) ...[
                      const SizedBox(height: 12),
                      _AddressTextField(
                        controller: _customLabelController,
                        label: 'Custom location name *',
                        hint: 'e.g. Office, Studio, Terrace',
                        icon: Iconsax.edit_2,
                        textInputAction: TextInputAction.done,
                        validator: ClientAddressModel.validateCustomLabel,
                        isDark: isDark,
                      ),
                    ],

                    const SizedBox(height: 12),

                    // ── Set as Default Toggle ──
                    if (_isEditing || !widget.isOnboardingStep)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: cardColor,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: borderColor),
                        ),
                        child: SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          value: _isDefault,
                          activeThumbColor: isDark ? kDark : kLime,
                          activeTrackColor: isDark ? AppTheme.accentLime : kDark,
                          title: Text(
                            'Set as default workout location',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: primaryText,
                            ),
                          ),
                          onChanged: (val) => setState(() => _isDefault = val),
                        ),
                      ),

                    // ── Save Error Banner with Retry ──
                    if (_controller.saveError != null) ...[
                      const SizedBox(height: 14),
                      _InlineNoticeBanner(
                        message: _controller.saveError!,
                        isError: true,
                        isDark: isDark,
                        actionLabel: 'Retry',
                        onAction: _handleSave,
                      ),
                    ],

                    const SizedBox(height: 18),

                    // ── Save Location Button (disabled while saving) ──
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: _controller.isSaving ? null : _handleSave,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accentFill,
                          foregroundColor: accentInk,
                          disabledBackgroundColor:
                              accentFill.withValues(alpha: 0.55),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                        child: _controller.isSaving
                            ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: accentInk,
                                ),
                              )
                            : const Text(
                                'Save Location',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ),

                    const SizedBox(height: 12),

                    // ── Privacy Note ──
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Iconsax.shield_tick,
                          size: 16,
                          color: isDark ? AppTheme.accentLime : const Color(0xFF16A34A),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Your exact address is shared with your trainer only after payment is confirmed.',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 11.5,
                              color: mutedText,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),

                    if (widget.isOnboardingStep) ...[
                      const SizedBox(height: 12),
                      Center(
                        child: TextButton(
                          onPressed: _controller.isSaving ? null : _handleSkip,
                          child: Text(
                            'Skip for now',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: mutedText,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),

        // ── Animated Success Checkmark Overlay ──
        if (_showSuccessCheck)
          Positioned.fill(
            child: Material(
              color: Colors.black.withValues(alpha: 0.45),
              child: Center(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.7, end: 1.0),
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutBack,
                  builder: (context, scale, child) => Transform.scale(
                    scale: scale,
                    child: child,
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 32,
                      vertical: 28,
                    ),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF141419) : Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: isDark ? const Color(0xFF2B2B35) : kBorder,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 60,
                          height: 60,
                          decoration: const BoxDecoration(
                            color: AppTheme.accentLime,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.check_rounded,
                            color: kDark,
                            size: 36,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Location Saved',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: primaryText,
                          ),
                        ),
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

class _AddressTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final bool isDark;
  final TextInputType? keyboardType;
  final TextInputAction textInputAction;
  final List<TextInputFormatter>? inputFormatters;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;

  const _AddressTextField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    required this.isDark,
    this.keyboardType,
    this.textInputAction = TextInputAction.next,
    this.inputFormatters,
    this.validator,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final fill = isDark ? const Color(0xFF1C1C23) : kField;
    final border = isDark ? const Color(0xFF2B2B35) : Colors.transparent;
    final textColor = isDark ? const Color(0xFFF9FAFB) : kDark;
    final hintColor = isDark ? const Color(0xFF71717A) : const Color(0xFFAAAAAA);

    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      inputFormatters: inputFormatters,
      validator: validator,
      onChanged: onChanged,
      style: TextStyle(
        fontFamily: 'Outfit',
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        color: textColor,
      ),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: TextStyle(
          fontFamily: 'Outfit',
          fontSize: 12.5,
          color: isDark ? const Color(0xFFA1A1AA) : kGrey,
        ),
        hintStyle: TextStyle(
          fontFamily: 'Outfit',
          fontSize: 12.5,
          color: hintColor,
        ),
        prefixIcon: Icon(icon, size: 18, color: hintColor),
        filled: true,
        fillColor: fill,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: AppTheme.accentLime, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: Color(0xFFEF4444), width: 1.4),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: Color(0xFFEF4444), width: 1.6),
        ),
        contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
      ),
    );
  }
}

class _LabelChoiceChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  const _LabelChoiceChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? (isDark ? AppTheme.accentLime : kDark)
        : (isDark ? const Color(0xFF1C1C23) : kField);
    final fg = selected
        ? (isDark ? kDark : Colors.white)
        : (isDark ? const Color(0xFFF9FAFB) : kDark);
    final border = selected
        ? (isDark ? AppTheme.accentLime : kDark)
        : (isDark ? const Color(0xFF2B2B35) : kBorder);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(13),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: border, width: 1.4),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 17, color: selected && !isDark ? AppTheme.accentLime : fg),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineNoticeBanner extends StatelessWidget {
  final String message;
  final bool isError;
  final bool isDark;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _InlineNoticeBanner({
    required this.message,
    required this.isError,
    required this.isDark,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isError
        ? (isDark ? const Color(0xFF2A1416) : const Color(0xFFFEF2F2))
        : (isDark ? const Color(0xFF1F2018) : const Color(0xFFFFFBEB));
    final border = isError
        ? (isDark ? const Color(0xFF7F1D1D) : const Color(0xFFFECACA))
        : (isDark ? const Color(0xFF78350F) : const Color(0xFFFDE68A));
    final fg = isError
        ? (isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C))
        : (isDark ? const Color(0xFFFCD34D) : const Color(0xFF92400E));

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            isError ? Iconsax.warning_2 : Iconsax.info_circle,
            size: 18,
            color: fg,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: fg,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(width: 6),
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: fg,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                actionLabel!,
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: fg,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
