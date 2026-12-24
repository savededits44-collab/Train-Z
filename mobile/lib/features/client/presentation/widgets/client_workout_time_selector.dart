import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../widgets/app_widgets.dart';

class WorkoutTimeSlot {
  final String label;
  final String range;
  final String value;
  final IconData icon;

  const WorkoutTimeSlot({
    required this.label,
    required this.range,
    required this.value,
    required this.icon,
  });
}

/// Reusable Preferred Workout Time selector for TRAIN Z Clients.
/// Lets athletes choose a preset time slot or pick an exact time via [showTimePicker].
class ClientWorkoutTimeSelector extends StatelessWidget {
  final String? selectedTime;
  final ValueChanged<String> onTimeSelected;
  final String label;

  const ClientWorkoutTimeSelector({
    super.key,
    required this.selectedTime,
    required this.onTimeSelected,
    this.label = 'Preferred Workout Time *',
  });

  static const List<WorkoutTimeSlot> presetSlots = [
    WorkoutTimeSlot(
      label: 'Morning',
      range: '6 AM - 10 AM',
      value: 'Morning (6 AM - 10 AM)',
      icon: Iconsax.sun_1,
    ),
    WorkoutTimeSlot(
      label: 'Midday',
      range: '10 AM - 2 PM',
      value: 'Midday (10 AM - 2 PM)',
      icon: Iconsax.sun,
    ),
    WorkoutTimeSlot(
      label: 'Afternoon',
      range: '2 PM - 6 PM',
      value: 'Afternoon (2 PM - 6 PM)',
      icon: Iconsax.cloud_sunny,
    ),
    WorkoutTimeSlot(
      label: 'Evening',
      range: '6 PM - 10 PM',
      value: 'Evening (6 PM - 10 PM)',
      icon: Iconsax.moon,
    ),
  ];

  static bool isPresetValue(String? value) {
    if (value == null) return false;
    return presetSlots.any((slot) => slot.value == value);
  }

  static String formatTimeOfDay(TimeOfDay time) {
    final hour = time.hourOfPeriod == 0 ? 12 : time.hourOfPeriod;
    final minute = time.minute.toString().padLeft(2, '0');
    final period = time.period == DayPeriod.am ? 'AM' : 'PM';
    return '$hour:$minute $period';
  }

  static TimeOfDay? _tryParseTimeOfDay(String? value) {
    if (value == null) return null;
    final match = RegExp(r'^(\d{1,2}):(\d{2})\s*(AM|PM)$', caseSensitive: false)
        .firstMatch(value.trim());
    if (match == null) return null;
    final rawHour = int.tryParse(match.group(1)!);
    final minute = int.tryParse(match.group(2)!);
    final period = match.group(3)!.toUpperCase();
    if (rawHour == null || minute == null || rawHour < 1 || rawHour > 12 || minute > 59) {
      return null;
    }
    int hour = rawHour % 12;
    if (period == 'PM') hour += 12;
    return TimeOfDay(hour: hour, minute: minute);
  }

  Future<void> _pickExactTime(BuildContext context) async {
    HapticFeedback.selectionClick();
    final initial = _tryParseTimeOfDay(selectedTime) ??
        const TimeOfDay(hour: 7, minute: 0);

    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      helpText: 'SELECT PREFERRED WORKOUT TIME',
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

    if (picked != null) {
      HapticFeedback.selectionClick();
      onTimeSelected(formatTimeOfDay(picked));
    }
  }

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final trimmed = selectedTime?.trim();
    final hasCustomTime =
        trimmed != null && trimmed.isNotEmpty && !isPresetValue(trimmed);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: (12.5 * sf).clamp(11.0, 14.0),
            fontWeight: FontWeight.w600,
            color: kDark,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Helps us match you with trainers available at your preferred hour.',
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: (11.0 * sf).clamp(10.0, 12.5),
            color: kGrey,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _TimeSlotCard(
                slot: presetSlots[0],
                isSelected: trimmed == presetSlots[0].value,
                sf: sf,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onTimeSelected(presetSlots[0].value);
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _TimeSlotCard(
                slot: presetSlots[1],
                isSelected: trimmed == presetSlots[1].value,
                sf: sf,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onTimeSelected(presetSlots[1].value);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _TimeSlotCard(
                slot: presetSlots[2],
                isSelected: trimmed == presetSlots[2].value,
                sf: sf,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onTimeSelected(presetSlots[2].value);
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _TimeSlotCard(
                slot: presetSlots[3],
                isSelected: trimmed == presetSlots[3].value,
                sf: sf,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onTimeSelected(presetSlots[3].value);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        InkWell(
          onTap: () => _pickExactTime(context),
          borderRadius: BorderRadius.circular(13),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: hasCustomTime ? kDark : kField,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: hasCustomTime ? kLime : kBorder,
                width: hasCustomTime ? 1.8 : 1.0,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Iconsax.clock,
                  size: 18,
                  color: hasCustomTime ? kLime : kDark,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    hasCustomTime
                        ? 'Exact Time: $trimmed'
                        : 'Or pick an exact workout time',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: (12.5 * sf).clamp(11.0, 14.0),
                      fontWeight: hasCustomTime ? FontWeight.w600 : FontWeight.w500,
                      color: hasCustomTime ? Colors.white : kDark,
                    ),
                  ),
                ),
                Text(
                  hasCustomTime ? 'Change' : 'Select',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (11.5 * sf).clamp(10.5, 13.0),
                    fontWeight: FontWeight.w700,
                    color: hasCustomTime ? kLime : kGrey,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _TimeSlotCard extends StatelessWidget {
  final WorkoutTimeSlot slot;
  final bool isSelected;
  final double sf;
  final VoidCallback onTap;

  const _TimeSlotCard({
    required this.slot,
    required this.isSelected,
    required this.sf,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(13),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? kDark : kField,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: isSelected ? kLime : kBorder,
            width: isSelected ? 1.8 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              slot.icon,
              size: 18,
              color: isSelected ? kLime : kDark,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    slot.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: (12.5 * sf).clamp(11.0, 14.0),
                      fontWeight: FontWeight.w600,
                      color: isSelected ? Colors.white : kDark,
                    ),
                  ),
                  Text(
                    slot.range,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: (10.5 * sf).clamp(9.5, 11.5),
                      color: isSelected ? const Color(0xFFCCCCCC) : kGrey,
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
}
