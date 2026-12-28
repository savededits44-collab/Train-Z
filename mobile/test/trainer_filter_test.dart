import 'package:flutter_test/flutter_test.dart';
import 'package:trainuspro/features/client/presentation/widgets/trainer_filter_sheet.dart';
import 'package:trainuspro/shared/models/trainer_profile_model.dart';
import 'package:trainuspro/shared/models/user_model.dart';

TrainerDisplayModel _makeTrainer({
  Gender gender = Gender.male,
  Map<int, List<({int startMin, int endMin})>>? weeklySchedule,
}) {
  return TrainerDisplayModel(
    profile: TrainerProfileModel(uid: 'tr-1', verificationStatus: TrainerVerificationStatus.approved),
    uid: 'tr-1',
    displayName: 'Coach Test',
    gender: gender,
    specialties: const ['Hypertrophy & Strength'],
    experienceYears: 4,
    ratingAvg: 4.8,
    totalReviews: 12,
    hourlyRate: 800,
    weeklySchedule: weeklySchedule,
  );
}

void main() {
  group('TrainerFilterState & TrainerDisplayModel availability filters', () {
    test('default baseline schedule matches Mon-Sat Morning & Evening, Sunday off', () {
      final trainer = _makeTrainer();
      expect(trainer.isAvailableOn(dayOfWeek: 1, timePeriod: 'Morning'), isTrue);
      expect(trainer.isAvailableOn(dayOfWeek: 6, timePeriod: 'Evening'), isTrue);
      expect(trainer.isAvailableOn(dayOfWeek: 2, timePeriod: 'Afternoon'), isFalse);
      expect(trainer.isAvailableOn(dayOfWeek: 7, timePeriod: 'All'), isFalse);
    });

    test('custom weekly schedule filters accurately by day and time period', () {
      final trainer = _makeTrainer(
        weeklySchedule: {
          2: [(startMin: 13 * 60, endMin: 15 * 60)], // Tuesday 1-3 PM (Afternoon)
          7: [(startMin: 7 * 60, endMin: 10 * 60)], // Sunday 7-10 AM (Morning)
        },
      );
      expect(trainer.isAvailableOn(dayOfWeek: 2, timePeriod: 'Afternoon'), isTrue);
      expect(trainer.isAvailableOn(dayOfWeek: 2, timePeriod: 'Morning'), isFalse);
      expect(trainer.isAvailableOn(dayOfWeek: 7, timePeriod: 'Morning'), isTrue);
      expect(trainer.isAvailableOn(dayOfWeek: 1, timePeriod: 'All'), isFalse);
    });

    test('TrainerFilterState tracks active count and copyWith resets dayOfWeek to null', () {
      const state = TrainerFilterState(
        gender: 'Male',
        dayOfWeek: 3,
        timeSlot: 'Evening',
      );
      expect(state.hasActiveFilters, isTrue);
      expect(state.activeFilterCount, 3);

      final clearedDay = state.copyWith(dayOfWeek: null);
      expect(clearedDay.dayOfWeek, isNull);
      expect(clearedDay.gender, 'Male');
      expect(clearedDay.timeSlot, 'Evening');
      expect(clearedDay.activeFilterCount, 2);
    });

    test('live profile workingHours & workingDays immediately re-filter exactHour (7-8 PM example)', () {
      final eveningTrainer = TrainerDisplayModel(
        profile: const TrainerProfileModel(
          uid: 'tr-live',
          verificationStatus: TrainerVerificationStatus.approved,
          workingDays: ['MON', 'WED', 'FRI'],
          workingHours: '7:00 PM - 8:00 PM',
        ),
        uid: 'tr-live',
        displayName: 'Coach Live',
        gender: Gender.male,
        specialties: const ['Strength'],
        experienceYears: 3,
        ratingAvg: 4.9,
        totalReviews: 10,
        hourlyRate: 700,
      );

      expect(eveningTrainer.isAvailableOn(dayOfWeek: 1, exactHour: 19), isTrue);
      expect(eveningTrainer.isAvailableOn(dayOfWeek: 1, exactHour: 6), isFalse);
      expect(eveningTrainer.isAvailableOn(dayOfWeek: 2, exactHour: 19), isFalse);

      // Trainer updates time to 6:00 AM - 8:00 AM
      final updatedTrainer = eveningTrainer.copyWith(
        profile: eveningTrainer.profile.copyWith(
          workingDays: ['MON', 'TUE'],
          workingHours: '6:00 AM - 8:00 AM',
        ),
      );
      expect(updatedTrainer.isAvailableOn(dayOfWeek: 1, exactHour: 19), isFalse);
      expect(updatedTrainer.isAvailableOn(dayOfWeek: 2, exactHour: 6), isTrue);
    });
  });
}
