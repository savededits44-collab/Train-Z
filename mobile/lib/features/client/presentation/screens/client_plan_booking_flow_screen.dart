import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../core/config/auth_config.dart';
import '../../../../services/auth_service.dart';
import '../../../../services/booking_service.dart';
import '../../../../services/client_address_service.dart';
import '../../../../services/firestore_service.dart';
import '../../../../services/location_service.dart';
import '../../../../shared/models/client_address_model.dart';
import '../../../../shared/models/client_profile_model.dart';
import '../../../../shared/models/trainer_profile_model.dart';
import '../../../../shared/models/training_plan_model.dart';
import '../../../../shared/models/user_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';
import 'client_booking_confirmation_screen.dart';
import 'saved_locations_screen.dart';
import 'workout_location_screen.dart';

/// Guided 3-step Fixed-Plan booking flow:
/// 1. Select a training plan (1 Day, 3 Days, 1 Week, 1 Month, 3 Months, 6 Months)
/// 2. Pick start day & preferred workout time (pre-filled from client_profiles)
/// 3. Confirm workout location & broadcast request to all approved gender- &
///    city-matched coaches (first coach to accept gets assigned; client pays after accept).
class ClientPlanBookingFlowScreen extends StatefulWidget {
  final Gender? clientGender;
  final String? clientId;
  final String? cityId;
  final ClientProfileModel? clientProfile;
  final TrainingPlanModel? initialPlan;
  final int initialStep;

  const ClientPlanBookingFlowScreen({
    super.key,
    this.clientGender,
    this.clientId,
    this.cityId,
    this.clientProfile,
    this.initialPlan,
    this.initialStep = 0,
  });

  @override
  State<ClientPlanBookingFlowScreen> createState() =>
      _ClientPlanBookingFlowScreenState();
}

class _ClientPlanBookingFlowScreenState
    extends State<ClientPlanBookingFlowScreen> {
  static const List<int> _hourOptions = [
    6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21,
  ];

  static const List<String> _weekdayShort = [
    'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun',
  ];

  static const List<String> _monthShort = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  late int _step; // 0 = Plan, 1 = Day & Time, 2 = Available Trainers
  late TrainingPlanModel _selectedPlan;
  late DateTime _selectedDate;
  int _selectedHour = 7; // 07:00 AM default

  ClientProfileModel? _clientProfile;
  ClientAddressModel? _selectedAddress;
  bool _isSubmittingBroadcast = false;
  String? _submitError;
  final TextEditingController _notesController = TextEditingController();
  late String _clientId;
  late Gender _clientGender;
  late String _cityId;
  Stream<List<TrainerDisplayModel>>? _trainersStream;
  Stream<List<TrainingPlanModel>>? _plansStream;

  @override
  void initState() {
    super.initState();
    _selectedPlan = widget.initialPlan ?? TrainingPlanModel.platformPackages[2];
    _step = widget.initialStep.clamp(0, 2);
    final now = DateTime.now();
    _selectedDate = DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
    _clientProfile = widget.clientProfile;
    _clientId = widget.clientId ?? AuthService().currentUser?.uid ?? '';
    _clientGender = widget.clientGender ?? Gender.male;
    _cityId = widget.cityId ?? LocationService.instance.currentCityId;

    _preFillFromProfile(_clientProfile);
    if ((_clientProfile == null || widget.clientGender == null) &&
        _clientId.isNotEmpty) {
      _loadClientProfile();
    }
    if (_clientId.isNotEmpty) {
      _loadDefaultAddress();
    }
    _plansStream = FirestoreService().streamPlatformTrainingPlans();
    _trainersStream = FirestoreService().streamApprovedTrainersDisplay(
      clientGender: _clientGender,
      cityId: _cityId,
      limit: 50,
    );
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadDefaultAddress() async {
    try {
      final addr = await ClientAddressService.instance.getDefaultAddress(_clientId);
      if (!mounted || addr == null) return;
      setState(() => _selectedAddress = addr);
    } catch (_) {
      // Safe offline/test fallback when Firebase isn't initialized
    }
  }

  Future<void> _loadClientProfile() async {
    try {
      final profileFuture = _clientProfile == null
          ? FirestoreService().streamClientProfile(_clientId).first
          : Future<ClientProfileModel?>.value(_clientProfile);
      final userFuture = widget.clientGender == null
          ? AuthService().getUserModel(_clientId)
          : Future<UserModel?>.value(null);

      final profile = await profileFuture;
      final userModel = await userFuture;
      if (!mounted) return;

      final resolvedGender = userModel?.gender;
      final genderChanged =
          resolvedGender != null && resolvedGender != _clientGender;

      if (profile == null && !genderChanged) return;
      setState(() {
        if (profile != null && _clientProfile == null) {
          _clientProfile = profile;
          _preFillFromProfile(profile);
        }
        if (genderChanged) {
          _clientGender = resolvedGender;
          _trainersStream = FirestoreService().streamApprovedTrainersDisplay(
            clientGender: _clientGender,
            cityId: _cityId,
            limit: 50,
          );
        }
      });
    } catch (_) {
      // Safe fallback to defaults if profile stream fails
    }
  }

  void _preFillFromProfile(ClientProfileModel? profile) {
    final pref = profile?.preferredWorkoutTime?.trim();
    if (pref == null || pref.isEmpty) return;

    final parsedHour = _parseHourFromPreference(pref);
    if (parsedHour != null && _hourOptions.contains(parsedHour)) {
      _selectedHour = parsedHour;
    }
  }

  int? _parseHourFromPreference(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('morning')) return 7;
    if (lower.contains('midday')) return 11;
    if (lower.contains('afternoon')) return 16;
    if (lower.contains('evening')) return 19;

    final match = RegExp(r'(\d{1,2})(?::(\d{2}))?\s*(am|pm)', caseSensitive: false)
        .firstMatch(raw);
    if (match != null) {
      var h = int.tryParse(match.group(1)!) ?? 7;
      final period = match.group(3)!.toUpperCase();
      if (period == 'PM' && h != 12) h += 12;
      if (period == 'AM' && h == 12) h = 0;
      return h.clamp(6, 21);
    }
    return null;
  }

  String _formatHour(int hour24) {
    final period = hour24 >= 12 ? 'PM' : 'AM';
    final h12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
    return '${h12.toString().padLeft(2, '0')}:00 $period';
  }

  String _formatHourCompact(int hour24) {
    final period = hour24 >= 12 ? 'PM' : 'AM';
    final h12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
    return '$h12:00 $period';
  }

  String _formatHourShort(int hour24) {
    final normalized = hour24 % 24;
    final period = normalized >= 12 ? 'PM' : 'AM';
    final h12 = normalized % 12 == 0 ? 12 : normalized % 12;
    return '$h12 $period';
  }

  String _formatDateLabel(DateTime dt) {
    return '${_weekdayShort[dt.weekday - 1]}, ${dt.day} ${_monthShort[dt.month - 1]}';
  }

  Future<void> _openSavedLocationsPicker() async {
    HapticFeedback.lightImpact();
    final picked = await Navigator.of(context).push<ClientAddressModel>(
      appleRoute(
        SavedLocationsScreen(
          clientId: _clientId,
          selectMode: true,
          selectedAddressId: _selectedAddress?.id,
        ),
      ),
    );
    if (!mounted) return;
    if (picked != null) {
      setState(() {
        _selectedAddress = picked;
        _submitError = null;
      });
    } else {
      _loadDefaultAddress();
    }
  }

  Future<void> _openAddWorkoutLocation() async {
    HapticFeedback.lightImpact();
    final saved = await Navigator.of(context).push<ClientAddressModel>(
      appleRoute(const WorkoutLocationScreen(popWithAddress: true)),
    );
    if (!mounted || saved == null) return;
    setState(() {
      _selectedAddress = saved;
      _submitError = null;
    });
  }

  Future<void> _submitBroadcastBooking(List<TrainerDisplayModel> matchedTrainers) async {
    if (_isSubmittingBroadcast) return;
    setState(() {
      _isSubmittingBroadcast = true;
      _submitError = null;
    });
    HapticFeedback.mediumImpact();

    try {
      final user = () {
        try {
          return FirebaseAuth.instance.currentUser;
        } catch (_) {
          return null;
        }
      }();
      final clientName = (user?.displayName?.trim().isNotEmpty == true)
          ? user!.displayName!.trim()
          : 'TRAIN Z Athlete';
      final clientPhone = user?.phoneNumber ?? '';

      final fallbackCity = LocationService.instance.getCityName(_cityId);
      final isPayAfterSession = !AuthConfig.onlinePaymentsEnabled;
      final workoutLoc = _selectedAddress != null
          ? {
              ..._selectedAddress!.toPublicBookingMap(),
              if (isPayAfterSession && _selectedAddress!.fullAddress.trim().isNotEmpty)
                'fullAddress': _selectedAddress!.fullAddress.trim(),
              if (isPayAfterSession) 'isExactShared': true,
            }
          : <String, dynamic>{
              'addressId': '',
              'label': 'Home',
              'area': '',
              'city': fallbackCity.isNotEmpty ? fallbackCity : 'Pune',
              'isExactShared': false,
            };

      final booking = await BookingService.instance.createFixedPlanBroadcastBooking(
        clientId: _clientId.isNotEmpty ? _clientId : (user?.uid ?? 'client_guest'),
        clientName: clientName,
        clientPhone: clientPhone,
        clientGender: _clientGender,
        packageId: _selectedPlan.id,
        packageName: _selectedPlan.title,
        packagePrice: _selectedPlan.price,
        sessionsCount: _selectedPlan.sessionsCount,
        validityDays: _selectedPlan.validityDays,
        sessionDate: _selectedDate,
        startTime: _formatHour(_selectedHour),
        endTime: _formatHour(_selectedHour + 1),
        workoutLocation: workoutLoc,
        cityId: _cityId,
        notes: _notesController.text.trim(),
        localCandidateTrainerIds: matchedTrainers.map((t) => t.uid).toList(),
      );

      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        appleRoute(
          ClientBookingConfirmationScreen(
            booking: booking,
            plan: _selectedPlan,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmittingBroadcast = false;
        _submitError = e.toString().replaceFirst('AuthException: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      'Choose Plan',
      'Select Day & Time',
      'Confirm & Broadcast',
    ];

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FB),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18, color: kDark),
          onPressed: () {
            if (_step > 0) {
              setState(() => _step--);
            } else {
              Navigator.pop(context);
            }
          },
        ),
        title: Text(
          titles[_step],
          style: const TextStyle(
            fontFamily: 'Outfit',
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: kDark,
            letterSpacing: -0.2,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 18),
            child: Center(
              child: Text(
                'Step ${_step + 1} of 3',
                style: const TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF71717A),
                ),
              ),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: _buildStepIndicator(),
        ),
      ),
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: _step == 0
              ? _buildPlanStep()
              : _step == 1
                  ? _buildDateTimeStep()
                  : _buildTrainersStep(),
        ),
      ),
      bottomNavigationBar: _step < 2 ? _buildBottomBar() : null,
    );
  }

  Widget _buildStepIndicator() {
    return LinearProgressIndicator(
      value: (_step + 1) / 3,
      minHeight: 2.5,
      backgroundColor: const Color(0xFFECEEF2),
      valueColor: const AlwaysStoppedAnimation<Color>(kDark),
    );
  }

  Widget _buildPlanStep() {
    return StreamBuilder<List<TrainingPlanModel>>(
      key: const ValueKey('step_plan'),
      stream: _plansStream,
      initialData: TrainingPlanModel.platformPackages,
      builder: (context, snap) {
        final plans = (snap.data != null && snap.data!.isNotEmpty)
            ? snap.data!
            : TrainingPlanModel.platformPackages;
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          children: [
            const Text(
              'Select a training plan',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: kDark,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Next, choose your start date and time to view available coaches.',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 12.5,
                color: Color(0xFF71717A),
              ),
            ),
            const SizedBox(height: 16),
            ...plans.map((plan) {
              final isSelected = _selectedPlan.id == plan.id;
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _selectedPlan = plan);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: isSelected ? kDark : const Color(0xFFEAECEF),
                        width: isSelected ? 1.6 : 1,
                      ),
                      boxShadow: isSelected
                          ? [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.05),
                                blurRadius: 16,
                                offset: const Offset(0, 6),
                              ),
                            ]
                          : null,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: isSelected ? kDark : Colors.transparent,
                            border: Border.all(
                              color: isSelected ? kDark : const Color(0xFFD1D5DB),
                              width: 1.5,
                            ),
                          ),
                          child: isSelected
                              ? Center(
                                  child: Container(
                                    width: 8,
                                    height: 8,
                                    decoration: const BoxDecoration(
                                      color: kLime,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                )
                              : null,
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
                                      plan.title,
                                      style: const TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        color: kDark,
                                      ),
                                    ),
                                  ),
                                  if (plan.popular) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: kDark,
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: const Text(
                                        'POPULAR',
                                        style: TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: 9,
                                          fontWeight: FontWeight.w700,
                                          color: kLime,
                                          letterSpacing: 0.5,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${plan.sessionsCount} session${plan.sessionsCount > 1 ? 's' : ''} · ${plan.validityDays} day${plan.validityDays > 1 ? 's' : ''} validity',
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 12,
                                  color: Color(0xFF52525B),
                                ),
                              ),
                              if (plan.savingsPercent > 0) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'Save ${plan.savingsPercent}% · ₹${plan.pricePerSession.round()} per session',
                                  style: const TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF365314),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          plan.formattedPrice,
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: kDark,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        );
      },
    );
  }

  Widget _buildDateTimeStep() {
    final today = DateTime.now();
    final start = DateTime(today.year, today.month, today.day);
    final tomorrow = start.add(const Duration(days: 1));
    final days = List.generate(14, (i) => start.add(Duration(days: i)));
    final endDate = _selectedDate.add(Duration(days: _selectedPlan.validityDays - 1));

    final selectedPeriod = _selectedHour < 12
        ? 0
        : _selectedHour < 17
            ? 1
            : 2;

    final periodHours = selectedPeriod == 0
        ? _hourOptions.where((h) => h < 12).toList()
        : selectedPeriod == 1
            ? _hourOptions.where((h) => h >= 12 && h < 17).toList()
            : _hourOptions.where((h) => h >= 17).toList();

    final isToday = _selectedDate.year == start.year &&
        _selectedDate.month == start.month &&
        _selectedDate.day == start.day;
    final isTomorrow = _selectedDate.year == tomorrow.year &&
        _selectedDate.month == tomorrow.month &&
        _selectedDate.day == tomorrow.day;

    final dayLabel = isToday
        ? 'Today, ${_formatDateLabel(_selectedDate)}'
        : isTomorrow
            ? 'Tomorrow, ${_formatDateLabel(_selectedDate)}'
            : _formatDateLabel(_selectedDate);

    return ListView(
      key: const ValueKey('step_datetime'),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
      physics: const BouncingScrollPhysics(),
      children: [
        // 1. Matte Obsidian Booking Summary Card (matches Home Hero style)
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF121318), Color(0xFF1B1D24)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.08),
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(
                      color: kLime,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'BOOKING SUMMARY',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: 0.70),
                        letterSpacing: 1.1,
                      ),
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _step = 0);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                        ),
                      ),
                      child: const Text(
                        'Change Plan',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      _selectedPlan.title,
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        letterSpacing: -0.4,
                      ),
                    ),
                  ),
                  Text(
                    _selectedPlan.formattedPrice,
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: kLime,
                      letterSpacing: -0.3,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                '${_selectedPlan.sessionsCount} session${_selectedPlan.sessionsCount > 1 ? 's' : ''} · ${_selectedPlan.sessionDurationMinutes} min per session',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 12,
                  color: Colors.white.withValues(alpha: 0.68),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: Row(
                    key: ValueKey('${_selectedDate.toIso8601String()}_$_selectedHour'),
                    children: [
                      const Icon(Iconsax.calendar_1, size: 14, color: kLime),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '$dayLabel · ${_formatHourCompact(_selectedHour)} – ${_formatHourShort(_selectedHour + 1)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _selectedPlan.validityDays <= 1
                            ? '1 day'
                            : 'Thru ${_formatDateLabel(endDate)}',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: Colors.white.withValues(alpha: 0.62),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 24),

        // 2. Clean Start Date Section
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Expanded(
              child: Text(
                'Start date',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: kDark,
                  letterSpacing: -0.2,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _formatDateLabel(_selectedDate),
              style: const TextStyle(
                fontFamily: 'Outfit',
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF52525B),
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        const Text(
          'Choose the day your training plan begins.',
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: 12,
            color: Color(0xFF71717A),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 82,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            itemCount: days.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final d = days[idx];
              final selected = d.year == _selectedDate.year &&
                  d.month == _selectedDate.month &&
                  d.day == _selectedDate.day;
              final isDayToday = idx == 0;
              return InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _selectedDate = d);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 62,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: selected ? kDark : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: selected ? kDark : const Color(0xFFEAECEF),
                    ),
                    boxShadow: selected
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.10),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ]
                        : null,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isDayToday ? 'Today' : _weekdayShort[d.weekday - 1],
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: selected
                              ? Colors.white.withValues(alpha: 0.72)
                              : const Color(0xFF71717A),
                        ),
                      ),
                      Text(
                        '${d.day}',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: selected ? Colors.white : kDark,
                          height: 1.0,
                        ),
                      ),
                      Text(
                        _monthShort[d.month - 1],
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 10,
                          fontWeight: FontWeight.w500,
                          color: selected
                              ? kLime
                              : const Color(0xFF9CA3AF),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),

        const SizedBox(height: 24),

        // 3. Architectural White Card for Preferred Workout Time (matches Home Spotlight Card)
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFEAECEF)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.035),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Preferred workout time',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: kDark,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F6F8),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      '60 min',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF52525B),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              const Text(
                'We show verified coaches available at this daily hour.',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 12,
                  color: Color(0xFF71717A),
                ),
              ),
              const SizedBox(height: 14),

              // Sliding Segmented Period Control
              Container(
                height: 42,
                padding: const EdgeInsets.all(3.5),
                decoration: BoxDecoration(
                  color: const Color(0xFFF2F4F7),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final segmentWidth = constraints.maxWidth / 3;
                    const periods = [
                      (Iconsax.sun_1, 'Morning'),
                      (Iconsax.sun, 'Afternoon'),
                      (Iconsax.moon, 'Evening'),
                    ];
                    const defaultHours = [7, 13, 18];

                    return Stack(
                      children: [
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 210),
                          curve: Curves.easeOutCubic,
                          left: selectedPeriod * segmentWidth,
                          top: 0,
                          bottom: 0,
                          width: segmentWidth,
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(9),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.055),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Row(
                          children: List.generate(3, (idx) {
                            final active = selectedPeriod == idx;
                            final (icon, label) = periods[idx];
                            return Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  if (!active) {
                                    setState(() => _selectedHour = defaultHours[idx]);
                                  }
                                },
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      icon,
                                      size: 13,
                                      color: active ? kDark : const Color(0xFF71717A),
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: 12.5,
                                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                          color: active ? kDark : const Color(0xFF71717A),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),
                        ),
                      ],
                    );
                  },
                ),
              ),

              const SizedBox(height: 14),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: KeyedSubtree(
                  key: ValueKey('period_$selectedPeriod'),
                  child: _buildTimeHourGrid(periodHours),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTimeHourGrid(List<int> hours) {
    final rows = <List<int>>[];
    for (var i = 0; i < hours.length; i += 3) {
      rows.add(hours.sublist(i, (i + 3).clamp(0, hours.length)));
    }

    return Column(
      children: List.generate(rows.length, (rowIndex) {
        final rowHours = rows[rowIndex];
        final isLastRow = rowIndex == rows.length - 1;
        return Padding(
          padding: EdgeInsets.only(bottom: isLastRow ? 0 : 8),
          child: Row(
            children: List.generate(3, (col) {
              if (col >= rowHours.length) {
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: col == 0 ? 0 : 8),
                    child: const SizedBox.shrink(),
                  ),
                );
              }
              final h = rowHours[col];
              final selected = _selectedHour == h;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(left: col == 0 ? 0 : 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedHour = h);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      height: 46,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: selected ? kDark : const Color(0xFFF8F9FB),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selected ? kDark : const Color(0xFFEAECEF),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (selected) ...[
                            Container(
                              width: 5,
                              height: 5,
                              margin: const EdgeInsets.only(right: 5),
                              decoration: const BoxDecoration(
                                color: kLime,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ],
                          Flexible(
                            child: Text(
                              _formatHourCompact(h),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 12.5,
                                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                                color: selected ? Colors.white : kDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        );
      }),
    );
  }

  Widget _buildTrainersStep() {
    final cityLabel = (_selectedAddress?.city.trim().isNotEmpty == true)
        ? _selectedAddress!.city.trim()
        : LocationService.instance.getCityName(_cityId);
    final areaCityLabel = _selectedAddress != null
        ? _selectedAddress!.publicAreaCity
        : (cityLabel.isNotEmpty ? cityLabel : 'Pune');

    return StreamBuilder<List<TrainerDisplayModel>>(
      key: const ValueKey('step_trainers'),
      stream: _trainersStream,
      builder: (context, snapshot) {
        final matchedCoaches = snapshot.data ?? const <TrainerDisplayModel>[];
        final isWaiting =
            snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData;

        return Column(
          children: [
            // Compact summary header
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
              color: Colors.white,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_selectedPlan.title} · ${_formatDateLabel(_selectedDate)} · ${_formatHourCompact(_selectedHour)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: kDark,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _step = 1),
                    style: TextButton.styleFrom(
                      foregroundColor: kDark,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    ),
                    child: const Text(
                      'Edit',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFEAECEF)),

            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                physics: const BouncingScrollPhysics(),
                children: [
                  // 1. Broadcast First-to-Accept Info Hero Card
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF121318), Color(0xFF1B1D24)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.10),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                decoration: BoxDecoration(
                                  color: kLime.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Iconsax.flash_1, size: 12, color: kLime),
                                    SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        'FIRST COACH TO ACCEPT WINS',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w700,
                                          color: kLime,
                                          letterSpacing: 0.5,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              _selectedPlan.formattedPrice,
                              style: const TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          isWaiting
                              ? 'Finding approved coaches in $areaCityLabel...'
                              : matchedCoaches.isNotEmpty
                                  ? 'Broadcasting to ${matchedCoaches.length} approved coach${matchedCoaches.length > 1 ? 'es' : ''}'
                                  : 'Broadcasting to approved coaches in ${cityLabel.isNotEmpty ? cityLabel : 'your city'}',
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          AuthConfig.onlinePaymentsEnabled
                              ? 'Your request goes to all approved coaches in your city matching your profile. The first coach who accepts gets assigned automatically — and you pay only after they accept.'
                              : 'Your request goes to all approved coaches in your city matching your profile. The first coach who accepts is confirmed right away — pay via Cash or UPI directly after your session.',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.74),
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // 2. Plan & Schedule Summary
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFEAECEF)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'SESSION SUMMARY',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF71717A),
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _buildSummaryDetailRow(
                          Iconsax.award,
                          'Plan',
                          '${_selectedPlan.title} (${_selectedPlan.sessionsCount} sessions · ${_selectedPlan.validityDays}d)',
                        ),
                        const SizedBox(height: 8),
                        _buildSummaryDetailRow(
                          Iconsax.calendar_1,
                          'Start Date',
                          _formatDateLabel(_selectedDate),
                        ),
                        const SizedBox(height: 8),
                        _buildSummaryDetailRow(
                          Iconsax.clock,
                          'Daily Time',
                          '${_formatHourCompact(_selectedHour)} – ${_formatHourCompact(_selectedHour + 1)} (60 min)',
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // 3. Workout Location Card (area & city shared pre-payment; exact address unlocked after payment)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFEAECEF)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Iconsax.location, size: 16, color: kDark),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Workout Location',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: kDark,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: _selectedAddress != null
                                  ? _openSavedLocationsPicker
                                  : _openAddWorkoutLocation,
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: Text(
                                _selectedAddress != null ? 'Change' : 'Add Address',
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: kDark,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _selectedAddress != null
                              ? '${_selectedAddress!.label} · $areaCityLabel'
                              : '$areaCityLabel (Save exact address anytime for post-payment unlock)',
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF374151),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          AuthConfig.onlinePaymentsEnabled
                              ? 'Privacy Lock: Coaches only see your area & city before payment. Exact address is revealed only after you pay.'
                              : 'Pay After Session: Pay via Cash or UPI directly after your session. Your workout address is shared with the matched coach upon booking.',
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 11,
                            color: Color(0xFF71717A),
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  // 4. Optional Notes for Coaches
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFEAECEF)),
                    ),
                    child: TextField(
                      controller: _notesController,
                      maxLines: 2,
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 13,
                        color: kDark,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Workout goal or preferences (optional)',
                        labelStyle: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 12.5,
                          color: Color(0xFF71717A),
                        ),
                        hintText: 'e.g. Fat loss, strength training, beginner friendly...',
                        hintStyle: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 12,
                          color: Color(0xFF9CA3AF),
                        ),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                    ),
                  ),

                  if (_submitError != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFFCA5A5)),
                      ),
                      child: Text(
                        _submitError!,
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 12,
                          color: Color(0xFFB91C1C),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Submit CTA Bar
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFEAECEF))),
              ),
              child: SafeArea(
                top: false,
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _isSubmittingBroadcast
                        ? null
                        : () => _submitBroadcastBooking(matchedCoaches),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kDark,
                      foregroundColor: kLime,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: _isSubmittingBroadcast
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: kLime,
                            ),
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Iconsax.send_2, size: 18, color: kLime),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  AuthConfig.onlinePaymentsEnabled
                                      ? 'Send Booking Request to Coaches'
                                      : 'Pay After Session · Send Request',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    color: kLime,
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSummaryDetailRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, size: 15, color: kDark),
        const SizedBox(width: 8),
        Text(
          '$label:',
          style: const TextStyle(
            fontFamily: 'Outfit',
            fontSize: 12,
            color: Color(0xFF71717A),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: const TextStyle(
              fontFamily: 'Outfit',
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: kDark,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBottomBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFEAECEF))),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_step == 1) ...[
              const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Iconsax.shield_tick, size: 13, color: Color(0xFF15803D)),
                  SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      'Real-time availability · Pay only after confirming a coach',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFF52525B),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: () {
                  HapticFeedback.lightImpact();
                  setState(() => _step++);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: kLime,
                  foregroundColor: kDark,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(
                        _step == 0
                            ? 'Continue · ${_selectedPlan.title} (${_selectedPlan.formattedPrice})'
                            : 'Review & Send Request',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: kDark,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(
                      Icons.arrow_forward_rounded,
                      size: 18,
                      color: kDark,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
