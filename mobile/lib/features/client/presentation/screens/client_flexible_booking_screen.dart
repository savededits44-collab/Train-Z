import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../core/errors/app_exceptions.dart';
import '../../../../services/location_service.dart';
import '../../../../shared/models/flexible_booking_models.dart';
import '../../../../shared/models/gym_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';
import 'client_matching_trainers_screen.dart';

/// Client Flexible Multi-Date Booking Form:
/// Goal, searchable gym (+ free-text fallback), multi-date non-consecutive calendar,
/// uniform or per-date time slots, and budget range.
class ClientFlexibleBookingScreen extends StatefulWidget {
  final String? initialGoal;
  const ClientFlexibleBookingScreen({super.key, this.initialGoal});

  @override
  State<ClientFlexibleBookingScreen> createState() =>
      _ClientFlexibleBookingScreenState();
}

class _ClientFlexibleBookingScreenState
    extends State<ClientFlexibleBookingScreen> {
  static const List<String> _goals = [
    'Weight Loss',
    'Muscle Gain',
    'Strength Training',
    'Yoga & Mobility',
    'HIIT & Cardio',
    'Boxing & Combat',
    'Calisthenics',
    'Injury Rehab',
  ];

  static const List<String> _slotOptions = [
    '06:00', '07:00', '08:00', '09:00', '10:00',
    '16:00', '17:00', '18:00', '19:00',
  ];

  late String _selectedGoal;
  final TextEditingController _gymSearchController = TextEditingController();
  final TextEditingController _gymAreaController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  List<GymModel> _allGyms = const [];
  GymModel? _selectedGym;
  bool _useFreeTextGym = false;

  DateTime _visibleMonth = DateTime(DateTime.now().year, DateTime.now().month);
  final Set<String> _selectedDates = {};
  bool _customSlotPerDate = false;
  String _uniformStartTime = '07:00';
  final Map<String, String> _perDateStartTime = {};

  RangeValues _budgetRange = const RangeValues(400, 1500);

  @override
  void initState() {
    super.initState();
    _selectedGoal = widget.initialGoal ?? _goals.first;
    final cityGyms = LocationService.instance
        .getCommercialGymsForCity(LocationService.instance.currentCityId);
    _allGyms = cityGyms.isNotEmpty
        ? cityGyms
        : List<GymModel>.from(LocationService.curatedPartnerGyms);
    if (_allGyms.isNotEmpty) {
      _selectedGym = _allGyms.first;
      _gymSearchController.text = _selectedGym!.name;
      _gymAreaController.text = _selectedGym!.address;
    }
  }

  @override
  void dispose() {
    _gymSearchController.dispose();
    _gymAreaController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  String _dateKey(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

  String _addOneHour(String hhmm) {
    final parts = hhmm.split(':');
    final h = (int.tryParse(parts[0]) ?? 7) + 1;
    final m = int.tryParse(parts[1]) ?? 0;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }

  void _toggleDate(DateTime dt) {
    final today = DateTime.now();
    final todayStart = DateTime(today.year, today.month, today.day);
    if (dt.isBefore(todayStart)) return;

    final key = _dateKey(dt);
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedDates.contains(key)) {
        _selectedDates.remove(key);
        _perDateStartTime.remove(key);
      } else if (_selectedDates.length < 30) {
        _selectedDates.add(key);
        _perDateStartTime[key] = _uniformStartTime;
      }
    });
  }

  void _showToast(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg, style: const TextStyle(fontFamily: 'Outfit')),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  void _continueToMatches() {
    final gymName = _gymSearchController.text.trim();
    final gymAddress = _gymAreaController.text.trim();

    if (gymName.length < 2) {
      _showToast('Please select or enter a gym name.');
      return;
    }
    if (isProhibitedTrainingLocation(gymName) ||
        isProhibitedTrainingLocation(gymAddress)) {
      _showToast('Please choose a commercial gym (home/private locations are not allowed).');
      return;
    }
    if (_selectedDates.isEmpty) {
      _showToast('Select at least 1 training date on the calendar.');
      return;
    }

    final sortedKeys = _selectedDates.toList()..sort();
    final slots = sortedKeys.map((key) {
      final start = _customSlotPerDate
          ? (_perDateStartTime[key] ?? _uniformStartTime)
          : _uniformStartTime;
      return FlexibleDateSlot(
        date: key,
        startTime: start,
        endTime: _addOneHour(start),
      );
    }).toList();

    HapticFeedback.mediumImpact();
    Navigator.push(
      context,
      appleRoute(
        ClientMatchingTrainersScreen(
          goal: _selectedGoal,
          gymId: _useFreeTextGym ? null : _selectedGym?.id,
          gymName: gymName,
          gymArea: gymAddress.isNotEmpty ? gymAddress : null,
          gymAddress: gymAddress.isNotEmpty ? gymAddress : gymName,
          gymLat: _useFreeTextGym ? null : _selectedGym?.latitude,
          gymLng: _useFreeTextGym ? null : _selectedGym?.longitude,
          dates: slots,
          minBudget: _budgetRange.start.round(),
          maxBudget: _budgetRange.end.round(),
          notes: _notesController.text.trim(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final query = _gymSearchController.text.trim().toLowerCase();
    final filteredGyms = _allGyms
        .where((g) =>
            query.isEmpty ||
            g.name.toLowerCase().contains(query) ||
            g.address.toLowerCase().contains(query))
        .take(5)
        .toList();

    final sortedDates = _selectedDates.toList()..sort();

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Iconsax.arrow_left, color: kDark),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text(
          'Book Sessions',
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: kDark,
          ),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 120),
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── 1. Goal ──
            _sectionLabel('FITNESS GOAL', sf),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _goals.map((g) {
                final active = _selectedGoal == g;
                return ChoiceChip(
                  label: Text(g),
                  selected: active,
                  labelStyle: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 12,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: active ? Colors.white : kDark,
                  ),
                  selectedColor: kDark,
                  backgroundColor: kField,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(color: active ? kLime : kBorder),
                  ),
                  onSelected: (_) {
                    HapticFeedback.selectionClick();
                    setState(() => _selectedGoal = g);
                  },
                );
              }).toList(),
            ),

            const SizedBox(height: 24),

            // ── 2. Gym Selection (Searchable + Free-text fallback) ──
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _sectionLabel('CHOOSE YOUR GYM', sf),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _useFreeTextGym = !_useFreeTextGym;
                      if (_useFreeTextGym) {
                        _selectedGym = null;
                        _gymSearchController.clear();
                        _gymAreaController.clear();
                      }
                    });
                  },
                  child: Text(
                    _useFreeTextGym ? 'Pick from list' : 'Enter manually',
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: kDark,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              'Trainers are not tied to any gym — choose any commercial gym.',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: (11.5 * sf).clamp(10.5, 13.0),
                color: kGrey,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _gymSearchController,
              onChanged: (_) => setState(() {
                if (_selectedGym != null &&
                    _gymSearchController.text.trim() != _selectedGym!.name) {
                  _selectedGym = null;
                  _useFreeTextGym = true;
                }
              }),
              style: const TextStyle(fontFamily: 'Outfit', fontSize: 13.5, color: kDark),
              decoration: InputDecoration(
                hintText: 'Search gym name or enter your own...',
                hintStyle: const TextStyle(fontFamily: 'Outfit', fontSize: 13, color: kGrey),
                prefixIcon: const Icon(Iconsax.building, size: 18, color: Color(0xFFAAAAAA)),
                filled: true,
                fillColor: kField,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _gymAreaController,
              style: const TextStyle(fontFamily: 'Outfit', fontSize: 13, color: kDark),
              decoration: InputDecoration(
                hintText: 'Area / full gym address',
                hintStyle: const TextStyle(fontFamily: 'Outfit', fontSize: 12.5, color: kGrey),
                prefixIcon: const Icon(Iconsax.location, size: 17, color: Color(0xFFAAAAAA)),
                filled: true,
                fillColor: kField,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            if (!_useFreeTextGym && filteredGyms.isNotEmpty) ...[
              const SizedBox(height: 10),
              ...filteredGyms.map((gym) {
                final isPicked = _selectedGym?.id == gym.id;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _selectedGym = gym;
                        _useFreeTextGym = false;
                        _gymSearchController.text = gym.name;
                        _gymAreaController.text = gym.address;
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: isPicked ? kDark : Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: isPicked ? kLime : kBorder),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Iconsax.location,
                            size: 16,
                            color: isPicked ? kLime : kGrey,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  gym.name,
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: isPicked ? Colors.white : kDark,
                                  ),
                                ),
                                Text(
                                  gym.address,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 11,
                                    color: isPicked ? Colors.white70 : kGrey,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (isPicked)
                            const Icon(Icons.check_circle, size: 18, color: kLime),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ],

            const SizedBox(height: 24),

            // ── 3. Multi-Date Non-Consecutive Calendar ──
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _sectionLabel('PICK DATES (${_selectedDates.length} SESSIONS)', sf),
                if (_selectedDates.isNotEmpty)
                  TextButton(
                    onPressed: () => setState(() {
                      _selectedDates.clear();
                      _perDateStartTime.clear();
                    }),
                    child: const Text(
                      'Clear',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 12,
                        color: kGrey,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            _buildCalendar(),

            const SizedBox(height: 24),

            // ── 4. Time Slots (Uniform or Per Date) ──
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _sectionLabel('TIME SLOT', sf),
                Row(
                  children: [
                    const Text(
                      'Per date',
                      style: TextStyle(fontFamily: 'Outfit', fontSize: 12, color: kGrey),
                    ),
                    Switch.adaptive(
                      value: _customSlotPerDate,
                      activeTrackColor: kDark,
                      activeThumbColor: kLime,
                      onChanged: (v) {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _customSlotPerDate = v;
                          for (final d in _selectedDates) {
                            _perDateStartTime.putIfAbsent(d, () => _uniformStartTime);
                          }
                        });
                      },
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (!_customSlotPerDate)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _slotOptions.map((slot) {
                  final active = _uniformStartTime == slot;
                  return ChoiceChip(
                    label: Text(FlexibleDateSlot.format24hTo12h(slot)),
                    selected: active,
                    labelStyle: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 12,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: active ? Colors.white : kDark,
                    ),
                    selectedColor: kDark,
                    backgroundColor: kField,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: BorderSide(color: active ? kLime : kBorder),
                    ),
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(() => _uniformStartTime = slot);
                    },
                  );
                }).toList(),
              )
            else if (sortedDates.isEmpty)
              const Text(
                'Pick dates above to choose a different slot per day.',
                style: TextStyle(fontFamily: 'Outfit', fontSize: 12, color: kGrey),
              )
            else
              Column(
                children: sortedDates.map((dKey) {
                  final cur = _perDateStartTime[dKey] ?? _uniformStartTime;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: kField,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: kBorder),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            FlexibleDateSlot(
                              date: dKey,
                              startTime: cur,
                              endTime: _addOneHour(cur),
                            ).displayDate,
                            style: const TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: kDark,
                            ),
                          ),
                        ),
                        DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: cur,
                            items: _slotOptions
                                .map((s) => DropdownMenuItem(
                                      value: s,
                                      child: Text(
                                        FlexibleDateSlot.format24hTo12h(s),
                                        style: const TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ))
                                .toList(),
                            onChanged: (val) {
                              if (val != null) {
                                setState(() => _perDateStartTime[dKey] = val);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),

            const SizedBox(height: 24),

            // ── 5. Budget Range ──
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _sectionLabel('BUDGET / SESSION', sf),
                Text(
                  '₹${_budgetRange.start.round()} – ₹${_budgetRange.end.round()}',
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: kDark,
                  ),
                ),
              ],
            ),
            RangeSlider(
              values: _budgetRange,
              min: 300,
              max: 3000,
              divisions: 27,
              activeColor: kDark,
              inactiveColor: kBorder,
              onChanged: (v) => setState(() => _budgetRange = v),
            ),

            const SizedBox(height: 12),

            // Optional notes
            TextField(
              controller: _notesController,
              maxLines: 2,
              style: const TextStyle(fontFamily: 'Outfit', fontSize: 13, color: kDark),
              decoration: InputDecoration(
                hintText: 'Any notes or injuries for your trainer (optional)',
                hintStyle: const TextStyle(fontFamily: 'Outfit', fontSize: 12.5, color: kGrey),
                filled: true,
                fillColor: kField,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: kBorder)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: AppPrimaryButton(
              label: _selectedDates.isEmpty
                  ? 'Select Dates to Continue'
                  : 'Find Trainers (${_selectedDates.length} Session${_selectedDates.length == 1 ? '' : 's'})',
              onTap: _continueToMatches,
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionLabel(String text, double sf) {
    return Text(
      text,
      style: TextStyle(
        fontFamily: 'Outfit',
        fontSize: (11.5 * sf).clamp(10.5, 13.0),
        fontWeight: FontWeight.w700,
        letterSpacing: 0.7,
        color: kDark,
      ),
    );
  }

  Widget _buildCalendar() {
    final firstOfMonth = DateTime(_visibleMonth.year, _visibleMonth.month, 1);
    final daysInMonth = DateTime(_visibleMonth.year, _visibleMonth.month + 1, 0).day;
    final leadingBlanks = (firstOfMonth.weekday - 1) % 7; // Mon = 0
    final today = DateTime.now();
    final todayStart = DateTime(today.year, today.month, today.day);
    const months = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December',
    ];
    const weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFAFAFA),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                icon: const Icon(Iconsax.arrow_left_2, size: 18, color: kDark),
                onPressed: () {
                  final prev = DateTime(_visibleMonth.year, _visibleMonth.month - 1);
                  if (prev.year > today.year ||
                      (prev.year == today.year && prev.month >= today.month)) {
                    setState(() => _visibleMonth = prev);
                  }
                },
              ),
              Text(
                '${months[_visibleMonth.month - 1]} ${_visibleMonth.year}',
                style: const TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: kDark,
                ),
              ),
              IconButton(
                icon: const Icon(Iconsax.arrow_right_3, size: 18, color: kDark),
                onPressed: () {
                  setState(() {
                    _visibleMonth =
                        DateTime(_visibleMonth.year, _visibleMonth.month + 1);
                  });
                },
              ),
            ],
          ),
          Row(
            children: weekdays
                .map((w) => Expanded(
                      child: Center(
                        child: Text(
                          w,
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: kGrey,
                          ),
                        ),
                      ),
                    ))
                .toList(),
          ),
          const SizedBox(height: 8),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
            ),
            itemCount: leadingBlanks + daysInMonth,
            itemBuilder: (context, index) {
              if (index < leadingBlanks) return const SizedBox.shrink();
              final day = index - leadingBlanks + 1;
              final dt = DateTime(_visibleMonth.year, _visibleMonth.month, day);
              final key = _dateKey(dt);
              final isPast = dt.isBefore(todayStart);
              final isSelected = _selectedDates.contains(key);

              return GestureDetector(
                onTap: isPast ? null : () => _toggleDate(dt),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: kAppleCurve,
                  decoration: BoxDecoration(
                    color: isSelected ? kDark : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: isSelected ? Border.all(color: kLime, width: 1.5) : null,
                  ),
                  child: Center(
                    child: Text(
                      '$day',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 12.5,
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                        color: isPast
                            ? const Color(0xFFCCCCCC)
                            : isSelected
                                ? kLime
                                : kDark,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
