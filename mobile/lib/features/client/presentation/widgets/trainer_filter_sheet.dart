import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../widgets/app_widgets.dart';

/// Filter state parameters for discovering trainers
class TrainerFilterState {
  final Set<String> specializations;
  final String experienceLevel; // 'All', '1-3 years', '3-5 years', '5+ years'
  final double minRating; // 0.0, 4.0, 4.5, 4.8
  final String? cityId; // null = any or client's current city
  final bool availableSlotsOnly;
  final Set<String> trainingGoals;
  final String gender; // 'All', 'Male', 'Female'
  final int? dayOfWeek; // null = Any, 1=Mon .. 7=Sun
  final String timeSlot; // 'All', 'Morning', 'Afternoon', 'Evening'
  final int? exactHour; // null = Any, or 6..21 (e.g. 19 = 7:00 PM - 8:00 PM)

  const TrainerFilterState({
    this.specializations = const {},
    this.experienceLevel = 'All',
    this.minRating = 0.0,
    this.cityId,
    this.availableSlotsOnly = false,
    this.trainingGoals = const {},
    this.gender = 'All',
    this.dayOfWeek,
    this.timeSlot = 'All',
    this.exactHour,
  });

  bool get hasActiveFilters =>
      specializations.isNotEmpty ||
      experienceLevel != 'All' ||
      minRating > 0.0 ||
      (cityId != null && cityId!.isNotEmpty) ||
      availableSlotsOnly ||
      trainingGoals.isNotEmpty ||
      gender != 'All' ||
      dayOfWeek != null ||
      timeSlot != 'All' ||
      exactHour != null;

  int get activeFilterCount {
    int count = 0;
    if (specializations.isNotEmpty) count += specializations.length;
    if (experienceLevel != 'All') count += 1;
    if (minRating > 0.0) count += 1;
    if (cityId != null && cityId!.isNotEmpty) count += 1;
    if (availableSlotsOnly) count += 1;
    if (trainingGoals.isNotEmpty) count += trainingGoals.length;
    if (gender != 'All') count += 1;
    if (dayOfWeek != null) count += 1;
    if (timeSlot != 'All') count += 1;
    if (exactHour != null) count += 1;
    return count;
  }

  static const _unset = Object();

  TrainerFilterState copyWith({
    Set<String>? specializations,
    String? experienceLevel,
    double? minRating,
    String? cityId,
    bool? availableSlotsOnly,
    Set<String>? trainingGoals,
    String? gender,
    Object? dayOfWeek = _unset,
    String? timeSlot,
    Object? exactHour = _unset,
  }) {
    return TrainerFilterState(
      specializations: specializations ?? this.specializations,
      experienceLevel: experienceLevel ?? this.experienceLevel,
      minRating: minRating ?? this.minRating,
      cityId: cityId ?? this.cityId,
      availableSlotsOnly: availableSlotsOnly ?? this.availableSlotsOnly,
      trainingGoals: trainingGoals ?? this.trainingGoals,
      gender: gender ?? this.gender,
      dayOfWeek: identical(dayOfWeek, _unset) ? this.dayOfWeek : dayOfWeek as int?,
      timeSlot: timeSlot ?? this.timeSlot,
      exactHour: identical(exactHour, _unset) ? this.exactHour : exactHour as int?,
    );
  }
}

/// Comprehensive filter bottom sheet for the Find Trainer section
class TrainerFilterSheet extends StatefulWidget {
  final TrainerFilterState initialFilter;
  final ValueChanged<TrainerFilterState> onApply;

  const TrainerFilterSheet({
    super.key,
    required this.initialFilter,
    required this.onApply,
  });

  static Future<void> show(
    BuildContext context, {
    required TrainerFilterState initialFilter,
    required ValueChanged<TrainerFilterState> onApply,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => TrainerFilterSheet(
        initialFilter: initialFilter,
        onApply: onApply,
      ),
    );
  }

  @override
  State<TrainerFilterSheet> createState() => _TrainerFilterSheetState();
}

class _TrainerFilterSheetState extends State<TrainerFilterSheet> {
  late Set<String> _specializations;
  late String _experienceLevel;
  late double _minRating;
  late String? _cityId;
  late bool _availableSlotsOnly;
  late Set<String> _trainingGoals;
  late String _gender;
  late int? _dayOfWeek;
  late String _timeSlot;
  late int? _exactHour;

  final List<String> _genderOptions = const ['All', 'Male', 'Female'];
  final List<(int?, String)> _dayOptions = const [
    (null, 'Any'),
    (1, 'Mon'),
    (2, 'Tue'),
    (3, 'Wed'),
    (4, 'Thu'),
    (5, 'Fri'),
    (6, 'Sat'),
    (7, 'Sun'),
  ];
  final List<(String, String)> _timeSlotOptions = const [
    ('All', 'Any Time'),
    ('Morning', 'Morning (6–11 AM)'),
    ('Afternoon', 'Afternoon (12–4 PM)'),
    ('Evening', 'Evening (4–9 PM)'),
  ];

  static const List<int> _exactHourOptions = [
    6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21,
  ];

  String _formatHourRange(int h24) {
    String fmt(int h) {
      final p = h >= 12 ? 'PM' : 'AM';
      final h12 = h % 12 == 0 ? 12 : h % 12;
      return '$h12 $p';
    }
    return '${fmt(h24)} – ${fmt(h24 + 1)}';
  }

  final List<String> _specialtyOptions = [
    'Weight Loss',
    'Muscle Gain',
    'Strength',
    'Yoga',
    'Cardio & HIIT',
  ];

  @override
  void initState() {
    super.initState();
    _specializations = Set.from(widget.initialFilter.specializations);
    _experienceLevel = widget.initialFilter.experienceLevel;
    _minRating = widget.initialFilter.minRating;
    _cityId = widget.initialFilter.cityId;
    _availableSlotsOnly = widget.initialFilter.availableSlotsOnly;
    _trainingGoals = Set.from(widget.initialFilter.trainingGoals);
    _gender = widget.initialFilter.gender;
    _dayOfWeek = widget.initialFilter.dayOfWeek;
    _timeSlot = widget.initialFilter.timeSlot;
    _exactHour = widget.initialFilter.exactHour;
  }

  void _reset() {
    HapticFeedback.lightImpact();
    setState(() {
      _specializations.clear();
      _experienceLevel = 'All';
      _minRating = 0.0;
      _cityId = null;
      _availableSlotsOnly = false;
      _trainingGoals.clear();
      _gender = 'All';
      _dayOfWeek = null;
      _timeSlot = 'All';
      _exactHour = null;
    });
  }

  void _apply() {
    HapticFeedback.mediumImpact();
    final filter = TrainerFilterState(
      specializations: _specializations,
      experienceLevel: _experienceLevel,
      minRating: _minRating,
      cityId: _cityId,
      availableSlotsOnly: _availableSlotsOnly,
      trainingGoals: _trainingGoals,
      gender: _gender,
      dayOfWeek: _dayOfWeek,
      timeSlot: _timeSlot,
      exactHour: _exactHour,
    );
    widget.onApply(filter);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final h = MediaQuery.of(context).size.height;

    return Container(
      constraints: BoxConstraints(maxHeight: h * 0.88),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Top Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 16, 22, 12),
              child: Column(
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE0E0E0),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: kDark,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(Iconsax.filter_edit, color: kLime, size: 18),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'Filters',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (18.0 * sf).clamp(16.0, 22.0),
                              fontWeight: FontWeight.w600,
                              color: kDark,
                            ),
                          ),
                        ],
                      ),
                      TextButton(
                        onPressed: _reset,
                        child: const Text(
                          'Reset All',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontWeight: FontWeight.w500,
                            color: Color(0xFFDC2626),
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFEEEEEE)),

            // Filter Content (Simple & Focused)
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
                physics: const BouncingScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. What trainer they want
                    _FilterSectionTitle(title: 'WHAT TRAINER DO YOU WANT?', sf: sf),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _specialtyOptions.map((spec) {
                        final isSelected = _specializations.contains(spec);
                        return FilterChip(
                          label: Text(spec),
                          selected: isSelected,
                          selectedColor: kDark,
                          backgroundColor: const Color(0xFFF7F7F7),
                          labelStyle: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: (12.0 * sf).clamp(11.0, 13.5),
                            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                            color: isSelected ? Colors.white : kDark,
                          ),
                          checkmarkColor: kLime,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(color: isSelected ? kLime : const Color(0xFFEEEEEE)),
                          ),
                          onSelected: (selected) {
                            HapticFeedback.selectionClick();
                            setState(() {
                              if (selected) {
                                _specializations.add(spec);
                              } else {
                                _specializations.remove(spec);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 22),

                    // 2. Trainer Gender
                    _FilterSectionTitle(title: 'TRAINER GENDER', sf: sf),
                    const SizedBox(height: 10),
                    Row(
                      children: _genderOptions.map((g) {
                        final isSelected = _gender == g;
                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: InkWell(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() => _gender = g);
                              },
                              borderRadius: BorderRadius.circular(12),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                padding: const EdgeInsets.symmetric(vertical: 11),
                                decoration: BoxDecoration(
                                  color: isSelected ? kDark : const Color(0xFFF7F7F7),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isSelected ? kLime : const Color(0xFFEEEEEE),
                                    width: isSelected ? 1.5 : 1.0,
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    g,
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: (12.0 * sf).clamp(11.0, 13.5),
                                      fontWeight: FontWeight.w700,
                                      color: isSelected ? kLime : kDark,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 22),

                    // 3. Preferred Day
                    _FilterSectionTitle(title: 'WHICH DAY?', sf: sf),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _dayOptions.map((entry) {
                        final dow = entry.$1;
                        final label = entry.$2;
                        final isSelected = _dayOfWeek == dow;
                        return ChoiceChip(
                          label: Text(label),
                          selected: isSelected,
                          selectedColor: kDark,
                          backgroundColor: const Color(0xFFF7F7F7),
                          labelStyle: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: (12.0 * sf).clamp(11.0, 13.5),
                            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                            color: isSelected ? Colors.white : kDark,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(color: isSelected ? kLime : const Color(0xFFEEEEEE)),
                          ),
                          onSelected: (_) {
                            HapticFeedback.selectionClick();
                            setState(() => _dayOfWeek = dow);
                          },
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 22),

                    // 4. Preferred Time
                    _FilterSectionTitle(title: 'WHAT TIME?', sf: sf),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _timeSlotOptions.map((entry) {
                        final value = entry.$1;
                        final label = entry.$2;
                        final isSelected = _timeSlot == value && _exactHour == null;
                        return ChoiceChip(
                          label: Text(label),
                          selected: isSelected,
                          selectedColor: kDark,
                          backgroundColor: const Color(0xFFF7F7F7),
                          labelStyle: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: (12.0 * sf).clamp(11.0, 13.5),
                            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                            color: isSelected ? Colors.white : kDark,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(color: isSelected ? kLime : const Color(0xFFEEEEEE)),
                          ),
                          onSelected: (_) {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _timeSlot = value;
                              _exactHour = null;
                            });
                          },
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 18),

                    // 5. Exact 1-Hour Slot (live match with trainer's working hours)
                    _FilterSectionTitle(title: 'OR PICK EXACT HOUR (E.G. 7 PM – 8 PM)', sf: sf),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _exactHourOptions.map((h24) {
                        final isSelected = _exactHour == h24;
                        return ChoiceChip(
                          label: Text(_formatHourRange(h24)),
                          selected: isSelected,
                          selectedColor: kDark,
                          backgroundColor: const Color(0xFFF7F7F7),
                          labelStyle: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: (11.5 * sf).clamp(10.5, 13.0),
                            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                            color: isSelected ? kLime : kDark,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(color: isSelected ? kLime : const Color(0xFFEEEEEE)),
                          ),
                          onSelected: (_) {
                            HapticFeedback.selectionClick();
                            setState(() {
                              if (isSelected) {
                                _exactHour = null;
                              } else {
                                _exactHour = h24;
                                _timeSlot = 'All';
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),

            // Bottom Apply Action
            Container(
              padding: const EdgeInsets.all(18),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFEEEEEE))),
              ),
              child: AppPrimaryButton(
                label: 'Apply Filters',
                onTap: _apply,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterSectionTitle extends StatelessWidget {
  final String title;
  final double sf;

  const _FilterSectionTitle({required this.title, required this.sf});

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: TextStyle(
        fontFamily: 'Outfit',
        fontSize: (11.0 * sf).clamp(10.0, 12.5),
        fontWeight: FontWeight.w600,
        color: const Color(0xFF888888),
        letterSpacing: 0.8,
      ),
    );
  }
}
