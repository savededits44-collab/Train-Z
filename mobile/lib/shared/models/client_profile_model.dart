import 'package:cloud_firestore/cloud_firestore.dart';
import 'user_model.dart';

class ClientProfileModel {
  final String uid;
  final int? age;
  final String? gymName;
  final String? gymAddress;
  final String? preferredWorkoutTime; // e.g. 'Morning (6 AM - 10 AM)' or '6:30 AM'
  final List<String> fitnessGoals;
  final String? fitnessLevel; // Beginner, Intermediate, Advanced
  final List<String> preferredTrainingTypes; // Strength, HIIT, Calisthenics, Yoga, Boxing
  final List<String> fitnessInterests; // Core Strength, Posture, Nutrition, Recovery
  final DateTime? dateOfBirth;
  final String? preferredCityId;
  final String? preferredTrainingLocation; // Commercial Gym, Partner Fitness Center
  final String? privateAddress; // Kept private, preferred gym name / area
  final String? activePackageId;
  final String? emergencyContact;
  final List<String> favoriteTrainerIds;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const ClientProfileModel({
    required this.uid,
    this.age,
    this.gymName,
    this.gymAddress,
    this.preferredWorkoutTime,
    this.fitnessGoals = const [],
    this.fitnessLevel,
    this.preferredTrainingTypes = const [],
    this.fitnessInterests = const [],
    this.dateOfBirth,
    this.preferredCityId,
    this.preferredTrainingLocation,
    this.privateAddress,
    this.activePackageId,
    this.emergencyContact,
    this.favoriteTrainerIds = const [],
    this.createdAt,
    this.updatedAt,
  });

  /// Computes age in whole years from [dateOfBirth].
  static int? computeAgeFromDob(DateTime? dob, {DateTime? now}) {
    if (dob == null) return null;
    final today = now ?? DateTime.now();
    int years = today.year - dob.year;
    if (today.month < dob.month ||
        (today.month == dob.month && today.day < dob.day)) {
      years--;
    }
    return (years >= 12 && years <= 100) ? years : null;
  }

  /// Lists which of the 6 required client onboarding fields are missing:
  /// name, age, gender, gym name, gym address, and workout time.
  static List<String> missingRequiredDetails({
    required UserModel? user,
    required ClientProfileModel? profile,
  }) {
    final missing = <String>[];
    if (user == null || (user.displayName ?? '').trim().length < 2) {
      missing.add('name');
    }
    final resolvedAge = user?.age ?? profile?.age;
    if (resolvedAge == null || resolvedAge < 12 || resolvedAge > 100) {
      missing.add('age');
    }
    if (user?.gender == null) {
      missing.add('gender');
    }
    if ((profile?.gymName ?? '').trim().isEmpty) {
      missing.add('gym name');
    }
    if ((profile?.gymAddress ?? '').trim().isEmpty) {
      missing.add('gym address');
    }
    if ((profile?.preferredWorkoutTime ?? '').trim().isEmpty) {
      missing.add('workout time');
    }
    return missing;
  }

  /// Returns true only when name, age, gender, gym name, gym address, and workout time are all stored.
  static bool hasRequiredDetails({
    required UserModel? user,
    required ClientProfileModel? profile,
  }) =>
      missingRequiredDetails(user: user, profile: profile).isEmpty;

  /// Computes profile completion score (0 to 100%)
  int calculateCompletion({
    required bool hasName,
    required bool hasPhone,
    required bool hasPhoto,
    required bool hasGender,
  }) {
    int score = 0;
    if (hasName) score += 15;
    if (hasPhone) score += 15;
    if (hasGender) score += 10;
    if (hasPhoto) score += 15;
    if (dateOfBirth != null) score += 10;
    if (fitnessGoals.isNotEmpty && fitnessLevel != null) score += 15;
    if (preferredTrainingTypes.isNotEmpty) score += 10;
    if (preferredCityId != null && preferredCityId!.isNotEmpty) score += 10;
    return score.clamp(0, 100);
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      if (age != null) 'age': age,
      if (gymName != null) 'gymName': gymName,
      if (gymAddress != null) 'gymAddress': gymAddress,
      if (preferredWorkoutTime != null) 'preferredWorkoutTime': preferredWorkoutTime,
      'fitnessGoals': fitnessGoals,
      'fitnessLevel': fitnessLevel,
      'preferredTrainingTypes': preferredTrainingTypes,
      'fitnessInterests': fitnessInterests,
      'dateOfBirth': dateOfBirth != null ? Timestamp.fromDate(dateOfBirth!) : null,
      'preferredCityId': preferredCityId,
      'preferredTrainingLocation': preferredTrainingLocation,
      'privateAddress': privateAddress,
      'activePackageId': activePackageId,
      'emergencyContact': emergencyContact,
      'favoriteTrainerIds': favoriteTrainerIds,
      'createdAt': createdAt != null ? Timestamp.fromDate(createdAt!) : FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  factory ClientProfileModel.fromMap(Map<String, dynamic> map, {required String uid}) {
    DateTime? parseTimestamp(dynamic val) {
      if (val is Timestamp) return val.toDate();
      if (val is String) return DateTime.tryParse(val);
      return null;
    }

    int? parseAge(dynamic val) {
      if (val is num) {
        final v = val.toInt();
        return v > 0 ? v : null;
      }
      if (val is String) {
        final v = int.tryParse(val.trim());
        return (v != null && v > 0) ? v : null;
      }
      return null;
    }

    String? parseNonEmpty(dynamic val) {
      if (val == null) return null;
      final str = val.toString().trim();
      return str.isEmpty ? null : str;
    }

    return ClientProfileModel(
      uid: uid,
      age: parseAge(map['age']),
      gymName: parseNonEmpty(map['gymName']),
      gymAddress: parseNonEmpty(map['gymAddress']),
      preferredWorkoutTime: parseNonEmpty(map['preferredWorkoutTime']),
      fitnessGoals: (map['fitnessGoals'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      fitnessLevel: map['fitnessLevel'] as String?,
      preferredTrainingTypes: (map['preferredTrainingTypes'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      fitnessInterests: (map['fitnessInterests'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      dateOfBirth: parseTimestamp(map['dateOfBirth']),
      preferredCityId: map['preferredCityId'] as String?,
      preferredTrainingLocation: map['preferredTrainingLocation'] as String?,
      privateAddress: map['privateAddress'] as String?,
      activePackageId: map['activePackageId'] as String?,
      emergencyContact: map['emergencyContact'] as String?,
      favoriteTrainerIds: (map['favoriteTrainerIds'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      createdAt: parseTimestamp(map['createdAt']),
      updatedAt: parseTimestamp(map['updatedAt']),
    );
  }

  factory ClientProfileModel.fromDocument(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return ClientProfileModel.fromMap(data, uid: doc.id);
  }

  bool isFavorite(String trainerId) => favoriteTrainerIds.contains(trainerId);

  ClientProfileModel copyWith({
    int? age,
    String? gymName,
    String? gymAddress,
    String? preferredWorkoutTime,
    List<String>? fitnessGoals,
    String? fitnessLevel,
    List<String>? preferredTrainingTypes,
    List<String>? fitnessInterests,
    DateTime? dateOfBirth,
    String? preferredCityId,
    String? preferredTrainingLocation,
    String? privateAddress,
    String? activePackageId,
    String? emergencyContact,
    List<String>? favoriteTrainerIds,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ClientProfileModel(
      uid: uid,
      age: age ?? this.age,
      gymName: gymName ?? this.gymName,
      gymAddress: gymAddress ?? this.gymAddress,
      preferredWorkoutTime: preferredWorkoutTime ?? this.preferredWorkoutTime,
      fitnessGoals: fitnessGoals ?? this.fitnessGoals,
      fitnessLevel: fitnessLevel ?? this.fitnessLevel,
      preferredTrainingTypes: preferredTrainingTypes ?? this.preferredTrainingTypes,
      fitnessInterests: fitnessInterests ?? this.fitnessInterests,
      dateOfBirth: dateOfBirth ?? this.dateOfBirth,
      preferredCityId: preferredCityId ?? this.preferredCityId,
      preferredTrainingLocation: preferredTrainingLocation ?? this.preferredTrainingLocation,
      privateAddress: privateAddress ?? this.privateAddress,
      activePackageId: activePackageId ?? this.activePackageId,
      emergencyContact: emergencyContact ?? this.emergencyContact,
      favoriteTrainerIds: favoriteTrainerIds ?? this.favoriteTrainerIds,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
