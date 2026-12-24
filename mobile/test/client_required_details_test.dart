import 'package:flutter_test/flutter_test.dart';
import 'package:trainuspro/shared/models/client_profile_model.dart';
import 'package:trainuspro/shared/models/user_model.dart';

void main() {
  group('ClientProfileModel required onboarding details', () {
    test('new Google client is missing age, gender, gym name, gym address, and workout time', () {
      const user = UserModel(
        uid: 'u1',
        email: 'athlete@gmail.com',
        displayName: 'Aarav Sharma',
        role: UserRole.client,
        isEmailVerified: true,
        isOnboarded: false,
      );
      const profile = ClientProfileModel(uid: 'u1');

      expect(
        ClientProfileModel.missingRequiredDetails(user: user, profile: profile),
        ['age', 'gender', 'gym name', 'gym address', 'workout time'],
      );
      expect(
        ClientProfileModel.hasRequiredDetails(user: user, profile: profile),
        isFalse,
      );
    });

    test('old onboarded client missing gym fields, age, or workout time is still flagged', () {
      const user = UserModel(
        uid: 'u2',
        email: 'old@gmail.com',
        displayName: 'Priya Patel',
        role: UserRole.client,
        gender: Gender.female,
        isEmailVerified: true,
        isOnboarded: true,
      );
      const profile = ClientProfileModel(
        uid: 'u2',
        privateAddress: 'Some old gym label',
      );

      expect(
        ClientProfileModel.missingRequiredDetails(user: user, profile: profile),
        ['age', 'gym name', 'gym address', 'workout time'],
      );
      expect(
        ClientProfileModel.hasRequiredDetails(user: user, profile: profile),
        isFalse,
      );
    });

    test('returning client with all 6 required details passes check', () {
      const user = UserModel(
        uid: 'u3',
        email: 'complete@gmail.com',
        displayName: 'Rohan Kulkarni',
        role: UserRole.client,
        gender: Gender.male,
        age: 26,
        isEmailVerified: true,
        isOnboarded: true,
      );
      const profile = ClientProfileModel(
        uid: 'u3',
        age: 26,
        gymName: "Gold's Gym Kalyani Nagar",
        gymAddress: 'Kalyani Nagar, Pune, Maharashtra 411006',
        preferredWorkoutTime: 'Morning (6 AM - 10 AM)',
      );

      expect(
        ClientProfileModel.missingRequiredDetails(user: user, profile: profile),
        isEmpty,
      );
      expect(
        ClientProfileModel.hasRequiredDetails(user: user, profile: profile),
        isTrue,
      );
    });

    test('age stored only on client_profiles satisfies check when workout time is present', () {
      const user = UserModel(
        uid: 'u4',
        email: 'u4@gmail.com',
        displayName: 'Meera Joshi',
        role: UserRole.client,
        gender: Gender.female,
        isEmailVerified: true,
        isOnboarded: true,
      );
      const profile = ClientProfileModel(
        uid: 'u4',
        age: 29,
        gymName: 'Cult Fit Baner',
        gymAddress: 'Baner Road, Pune',
        preferredWorkoutTime: '6:30 AM',
      );

      expect(
        ClientProfileModel.hasRequiredDetails(user: user, profile: profile),
        isTrue,
      );
    });

    test('blank whitespace gym/workout time fields and out-of-range age fail check', () {
      const user = UserModel(
        uid: 'u5',
        email: 'u5@gmail.com',
        displayName: 'A',
        role: UserRole.client,
        gender: Gender.male,
        age: 8,
      );
      const profile = ClientProfileModel(
        uid: 'u5',
        gymName: '   ',
        gymAddress: '\n',
        preferredWorkoutTime: '   ',
      );

      expect(
        ClientProfileModel.missingRequiredDetails(user: user, profile: profile),
        ['name', 'age', 'gym name', 'gym address', 'workout time'],
      );
    });

    test('fromMap parses numeric/string age and workout time and omits nulls in toMap', () {
      final userFromString = UserModel.fromMap(
        {'email': 'a@b.com', 'age': '24'},
        uid: 'u6',
      );
      expect(userFromString.age, 24);

      const userWithoutAge = UserModel(uid: 'u7', email: 'c@d.com');
      expect(userWithoutAge.toMap().containsKey('age'), isFalse);

      final profileFromMap = ClientProfileModel.fromMap(
        {
          'age': 28,
          'gymName': '  Nitro Gym  ',
          'gymAddress': '   ',
          'preferredWorkoutTime': '  Evening (6 PM - 10 PM)  ',
        },
        uid: 'u8',
      );
      expect(profileFromMap.age, 28);
      expect(profileFromMap.gymName, 'Nitro Gym');
      expect(profileFromMap.gymAddress, isNull);
      expect(profileFromMap.preferredWorkoutTime, 'Evening (6 PM - 10 PM)');

      const emptyProfile = ClientProfileModel(uid: 'u9');
      final map = emptyProfile.toMap();
      expect(map.containsKey('age'), isFalse);
      expect(map.containsKey('gymName'), isFalse);
      expect(map.containsKey('gymAddress'), isFalse);
      expect(map.containsKey('preferredWorkoutTime'), isFalse);
    });

    test('computeAgeFromDob accounts for birthday not yet occurred this year', () {
      final now = DateTime(2026, 12, 20);
      expect(
        ClientProfileModel.computeAgeFromDob(DateTime(2000, 12, 19), now: now),
        26,
      );
      expect(
        ClientProfileModel.computeAgeFromDob(DateTime(2000, 12, 21), now: now),
        25,
      );
      expect(
        ClientProfileModel.computeAgeFromDob(DateTime(2020, 1, 1), now: now),
        isNull,
      );
    });
  });
}
