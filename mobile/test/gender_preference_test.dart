import 'package:flutter_test/flutter_test.dart';
import 'package:trainuspro/shared/models/trainer_profile_model.dart';
import 'package:trainuspro/shared/models/user_model.dart';

void main() {
  group('Step 2 gender rule (TrainsGenderPreference)', () {
    test('MEN trainer accepts only male clients', () {
      final trainer = TrainerProfileModel(
        uid: 't1',
        gender: Gender.female,
        trainsGenderPreference: TrainsGenderPreference.men,
      );
      expect(trainer.acceptsClientGender(Gender.male), isTrue);
      expect(trainer.acceptsClientGender(Gender.female), isFalse);
    });

    test('WOMEN trainer accepts only female clients', () {
      final trainer = TrainerProfileModel(
        uid: 't2',
        gender: Gender.male,
        trainsGenderPreference: TrainsGenderPreference.women,
      );
      expect(trainer.acceptsClientGender(Gender.female), isTrue);
      expect(trainer.acceptsClientGender(Gender.male), isFalse);
    });

    test('ANYONE trainer accepts both male and female clients', () {
      final trainer = TrainerProfileModel(
        uid: 't3',
        gender: Gender.male,
        trainsGenderPreference: TrainsGenderPreference.anyone,
      );
      expect(trainer.acceptsClientGender(Gender.male), isTrue);
      expect(trainer.acceptsClientGender(Gender.female), isTrue);
    });

    test('legacy trainer with no preference stays same-gender only', () {
      final legacyMale = TrainerProfileModel(
        uid: 't4',
        gender: Gender.male,
      );
      expect(legacyMale.acceptsClientGender(Gender.male), isTrue);
      expect(legacyMale.acceptsClientGender(Gender.female), isFalse);

      final legacyFemale = TrainerProfileModel(
        uid: 't5',
        gender: Gender.female,
      );
      expect(legacyFemale.acceptsClientGender(Gender.female), isTrue);
      expect(legacyFemale.acceptsClientGender(Gender.male), isFalse);

      final unknownLegacy = TrainerProfileModel(uid: 't6');
      expect(unknownLegacy.acceptsClientGender(Gender.male), isFalse);
    });

    test('fromMap and toMap round-trip trainsGenderPreference cleanly', () {
      final original = TrainerProfileModel(
        uid: 't7',
        gender: Gender.female,
        trainsGenderPreference: TrainsGenderPreference.anyone,
      );
      final map = original.toMap();
      expect(map['trainsGenderPreference'], 'ANYONE');

      final parsed = TrainerProfileModel.fromMap(map, uid: 't7');
      expect(parsed.trainsGenderPreference, TrainsGenderPreference.anyone);

      final legacy = TrainerProfileModel.fromMap({'gender': 'MALE'}, uid: 't8');
      expect(legacy.trainsGenderPreference, isNull);
    });
  });
}
