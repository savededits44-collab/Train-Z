import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../core/config/auth_config.dart';
import '../../../../core/constants/firestore_collections.dart';
import '../../../../services/booking_service.dart';
import '../../../../services/client_address_service.dart';
import '../../../../services/firestore_service.dart';
import '../../../../services/location_service.dart';
import '../../../../shared/models/client_address_model.dart';
import '../../../../shared/models/trainer_availability_model.dart';
import '../../../../shared/models/trainer_profile_model.dart';
import '../../../../shared/models/training_plan_model.dart';
import '../../../../shared/models/user_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';
import 'client_booking_confirmation_screen.dart';
import 'saved_locations_screen.dart';
import 'workout_location_screen.dart';

/// Supported training location modes
enum TrainingLocationMode {
  home,
  gym,
  other,
}

/// Screen allowing clients to select preferred date, 60-min time slot,
/// training location with service-area validation, view live booking summary,
/// and trigger atomic temporary slot reservation with double-booking protection.
class ClientBookingScheduleScreen extends StatefulWidget {
  final TrainerDisplayModel trainer;
  final TrainingPlanModel plan;
  final Gender clientGender;
  final String clientId;
  final DateTime? initialDate;
  final String? initialStartTime;

  const ClientBookingScheduleScreen({
    super.key,
    required this.trainer,
    required this.plan,
    required this.clientGender,
    required this.clientId,
    this.initialDate,
    this.initialStartTime,
  });

  @override
  State<ClientBookingScheduleScreen> createState() => _ClientBookingScheduleScreenState();
}

class _ClientBookingScheduleScreenState extends State<ClientBookingScheduleScreen> {
  final _firestoreService = FirestoreService();

  late DateTime _selectedDate;
  String? _selectedStartTime;
  String? _selectedEndTime;
  late TextEditingController _notesController;

  // Saved Client Workout Location State (required before booking; exact address revealed post-payment)
  ClientAddressModel? _selectedWorkoutAddress;
  bool _isLoadingWorkoutAddress = true;
  String? _workoutAddressLoadError;

  bool _isSubmitting = false;
  String? _errorMessage;
  late TrainerProfileModel _liveTrainerProfile;
  StreamSubscription<DocumentSnapshot>? _trainerSub;

  @override
  void initState() {
    super.initState();
    _liveTrainerProfile = widget.trainer.profile;
    _watchLiveTrainerProfile();
    // Use pre-selected date/time from Plan -> Day & Time flow if provided
    final now = DateTime.now();
    DateTime initial = widget.initialDate ?? now.add(const Duration(days: 1));
    if (widget.initialDate == null && !_isTrainerWorkingOnDate(initial)) {
      for (int i = 1; i <= 7; i++) {
        final candidate = now.add(Duration(days: i));
        if (_isTrainerWorkingOnDate(candidate)) {
          initial = candidate;
          break;
        }
      }
    }
    _selectedDate = initial;
    _selectedStartTime = widget.initialStartTime;
    if (_selectedStartTime != null) {
      final startHourMatch = RegExp(r'^(\d{1,2}):00\s*(AM|PM)$', caseSensitive: false)
          .firstMatch(_selectedStartTime!);
      if (startHourMatch != null) {
        var h24 = int.tryParse(startHourMatch.group(1)!) ?? 7;
        final period = startHourMatch.group(2)!.toUpperCase();
        if (period == 'PM' && h24 != 12) h24 += 12;
        if (period == 'AM' && h24 == 12) h24 = 0;
        final end24 = (h24 + 1) % 24;
        final endPeriod = end24 >= 12 ? 'PM' : 'AM';
        final end12 = end24 % 12 == 0 ? 12 : end24 % 12;
        _selectedEndTime = '${end12.toString().padLeft(2, '0')}:00 $endPeriod';
      }
    }
    _notesController = TextEditingController();

    _loadDefaultWorkoutAddress();
  }

  void _watchLiveTrainerProfile() {
    try {
      _trainerSub = FirebaseFirestore.instance
          .collection(FirestoreCollections.trainerProfiles)
          .doc(widget.trainer.uid)
          .snapshots()
          .listen((doc) {
        if (!mounted || !doc.exists) return;
        setState(() {
          _liveTrainerProfile = TrainerProfileModel.fromDocument(doc);
        });
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _trainerSub?.cancel();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadDefaultWorkoutAddress() async {
    setState(() {
      _isLoadingWorkoutAddress = true;
      _workoutAddressLoadError = null;
    });
    try {
      final address = await ClientAddressService.instance
          .getDefaultAddress(widget.clientId);
      if (!mounted) return;
      setState(() {
        _selectedWorkoutAddress = address;
        _isLoadingWorkoutAddress = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingWorkoutAddress = false;
        _workoutAddressLoadError =
            'Could not load your saved workout location. Please retry.';
      });
    }
  }

  Future<void> _openChangeWorkoutLocation() async {
    HapticFeedback.lightImpact();
    final picked = await Navigator.of(context).push<ClientAddressModel>(
      appleRoute(
        SavedLocationsScreen(
          clientId: widget.clientId,
          selectMode: true,
          selectedAddressId: _selectedWorkoutAddress?.id,
        ),
      ),
    );
    if (!mounted) return;
    if (picked != null) {
      setState(() {
        _selectedWorkoutAddress = picked;
        _workoutAddressLoadError = null;
        _errorMessage = null;
      });
    } else {
      // Refresh in case the default was edited/deleted while on Saved Locations.
      _loadDefaultWorkoutAddress();
    }
  }

  Future<void> _openAddWorkoutLocation() async {
    HapticFeedback.lightImpact();
    final saved = await Navigator.of(context).push<ClientAddressModel>(
      appleRoute(const WorkoutLocationScreen(popWithAddress: true)),
    );
    if (!mounted || saved == null) return;
    setState(() {
      _selectedWorkoutAddress = saved;
      _workoutAddressLoadError = null;
      _errorMessage = null;
    });
  }

  /// Accurate distance in km between trainer active location and selected workout address
  /// computed strictly in-memory so exact client coordinates are never saved pre-payment.
  double? get calculatedTravelDistanceKm {
    final addr = _selectedWorkoutAddress;
    final tLat = widget.trainer.effectiveLat;
    final tLng = widget.trainer.effectiveLng;
    if (addr == null || tLat == null || tLng == null) return null;
    return calculateHaversineDistanceKm(tLat, tLng, addr.latitude, addr.longitude);
  }

  /// Whether selected workout address is within trainer's travel radius
  bool get isWithinTravelRadius {
    final dist = calculatedTravelDistanceKm;
    if (dist == null) return true;
    return dist <= widget.trainer.travelRadiusKm;
  }

  /// Min booking date (today)
  DateTime get _minDate {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  /// Max booking eligibility date derived from package validity
  DateTime get maxEligibleDate {
    final days = widget.plan.validityDays > 0 ? widget.plan.validityDays : 30;
    return _minDate.add(Duration(days: days));
  }

  /// Checks if trainer is working on the given date based on real-time workingDays profile configuration
  bool _isTrainerWorkingOnDate(DateTime date) {
    if (_liveTrainerProfile.workingDays.isEmpty) return true;
    final shortDay = _getShortDay(date.weekday).toUpperCase();
    return _liveTrainerProfile.workingDays.any((d) {
      final clean = d.trim().toUpperCase();
      return clean.startsWith(shortDay) || shortDay.startsWith(clean);
    });
  }

  /// Opens full monthly interactive calendar picker
  Future<void> _openCalendarPicker() async {
    HapticFeedback.selectionClick();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isBefore(_minDate)
          ? _minDate
          : (_selectedDate.isAfter(maxEligibleDate) ? maxEligibleDate : _selectedDate),
      firstDate: _minDate,
      lastDate: maxEligibleDate,
      selectableDayPredicate: (date) {
        // Enforce trainer working days and package validity
        return _isTrainerWorkingOnDate(date);
      },
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: kDark,
              onPrimary: kLime,
              onSurface: kDark,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        _selectedDate = picked;
        _errorMessage = null;
      });
    }
  }

  Future<void> _handleProceedToCheckout() async {
    if (_isSubmitting) return;

    // 1. Inactive city guard
    if (widget.trainer.cityId != null && !LocationService.instance.isCityActive(widget.trainer.cityId)) {
      setState(() => _errorMessage =
          'Bookings are not currently active in ${LocationService.instance.getCityName(widget.trainer.cityId)}. Bookings in this area will open soon.');
      return;
    }

    // 2. Professional Trainer policy: Coming soon
    if (widget.trainer.category == TrainerCategory.professionalTrainer) {
      setState(() => _errorMessage =
          'Professional Trainer packages are coming soon and unavailable for booking at launch.');
      return;
    }

    // 3. Time slot selection check
    if (_selectedStartTime == null || _selectedEndTime == null) {
      setState(() => _errorMessage = 'Please select an available 60-minute time slot.');
      return;
    }

    // 4. Saved Workout Location is required before booking (bypasses legacy gym-only restriction).
    final workoutAddress = _selectedWorkoutAddress;
    if (workoutAddress == null) {
      setState(() => _errorMessage =
          'Please add or select a Workout Location before booking.');
      return;
    }

    // 5. Service area check on selected workout city
    if (!ClientAddressModel.isCityInServiceArea(
      workoutAddress.city,
      LocationService.instance.activeCities,
    )) {
      setState(() => _errorMessage = ClientAddressModel.outOfServiceAreaMessage);
      return;
    }

    // 6. Travel Radius check (computed in-memory without exposing exact coords pre-payment)
    final dist = calculatedTravelDistanceKm;
    if (dist != null && dist > widget.trainer.travelRadiusKm) {
      setState(() => _errorMessage =
          'Selected location is ${dist.toStringAsFixed(1)} km away, which exceeds Coach ${widget.trainer.displayName}\'s travel radius of ${widget.trainer.travelRadiusKm.toStringAsFixed(0)} km. Please choose a closer location or another coach.');
      return;
    }

    // 7. Date validity check
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (_selectedDate.isBefore(today)) {
      setState(() => _errorMessage = 'Session date cannot be in the past.');
      return;
    }
    if (_selectedDate.isAfter(maxEligibleDate)) {
      setState(() => _errorMessage =
          'Selected date exceeds package validity of ${widget.plan.validityDays} days.');
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });
    HapticFeedback.mediumImpact();

    try {
      final currentUser = () {
        try {
          return FirebaseAuth.instance.currentUser;
        } catch (_) {
          return null;
        }
      }();

      final athleteName = currentUser?.displayName?.isNotEmpty == true
          ? currentUser!.displayName!
          : 'TRAIN Z Athlete';
      final athletePhone = currentUser?.phoneNumber;

      final isPayAfterSession = !AuthConfig.onlinePaymentsEnabled;
      final workoutLoc = {
        ...workoutAddress.toPublicBookingMap(),
        if (isPayAfterSession && workoutAddress.fullAddress.trim().isNotEmpty)
          'fullAddress': workoutAddress.fullAddress.trim(),
        if (isPayAfterSession) 'isExactShared': true,
      };

      // 1. Create booking request with status PENDING.
      final bookingRequest = await BookingService.instance.createBookingRequest(
        clientName: athleteName,
        clientPhone: athletePhone ?? '+919820154321',
        sessionDate: _selectedDate,
        startTime: _selectedStartTime!,
        endTime: _selectedEndTime!,
        workoutType: widget.plan.title,
        meetingLocation: workoutAddress.publicAreaCity,
        workoutLocation: workoutLoc,
        trainerTravelDistanceKm: dist,
        packageId: widget.plan.id,
        packageName: widget.plan.title,
        packagePrice: widget.plan.price,
        sessionsCount: widget.plan.sessionsCount,
        validityDays: widget.plan.validityDays,
        notes: _notesController.text.trim(),
        trainerId: widget.trainer.uid,
        trainerName: widget.trainer.displayName,
        trainerPhotoUrl: widget.trainer.photoUrl,
        clientId: widget.clientId,
        clientGender: widget.clientGender,
        trainerGender: widget.trainer.gender,
      );

      if (!mounted) return;

      // 2. Navigate to Booking Confirmation Screen
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => ClientBookingConfirmationScreen(
            booking: bookingRequest,
            trainer: widget.trainer,
            plan: widget.plan,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = 'Unable to send booking request: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final w = MediaQuery.of(context).size.width;
    final hPad = (w * 0.05).clamp(16.0, 24.0);

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 18, color: kDark),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Schedule Session',
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: (18.0 * sf).clamp(16.0, 21.0),
            fontWeight: FontWeight.w600,
            color: kDark,
          ),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 120),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── 1. BOOKING DETAILS: TRAINER & PACKAGE BANNER ──
            _buildTrainerPackageBanner(sf),
            const SizedBox(height: 20),

            // ── 2. DATE SELECTION CALENDAR ──
            _buildDateSelectionSection(sf),
            const SizedBox(height: 20),

            // ── 3. TIME SLOT SELECTION (60-MIN SLOTS FROM FIREBASE) ──
            _buildTimeSlotSelectionSection(sf),
            const SizedBox(height: 20),

            // ── 4. TRAINING LOCATION & SERVICE AREA CHECK ──
            _buildTrainingLocationSection(sf),
            const SizedBox(height: 20),

            // ── 5. BOOKING SUMMARY SECTION ──
            _buildBookingSummaryCard(sf),

            if (_errorMessage != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFCA5A5)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: Color(0xFFDC2626), size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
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
              ),
            ],
          ],
        ),
      ),
      // ── BOTTOM ACTION BAR ──
      bottomNavigationBar: ResponsiveBottomBar(
        backgroundColor: Colors.white,
        topPadding: 12,
        bottomMinPadding: 10,
        child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'TOTAL PAYABLE',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (10.0 * sf).clamp(9.0, 11.0),
                        fontWeight: FontWeight.w600,
                        color: kGrey,
                        letterSpacing: 0.5,
                      ),
                    ),
                    Text(
                      widget.plan.formattedPrice,
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (22.0 * sf).clamp(19.0, 25.0),
                        fontWeight: FontWeight.w600,
                        color: kDark,
                      ),
                    ),
                    if (!AuthConfig.onlinePaymentsEnabled)
                      Text(
                        'Cash / UPI after session',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: (10.0 * sf).clamp(9.0, 11.0),
                          fontWeight: FontWeight.w500,
                          color: kGrey,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 2,
                child: ElevatedButton(
                  onPressed: (_isSubmitting || _selectedStartTime == null) ? null : _handleProceedToCheckout,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kDark,
                    foregroundColor: kLime,
                    disabledBackgroundColor: const Color(0xFFE5E7EB),
                    disabledForegroundColor: const Color(0xFF9CA3AF),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    elevation: 0,
                  ),
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.5, color: kLime),
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                _selectedStartTime != null
                                    ? (AuthConfig.onlinePaymentsEnabled
                                        ? 'Submit Booking Request'
                                        : 'Pay After Session · Book Now')
                                    : 'Select a Slot',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: (14.5 * sf).clamp(13.0, 16.5),
                                  fontWeight: FontWeight.w600,
                                  color: _selectedStartTime != null ? kLime : const Color(0xFF9CA3AF),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(Icons.arrow_forward,
                                size: 16, color: _selectedStartTime != null ? kLime : const Color(0xFF9CA3AF)),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
    );
  }

  // ── 1. Trainer & Package Details Card ──
  Widget _buildTrainerPackageBanner(double sf) {
    String categoryLabel;
    Color categoryBg;
    Color categoryText;

    switch (widget.trainer.category) {
      case TrainerCategory.trainer:
        categoryLabel = 'Trainer';
        categoryBg = const Color(0xFFF3F4F6);
        categoryText = kDark;
        break;
      case TrainerCategory.advancedTrainer:
        categoryLabel = 'Advanced Trainer';
        categoryBg = const Color(0xFFDCFCE7);
        categoryText = const Color(0xFF15803D);
        break;
      case TrainerCategory.professionalTrainer:
        categoryLabel = 'Professional Trainer • Coming Soon';
        categoryBg = const Color(0xFFFEF3C7);
        categoryText = const Color(0xFFB45309);
        break;
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFEEEEEE)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Trainer Row
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 52,
                  height: 52,
                  color: const Color(0xFF111111),
                  child: (widget.trainer.photoUrl != null && widget.trainer.photoUrl!.isNotEmpty)
                      ? Image.network(
                          widget.trainer.photoUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const Icon(Iconsax.user, color: kLime, size: 28),
                        )
                      : Center(
                          child: Text(
                            widget.trainer.displayName.isNotEmpty
                                ? widget.trainer.displayName[0].toUpperCase()
                                : 'T',
                            style: const TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 20,
                              fontWeight: FontWeight.w500,
                              color: kLime,
                            ),
                          ),
                        ),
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
                            widget.trainer.displayName,
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (15.5 * sf).clamp(14.0, 17.5),
                              fontWeight: FontWeight.w600,
                              color: kDark,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(Icons.verified, size: 16, color: Color(0xFF16A34A)),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: categoryBg,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            categoryLabel,
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: categoryText,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            widget.trainer.displayLocation,
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (11.0 * sf).clamp(10.0, 12.0),
                              color: kGrey,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1, color: Color(0xFFF0F0F0)),
          ),
          // Real-Time Trainer Working Days, Working Hours & Specialties
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Iconsax.calendar_1, size: 14, color: kDark),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Working Days: ${_liveTrainerProfile.workingDays.isNotEmpty ? _liveTrainerProfile.workingDays.join(', ') : 'Not set'}',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (11.5 * sf).clamp(10.5, 13.0),
                        fontWeight: FontWeight.w600,
                        color: kDark,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  const Icon(Iconsax.clock, size: 14, color: kDark),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Working Hours: ${(_liveTrainerProfile.workingHours ?? '').trim().isNotEmpty ? _liveTrainerProfile.workingHours! : 'Not set'}',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (11.5 * sf).clamp(10.5, 13.0),
                        fontWeight: FontWeight.w600,
                        color: kDark,
                      ),
                    ),
                  ),
                ],
              ),
              if (_liveTrainerProfile.specialties.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: _liveTrainerProfile.specialties.map((s) {
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        s,
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 10.5,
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
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1, color: Color(0xFFF0F0F0)),
          ),
          // Package Snapshot
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.plan.title,
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: (14.5 * sf).clamp(13.0, 16.0),
                      fontWeight: FontWeight.w600,
                      color: kDark,
                    ),
                  ),
                  Text(
                    '${widget.plan.sessionsCount} Sessions (${widget.plan.sessionDurationMinutes} mins each) • ${widget.plan.validityDays}d Validity',
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: (11.0 * sf).clamp(10.0, 12.5),
                      color: const Color(0xFF15803D),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  widget.plan.formattedPrice,
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (15.0 * sf).clamp(13.5, 17.0),
                    fontWeight: FontWeight.w600,
                    color: kDark,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── 2. Interactive Date Selection Calendar ──
  Widget _buildDateSelectionSection(double sf) {
    final now = DateTime.now();
    // Build days within package validity (max 21 shown horizontally)
    final daysCount = widget.plan.validityDays.clamp(1, 21);
    final eligibleDates = List.generate(daysCount, (index) => now.add(Duration(days: index)));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Select Training Date',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: (15.0 * sf).clamp(13.5, 17.0),
                fontWeight: FontWeight.w600,
                color: kDark,
              ),
            ),
            InkWell(
              onTap: _openCalendarPicker,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  children: [
                    const Icon(Iconsax.calendar_1, size: 15, color: kDark),
                    const SizedBox(width: 4),
                    Text(
                      'Calendar',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (11.5 * sf).clamp(10.5, 13.0),
                        fontWeight: FontWeight.w700,
                        color: kDark,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 84,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: eligibleDates.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final date = eligibleDates[index];
              final isTrainerWorking = _isTrainerWorkingOnDate(date);
              final isSelected = _selectedDate.year == date.year &&
                  _selectedDate.month == date.month &&
                  _selectedDate.day == date.day;

              return InkWell(
                onTap: isTrainerWorking
                    ? () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _selectedDate = date;
                          _errorMessage = null;
                        });
                      }
                    : null,
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  width: 64,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: !isTrainerWorking
                        ? const Color(0xFFF3F4F6)
                        : isSelected
                            ? kDark
                            : Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isSelected
                          ? kDark
                          : !isTrainerWorking
                              ? const Color(0xFFE5E7EB)
                              : const Color(0xFFE5E5E5),
                      width: isSelected ? 2 : 1,
                    ),
                    boxShadow: (isSelected && isTrainerWorking)
                        ? [
                            BoxShadow(
                              color: kDark.withValues(alpha: 0.15),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ]
                        : null,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        _getShortDay(date.weekday),
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: !isTrainerWorking
                              ? const Color(0xFF9CA3AF)
                              : isSelected
                                  ? kLime
                                  : kGrey,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${date.day}',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: !isTrainerWorking
                              ? const Color(0xFF9CA3AF)
                              : isSelected
                                  ? Colors.white
                                  : kDark,
                        ),
                      ),
                      Text(
                        isTrainerWorking ? _getShortMonth(date.month) : 'Off',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 9.5,
                          fontWeight: isTrainerWorking ? FontWeight.w500 : FontWeight.w700,
                          color: !isTrainerWorking
                              ? const Color(0xFFDC2626)
                              : isSelected
                                  ? const Color(0xFFDDDDDD)
                                  : kGrey,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  // ── 3. 60-Minute Time Slot Selection from Firebase ──
  Widget _buildTimeSlotSelectionSection(double sf) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Select Time Slot (60 Mins)',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: (15.0 * sf).clamp(13.5, 17.0),
                fontWeight: FontWeight.w600,
                color: kDark,
              ),
            ),
            const Row(
              children: [
                Icon(Icons.circle, size: 7, color: Color(0xFF16A34A)),
                SizedBox(width: 4),
                Text(
                  'Live Availability',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 10.5,
                    color: Color(0xFF16A34A),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        StreamBuilder<List<TimeSlot>>(
          stream: _firestoreService.streamSlotsForTrainerDate(
            trainerId: widget.trainer.uid,
            date: _selectedDate,
            currentClientId: widget.clientId,
          ),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: CircularProgressIndicator(strokeWidth: 2, color: kDark),
                ),
              );
            }

            final rawSlots = snapshot.data ?? const <TimeSlot>[];
            final slots = !_isTrainerWorkingOnDate(_selectedDate)
                ? const <TimeSlot>[]
                : rawSlots
                    .where((s) => _liveTrainerProfile.isSlotWithinWorkingHours(s.start, s.end))
                    .toList();

            if (slots.isEmpty) {
              return Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFEEEEEE)),
                ),
                child: Center(
                  child: Text(
                    !_isTrainerWorkingOnDate(_selectedDate)
                        ? 'Trainer does not work on this day (${_liveTrainerProfile.workingDays.join(', ')}). Please pick a working day above.'
                        : 'No available time slots within ${_liveTrainerProfile.workingHours ?? "trainer schedule"} on this date.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontFamily: 'Outfit', fontSize: 12, color: kGrey),
                  ),
                ),
              );
            }

            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: slots.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                childAspectRatio: 2.7,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              itemBuilder: (context, index) {
                final slot = slots[index];
                final isAvailable = slot.isAvailable;
                final isSelected = isAvailable && _selectedStartTime == slot.start;

                String statusLabel;
                Color statusColor;
                Color cardBg;
                Color borderColor;

                if (slot.isBooked) {
                  statusLabel = 'Booked';
                  statusColor = const Color(0xFF6B7280);
                  cardBg = const Color(0xFFF3F4F6);
                  borderColor = const Color(0xFFE5E7EB);
                } else if (slot.isReserved) {
                  statusLabel = 'In Checkout Hold';
                  statusColor = const Color(0xFFB45309);
                  cardBg = const Color(0xFFFEF3C7);
                  borderColor = const Color(0xFFFDE68A);
                } else if (slot.isPast) {
                  statusLabel = 'Time Passed';
                  statusColor = const Color(0xFF9CA3AF);
                  cardBg = const Color(0xFFF9FAFB);
                  borderColor = const Color(0xFFEEEEEE);
                } else {
                  statusLabel = 'Available • 60m';
                  statusColor = const Color(0xFF15803D);
                  cardBg = isSelected ? const Color(0xFFF4F9F2) : Colors.white;
                  borderColor = isSelected ? kLime : const Color(0xFFE5E5E5);
                }

                return InkWell(
                  onTap: isAvailable
                      ? () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _selectedStartTime = slot.start;
                            _selectedEndTime = slot.end;
                            _errorMessage = null;
                          });
                        }
                      : null,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: borderColor,
                        width: isSelected ? 2 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              slot.start,
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: (12.5 * sf).clamp(11.5, 14.0),
                                fontWeight: FontWeight.w700,
                                color: isAvailable ? kDark : const Color(0xFF6B7280),
                              ),
                            ),
                            Text(
                              statusLabel,
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 9.5,
                                color: statusColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        if (isSelected)
                          const Icon(Icons.check_circle, size: 16, color: Color(0xFF16A34A))
                        else if (slot.isReserved)
                          const Icon(Icons.hourglass_top, size: 14, color: Color(0xFFB45309))
                        else if (slot.isBooked)
                          const Icon(Icons.lock_outline, size: 14, color: Color(0xFF9CA3AF)),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }

  // ── 4. Saved Workout Location (Area & City shown pre-payment) ──
  Widget _buildTrainingLocationSection(double sf) {
    final addr = _selectedWorkoutAddress;
    final dist = calculatedTravelDistanceKm;
    final maxRadius = widget.trainer.travelRadiusKm;
    final withinRadius = isWithinTravelRadius;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Workout Location',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: (15.0 * sf).clamp(13.5, 17.0),
                fontWeight: FontWeight.w600,
                color: kDark,
              ),
            ),
            TextButton(
              onPressed: _isLoadingWorkoutAddress
                  ? null
                  : (addr != null
                      ? _openChangeWorkoutLocation
                      : _openAddWorkoutLocation),
              style: TextButton.styleFrom(
                foregroundColor: kDark,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                addr != null ? 'Change' : 'Add Location',
                style: const TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        if (_isLoadingWorkoutAddress)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: const Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: kDark),
                ),
                SizedBox(width: 12),
                Text(
                  'Loading your workout location...',
                  style: TextStyle(fontFamily: 'Outfit', fontSize: 13, color: kGrey),
                ),
              ],
            ),
          )
        else if (_workoutAddressLoadError != null)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFFCA5A5)),
            ),
            child: Row(
              children: [
                const Icon(Icons.error_outline, size: 18, color: Color(0xFFDC2626)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _workoutAddressLoadError!,
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 12,
                      color: Color(0xFFB91C1C),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _loadDefaultWorkoutAddress,
                  child: const Text('Retry'),
                ),
              ],
            ),
          )
        else if (addr == null)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Iconsax.location_cross, size: 18, color: Color(0xFFB45309)),
                    SizedBox(width: 8),
                    Text(
                      'Location required before booking',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF92400E),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Add where your trainer should come. Your exact address stays hidden until payment is confirmed.',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 11.5,
                    color: Color(0xFF78350F),
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _openAddWorkoutLocation,
                    icon: const Icon(Iconsax.add, size: 16),
                    label: const Text(
                      'Add Workout Location',
                      style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kDark,
                      foregroundColor: kLime,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 0,
                    ),
                  ),
                ),
              ],
            ),
          )
        else ...[
          Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xFFE5E7EB)),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: _openChangeWorkoutLocation,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            addr.isHomeLabel ? Iconsax.home_2 : Iconsax.location,
                            size: 18,
                            color: kDark,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    addr.label,
                                    style: const TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: kDark,
                                    ),
                                  ),
                                  if (addr.isDefault) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFDCFCE7),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        'Default',
                                        style: TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF15803D),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                addr.publicAreaCity,
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: Color(0xFF4B5563),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.arrow_forward_ios,
                          size: 13,
                          color: Color(0xFF9CA3AF),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.lock_outline, size: 14, color: Color(0xFF16A34A)),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Your trainer sees only your area and city until payment is confirmed.',
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 10.5,
                                color: Color(0xFF4B5563),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // ── Live Travel Distance & Coach Radius Indicator ──
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: withinRadius ? const Color(0xFFF0FDF4) : const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: withinRadius ? const Color(0xFFBBF7D0) : const Color(0xFFFDE68A),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  withinRadius ? Iconsax.routing_2 : Iconsax.warning_2,
                  size: 16,
                  color: withinRadius ? const Color(0xFF15803D) : const Color(0xFFB45309),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    withinRadius
                        ? 'Within Coach Travel Radius (${dist?.toStringAsFixed(1) ?? '...'} km / max ${maxRadius.toStringAsFixed(0)} km)'
                        : 'Exceeds Coach Travel Radius (${dist?.toStringAsFixed(1) ?? '...'} km / max ${maxRadius.toStringAsFixed(0)} km)',
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: withinRadius ? const Color(0xFF15803D) : const Color(0xFFB45309),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  // ── 5. Booking Summary Breakdown ──
  Widget _buildBookingSummaryCard(double sf) {
    final locationSummary = _selectedWorkoutAddress?.publicAreaCity ?? 'Not selected';
    final dist = calculatedTravelDistanceKm;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEEEEEE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Iconsax.receipt_2, size: 16, color: kDark),
              const SizedBox(width: 8),
              Text(
                'BOOKING SUMMARY',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: (11.5 * sf).clamp(10.5, 13.0),
                  fontWeight: FontWeight.w600,
                  color: kDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildSummaryLine('Trainer', widget.trainer.displayName),
          _buildSummaryLine('Trainer Category', widget.trainer.category == TrainerCategory.advancedTrainer ? 'Advanced Trainer' : 'Personal Trainer'),
          _buildSummaryLine('Selected Package', '${widget.plan.title} (${widget.plan.sessionsCount} Sessions)'),
          _buildSummaryLine('Session Duration', '60 Minutes'),
          _buildSummaryLine('Scheduled Date', '${_selectedDate.day} ${_getShortMonth(_selectedDate.month)} ${_selectedDate.year}'),
          _buildSummaryLine('Time Slot', _selectedStartTime != null ? '$_selectedStartTime - $_selectedEndTime' : 'Pending Selection'),
          _buildSummaryLine('Workout Location', locationSummary),
          if (dist != null)
            _buildSummaryLine('Coach Travel Distance', '${dist.toStringAsFixed(1)} km (Included)'),
          const Divider(height: 18, color: Color(0xFFF0F0F0)),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Total Package Price', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600, fontSize: 13, color: kDark)),
              Text(widget.plan.formattedPrice, style: const TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600, fontSize: 15, color: kDark)),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: const Text(
              '• Step 2: Submitting sends a booking request to coach. No charge is made yet.\n• 15-Minute Payment Window: Once coach accepts, your 15-minute checkout hold begins.\n• Travel expenses and gym access are covered. 12-Hour Cancellation Rule applies.',
              style: TextStyle(fontFamily: 'Outfit', fontSize: 10, color: Color(0xFF78350F), height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryLine(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontFamily: 'Outfit', fontSize: 11.5, color: kGrey)),
          Flexible(
            child: Text(
              value,
              style: const TextStyle(fontFamily: 'Outfit', fontSize: 11.5, fontWeight: FontWeight.w600, color: kDark),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  String _getShortDay(int weekday) {
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return days[(weekday - 1) % 7];
  }

  String _getShortMonth(int month) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return months[(month - 1) % 12];
  }
}
