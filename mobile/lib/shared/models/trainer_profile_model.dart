import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'trainer_certificate_model.dart';
import 'user_model.dart';

/// Accurate Haversine distance on Earth between two coordinate pairs in kilometers.
double calculateHaversineDistanceKm(double lat1, double lon1, double lat2, double lon2) {
  const earthRadiusKm = 6371.0;
  final dLat = (lat2 - lat1) * (math.pi / 180.0);
  final dLon = (lon2 - lon1) * (math.pi / 180.0);

  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * (math.pi / 180.0)) *
          math.cos(lat2 * (math.pi / 180.0)) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  return earthRadiusKm * c;
}

enum TrainerVerificationStatus {
  draft,
  pending, // maps both PENDING_REVIEW and legacy PENDING
  approved,
  rejected,
  changesRequested,
  suspended;

  String toFirestore() {
    switch (this) {
      case TrainerVerificationStatus.draft:
        return 'DRAFT';
      case TrainerVerificationStatus.pending:
        return 'PENDING_REVIEW';
      case TrainerVerificationStatus.approved:
        return 'APPROVED';
      case TrainerVerificationStatus.rejected:
        return 'REJECTED';
      case TrainerVerificationStatus.changesRequested:
        return 'CHANGES_REQUESTED';
      case TrainerVerificationStatus.suspended:
        return 'SUSPENDED';
    }
  }

  static TrainerVerificationStatus fromFirestore(dynamic val) {
    if (val == null) return TrainerVerificationStatus.pending;
    final str = val.toString().trim().toUpperCase();
    if (str == 'PENDING_REVIEW' || str == 'PENDING') {
      return TrainerVerificationStatus.pending;
    }
    if (str == 'CHANGES_REQUESTED') {
      return TrainerVerificationStatus.changesRequested;
    }
    for (final s in TrainerVerificationStatus.values) {
      if (s.toFirestore() == str) return s;
    }
    return TrainerVerificationStatus.pending;
  }
}

enum TrainsGenderPreference {
  men,
  women,
  anyone;

  String toFirestore() {
    switch (this) {
      case TrainsGenderPreference.men:
        return 'MEN';
      case TrainsGenderPreference.women:
        return 'WOMEN';
      case TrainsGenderPreference.anyone:
        return 'ANYONE';
    }
  }

  String get displayName {
    switch (this) {
      case TrainsGenderPreference.men:
        return 'Men';
      case TrainsGenderPreference.women:
        return 'Women';
      case TrainsGenderPreference.anyone:
        return 'Anyone';
    }
  }

  static TrainsGenderPreference? fromFirestore(dynamic val) {
    if (val == null) return null;
    final str = val.toString().trim().toUpperCase();
    if (str == 'MEN' || str == 'MALE' || str == 'MEN_ONLY') {
      return TrainsGenderPreference.men;
    }
    if (str == 'WOMEN' || str == 'FEMALE' || str == 'WOMEN_ONLY') {
      return TrainsGenderPreference.women;
    }
    if (str == 'ANYONE' || str == 'ALL' || str == 'ANY' || str == 'BOTH') {
      return TrainsGenderPreference.anyone;
    }
    return null;
  }

  bool acceptsClient(Gender clientGender) {
    switch (this) {
      case TrainsGenderPreference.anyone:
        return true;
      case TrainsGenderPreference.men:
        return clientGender == Gender.male;
      case TrainsGenderPreference.women:
        return clientGender == Gender.female;
    }
  }
}

enum TrainerCategory {
  trainer,
  advancedTrainer,
  professionalTrainer;

  String toFirestore() {
    switch (this) {
      case TrainerCategory.trainer:
        return 'TRAINER';
      case TrainerCategory.advancedTrainer:
        return 'ADVANCED_TRAINER';
      case TrainerCategory.professionalTrainer:
        return 'PROFESSIONAL_TRAINER';
    }
  }

  static TrainerCategory fromFirestore(dynamic val) {
    if (val == null) return TrainerCategory.trainer;
    final str = val.toString().trim().toUpperCase();
    if (str == 'ADVANCED_TRAINER' || str == 'ADVANCED') {
      return TrainerCategory.advancedTrainer;
    }
    if (str == 'PROFESSIONAL_TRAINER' || str == 'PROFESSIONAL') {
      return TrainerCategory.professionalTrainer;
    }
    return TrainerCategory.trainer;
  }

  String get displayName {
    switch (this) {
      case TrainerCategory.trainer:
        return 'Trainer';
      case TrainerCategory.advancedTrainer:
        return 'Advanced Trainer';
      case TrainerCategory.professionalTrainer:
        return 'Professional Trainer';
    }
  }

  String get requirementText {
    switch (this) {
      case TrainerCategory.trainer:
        return 'No certificate or minimum experience required. Standard platform packages apply.';
      case TrainerCategory.advancedTrainer:
        return 'Must have relevant professional trainer qualifications & at least 3.5 years of experience.';
      case TrainerCategory.professionalTrainer:
        return 'Coming Soon.';
    }
  }

  String get packageRuleText {
    switch (this) {
      case TrainerCategory.trainer:
        return 'Uses standard TRAIN Z platform packages.';
      case TrainerCategory.advancedTrainer:
        return 'Can create custom training plans and set independent session rates. Each custom plan requires Admin approval.';
      case TrainerCategory.professionalTrainer:
        return 'Coming Soon.';
    }
  }

  bool get isAvailableAtLaunch => this != TrainerCategory.professionalTrainer;
}

class TrainerProfileCompletion {
  final int score;
  final List<String> missingFields;
  final bool isComplete;

  const TrainerProfileCompletion({
    required this.score,
    required this.missingFields,
    required this.isComplete,
  });
}

class TrainerProfileModel {
  final String uid;
  final String? fullName;
  final String? phoneNumber;
  final Gender? gender;
  /// Step 2 Gender Rule: whom this trainer chooses to train (MEN, WOMEN, ANYONE).
  /// Null means a legacy trainer who stays same-gender only until they change it.
  final TrainsGenderPreference? trainsGenderPreference;
  final String? bio;
  final List<String> specialties;
  final double experienceYears;
  final String? cityId;
  final int hourlyRate; // in INR
  final TrainerCategory category;
  final TrainerVerificationStatus verificationStatus;
  final List<String> verificationDocuments;
  final List<String> certificationDocuments;
  final String? adminReviewNotes;
  final DateTime? approvedAt;
  final String? approvedBy; // Admin UID
  final bool isActive;
  final double ratingAvg;
  final int totalReviews;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  // Profile fields
  final String? photoUrl;
  final String? dateOfBirth; // ISO string "YYYY-MM-DD", stored in users collection too
  final List<String> languages;
  final List<String> clientTypes;
  final List<String> trainingGoals;
  final List<String> trainingMethods;
  final String? trainingApproach;
  final String? professionalExperience;

  // Training service fields
  final bool trainsAtHome;
  final bool trainsAtGym;
  final List<String> otherTrainingLocations;
  final List<String> serviceAreas; // dynamic, NO hardcoded cities
  final List<String> workingDays; // e.g. ["MON","TUE","WED"]
  final String? workingHours; // e.g. "6:00 AM - 9:00 PM"

  // Primary Location (Default working commercial gym)
  final String? primaryGymName;
  final String? primaryGymAddress;
  final double? primaryGymLat;
  final double? primaryGymLng;

  // Active Location (Updateable area when coaching elsewhere - separate from primary)
  final String? activeLocationName;
  final String? activeLocationAddress;
  final double? activeLat;
  final double? activeLng;
  final DateTime? activeLocationUpdatedAt;

  // Trainer-defined Travel Radius (in kilometers)
  final double travelRadiusKm;

  // Profile completion
  final int profileCompletionScore; // 0-100
  final bool isProfileCompleted;
  final DateTime? submittedAt;

  // Client-facing verified qualifications (sanitized metadata, zero file URLs)
  final List<VerifiedQualification> verifiedQualifications;

  const TrainerProfileModel({
    required this.uid,
    this.fullName,
    this.phoneNumber,
    this.gender,
    this.trainsGenderPreference,
    this.bio,
    this.specialties = const [],
    this.experienceYears = 0.0,
    this.cityId,
    this.hourlyRate = 500,
    this.category = TrainerCategory.trainer,
    this.verificationStatus = TrainerVerificationStatus.pending,
    this.verificationDocuments = const [],
    this.certificationDocuments = const [],
    this.adminReviewNotes,
    this.approvedAt,
    this.approvedBy,
    this.isActive = true,
    this.ratingAvg = 5.0,
    this.totalReviews = 0,
    this.createdAt,
    this.updatedAt,
    // Profile fields
    this.photoUrl,
    this.dateOfBirth,
    this.languages = const [],
    this.clientTypes = const [],
    this.trainingGoals = const [],
    this.trainingMethods = const [],
    this.trainingApproach,
    this.professionalExperience,
    this.trainsAtHome = false,
    this.trainsAtGym = false,
    this.otherTrainingLocations = const [],
    this.serviceAreas = const [],
    this.workingDays = const [],
    this.workingHours,
    this.primaryGymName,
    this.primaryGymAddress,
    this.primaryGymLat,
    this.primaryGymLng,
    this.activeLocationName,
    this.activeLocationAddress,
    this.activeLat,
    this.activeLng,
    this.activeLocationUpdatedAt,
    this.travelRadiusKm = 15.0,
    this.profileCompletionScore = 0,
    this.isProfileCompleted = false,
    this.submittedAt,
    this.verifiedQualifications = const [],
  });

  bool get isDraft => verificationStatus == TrainerVerificationStatus.draft;
  bool get isApproved => verificationStatus == TrainerVerificationStatus.approved;
  bool get isPending => verificationStatus == TrainerVerificationStatus.pending;
  bool get isRejected => verificationStatus == TrainerVerificationStatus.rejected;
  bool get isChangesRequested =>
      verificationStatus == TrainerVerificationStatus.changesRequested;
  bool get isSuspended => verificationStatus == TrainerVerificationStatus.suspended;
  bool get isAdvancedTrainer => category == TrainerCategory.advancedTrainer;
  bool get isStandardTrainer => category == TrainerCategory.trainer;
  bool get canBeBooked => isApproved && isActive;
  int get experienceYearsInt => experienceYears.floor();

  /// Step 2 Gender Rule: returns true if this trainer accepts [clientGender].
  /// Legacy trainers with no explicit [trainsGenderPreference] stay same-gender only.
  bool acceptsClientGender(
    Gender clientGender, {
    Gender? fallbackTrainerGender,
  }) {
    final pref = trainsGenderPreference;
    if (pref != null) {
      return pref.acceptsClient(clientGender);
    }
    final effectiveGender = fallbackTrainerGender ?? gender;
    if (effectiveGender == null) return false;
    return effectiveGender == clientGender;
  }

  /// Effective latitude for travel calculation (active location preferred, falls back to primary)
  double? get effectiveLat => activeLat ?? primaryGymLat;

  /// Effective longitude for travel calculation (active location preferred, falls back to primary)
  double? get effectiveLng => activeLng ?? primaryGymLng;

  /// Human-readable active location name
  String get effectiveLocationName =>
      activeLocationName ?? primaryGymName ?? (serviceAreas.isNotEmpty ? serviceAreas.first : 'Commercial Partner Gym');

  /// Human-readable active location address
  String get effectiveLocationAddress =>
      activeLocationAddress ?? primaryGymAddress ?? '';

  /// Whether trainer has valid geographic coordinates
  bool get hasValidCoordinates =>
      effectiveLat != null &&
      effectiveLng != null &&
      effectiveLat != 0.0 &&
      effectiveLng != 0.0 &&
      effectiveLat!.abs() <= 90.0 &&
      effectiveLng!.abs() <= 180.0;

  /// Parses [workingHours] (e.g. "6:00 AM - 9:00 PM" or "06:00-11:00, 16:00-20:00")
  /// into one or more minute ranges since midnight.
  List<({int startMin, int endMin})> get workingHoursRanges {
    final raw = workingHours?.trim();
    if (raw == null || raw.isEmpty) return const [];
    final ranges = <({int startMin, int endMin})>[];
    for (final segment in raw.split(',')) {
      final parts = segment.trim().split('-');
      if (parts.length != 2) continue;
      final startMin = _parseTimeStrToMinutes(parts[0].trim());
      final endMin = _parseTimeStrToMinutes(parts[1].trim());
      if (startMin != null && endMin != null && endMin > startMin) {
        ranges.add((startMin: startMin, endMin: endMin));
      }
    }
    return ranges;
  }

  /// Convenience single-range getter when a single window is configured.
  ({int startMin, int endMin})? get workingHoursRange {
    final ranges = workingHoursRanges;
    if (ranges.isEmpty) return null;
    return (
      startMin: ranges.first.startMin,
      endMin: ranges.last.endMin,
    );
  }

  /// Returns true if a slot's [start]–[end] (e.g. "07:00 AM" to "08:00 AM") fits inside any window of [workingHoursRanges].
  bool isSlotWithinWorkingHours(String start, [String? end]) {
    final ranges = workingHoursRanges;
    if (ranges.isEmpty) return true;
    final s = _parseTimeStrToMinutes(start);
    if (s == null) return true;
    final e = end != null ? _parseTimeStrToMinutes(end) : null;
    return ranges.any((r) {
      if (e != null) {
        return s >= r.startMin && e <= r.endMin;
      }
      return s >= r.startMin && s < r.endMin;
    });
  }

  static int? _parseTimeStrToMinutes(String raw) {
    final clean = raw.trim().toUpperCase();
    final match = RegExp(r'^(\d{1,2})(?::(\d{2}))?\s*(AM|PM)?$').firstMatch(clean);
    if (match == null) return null;
    var hour = int.tryParse(match.group(1)!);
    final minute = int.tryParse(match.group(2) ?? '0') ?? 0;
    final period = match.group(3);
    if (hour == null) return null;
    if (period == 'PM' && hour < 12) hour += 12;
    if (period == 'AM' && hour == 12) hour = 0;
    return hour * 60 + minute;
  }

  /// Accurate Haversine distance from trainer's active location to a target gym (in km)
  double? calculateDistanceToGym(double gymLat, double gymLng) {
    if (!hasValidCoordinates) return null;
    return calculateHaversineDistanceKm(effectiveLat!, effectiveLng!, gymLat, gymLng);
  }

  /// Alias for calculateDistanceToGym
  double? calculateDistanceToGymKm(double gymLat, double gymLng) => calculateDistanceToGym(gymLat, gymLng);

  /// Whether the trainer has an active location overriding primary gym
  bool get hasActiveLocationOverride => activeLat != null && activeLng != null;

  /// Returns a new instance with updated active coaching location
  TrainerProfileModel updateActiveLocation({
    required String locationName,
    required String locationAddress,
    required double lat,
    required double lng,
  }) {
    return copyWith(
      activeLocationName: locationName,
      activeLocationAddress: locationAddress,
      activeLat: lat,
      activeLng: lng,
      activeLocationUpdatedAt: DateTime.now(),
    );
  }

  /// Clears active location override, reverting to primary gym
  TrainerProfileModel clearActiveLocation() {
    return TrainerProfileModel(
      uid: uid,
      fullName: fullName,
      phoneNumber: phoneNumber,
      gender: gender,
      bio: bio,
      specialties: specialties,
      experienceYears: experienceYears,
      cityId: cityId,
      hourlyRate: hourlyRate,
      category: category,
      verificationStatus: verificationStatus,
      verificationDocuments: verificationDocuments,
      certificationDocuments: certificationDocuments,
      adminReviewNotes: adminReviewNotes,
      approvedAt: approvedAt,
      approvedBy: approvedBy,
      isActive: isActive,
      ratingAvg: ratingAvg,
      totalReviews: totalReviews,
      createdAt: createdAt,
      updatedAt: DateTime.now(),
      photoUrl: photoUrl,
      dateOfBirth: dateOfBirth,
      languages: languages,
      clientTypes: clientTypes,
      trainingGoals: trainingGoals,
      trainingMethods: trainingMethods,
      trainingApproach: trainingApproach,
      professionalExperience: professionalExperience,
      trainsAtHome: trainsAtHome,
      trainsAtGym: trainsAtGym,
      otherTrainingLocations: otherTrainingLocations,
      serviceAreas: serviceAreas,
      workingDays: workingDays,
      workingHours: workingHours,
      primaryGymName: primaryGymName,
      primaryGymAddress: primaryGymAddress,
      primaryGymLat: primaryGymLat,
      primaryGymLng: primaryGymLng,
      activeLocationName: null,
      activeLocationAddress: null,
      activeLat: null,
      activeLng: null,
      activeLocationUpdatedAt: null,
      travelRadiusKm: travelRadiusKm,
      profileCompletionScore: profileCompletionScore,
      isProfileCompleted: isProfileCompleted,
      submittedAt: submittedAt,
      verifiedQualifications: verifiedQualifications,
    );
  }

  /// Evaluates whether a target commercial gym is within this trainer's travel radius
  bool isGymWithinTravelRadius(double gymLat, double gymLng) {
    if (!hasValidCoordinates) {
      return true; // Safe fallback when coordinates are unmapped
    }
    final dist = calculateDistanceToGym(gymLat, gymLng);
    if (dist == null) return true;
    return dist <= travelRadiusKm;
  }

  /// Calculates profile completion (0 to 100%) and returns missing required fields.
  TrainerProfileCompletion calculateCompletion({
    String? name,
    String? phone,
    Gender? genderValue,
  }) {
    int score = 0;
    final missing = <String>[];

    // 1. Personal Profile Information (40%)
    final hasPhoto = photoUrl != null && photoUrl!.trim().isNotEmpty;
    if (hasPhoto) {
      score += 10;
    } else {
      missing.add('Profile Photo');
    }

    final effectiveName = name ?? fullName;
    final hasName = effectiveName != null && effectiveName.trim().isNotEmpty;
    if (hasName) {
      score += 10;
    } else {
      missing.add('Full Name');
    }

    final effectivePhone = phone ?? phoneNumber;
    final hasPhone = effectivePhone != null && effectivePhone.trim().isNotEmpty;
    if (hasPhone) {
      score += 5;
    } else {
      missing.add('Phone Number');
    }

    final hasDob = dateOfBirth != null && dateOfBirth!.trim().isNotEmpty;
    if (hasDob) {
      score += 5;
    } else {
      missing.add('Date of Birth');
    }

    final effectiveGender = genderValue ?? gender;
    final hasGender = effectiveGender != null;
    if (hasGender) {
      score += 5;
    } else {
      missing.add('Gender');
    }

    final hasBio = bio != null && bio!.trim().length >= 20;
    if (hasBio) {
      score += 5;
    } else {
      missing.add('Professional Biography (min. 20 chars)');
    }

    // 2. Professional Information (35%)
    final minExp = isAdvancedTrainer ? 3.5 : 0.0;
    final hasExp = experienceYears >= minExp && (experienceYears > 0 || isStandardTrainer);
    if (hasExp) {
      score += 10;
    } else {
      missing.add(isAdvancedTrainer ? 'Experience (min. 3.5 years for Advanced)' : 'Total Years of Experience');
    }

    final hasSpecs = specialties.isNotEmpty;
    if (hasSpecs) {
      score += 5;
    } else {
      missing.add('Training Specialisations');
    }

    final hasClients = clientTypes.isNotEmpty;
    if (hasClients) {
      score += 4;
    } else {
      missing.add('Types of Clients');
    }

    final hasGoals = trainingGoals.isNotEmpty;
    if (hasGoals) {
      score += 4;
    } else {
      missing.add('Fitness Goals');
    }

    final hasMethods = trainingMethods.isNotEmpty;
    if (hasMethods) {
      score += 4;
    } else {
      missing.add('Training Methods');
    }

    final hasLangs = languages.isNotEmpty;
    if (hasLangs) {
      score += 4;
    } else {
      missing.add('Languages Spoken');
    }

    final hasApproach = trainingApproach != null && trainingApproach!.trim().length >= 10;
    if (hasApproach) {
      score += 4;
    } else {
      missing.add('Training Approach Description');
    }

    // 3. Training Services (25%) - Exclusive Commercial Gym Affiliation Standard
    final hasLocationType = trainsAtGym || otherTrainingLocations.isNotEmpty;
    if (hasLocationType) {
      score += 8;
    } else {
      missing.add('Commercial Gym Training Affiliation');
    }

    final hasAreas = serviceAreas.isNotEmpty;
    if (hasAreas) {
      score += 9;
    } else {
      missing.add('Service Areas (min. 1 area)');
    }

    final hasSchedule = workingDays.isNotEmpty && (workingHours != null && workingHours!.trim().isNotEmpty);
    if (hasSchedule) {
      score += 8;
    } else {
      missing.add('Working Schedule (Days & Hours)');
    }

    final finalScore = score.clamp(0, 100);
    return TrainerProfileCompletion(
      score: finalScore,
      missingFields: missing,
      isComplete: missing.isEmpty && finalScore == 100,
    );
  }

  TrainerProfileModel copyWith({
    String? uid,
    String? fullName,
    String? phoneNumber,
    Gender? gender,
    TrainsGenderPreference? trainsGenderPreference,
    String? bio,
    List<String>? specialties,
    double? experienceYears,
    String? cityId,
    int? hourlyRate,
    TrainerCategory? category,
    TrainerVerificationStatus? verificationStatus,
    List<String>? verificationDocuments,
    List<String>? certificationDocuments,
    String? adminReviewNotes,
    DateTime? approvedAt,
    String? approvedBy,
    bool? isActive,
    double? ratingAvg,
    int? totalReviews,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? photoUrl,
    String? dateOfBirth,
    List<String>? languages,
    List<String>? clientTypes,
    List<String>? trainingGoals,
    List<String>? trainingMethods,
    String? trainingApproach,
    String? professionalExperience,
    bool? trainsAtHome,
    bool? trainsAtGym,
    List<String>? otherTrainingLocations,
    List<String>? serviceAreas,
    List<String>? workingDays,
    String? workingHours,
    String? primaryGymName,
    String? primaryGymAddress,
    double? primaryGymLat,
    double? primaryGymLng,
    String? activeLocationName,
    String? activeLocationAddress,
    double? activeLat,
    double? activeLng,
    DateTime? activeLocationUpdatedAt,
    double? travelRadiusKm,
    int? profileCompletionScore,
    bool? isProfileCompleted,
    DateTime? submittedAt,
    List<VerifiedQualification>? verifiedQualifications,
  }) {
    return TrainerProfileModel(
      uid: uid ?? this.uid,
      fullName: fullName ?? this.fullName,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      gender: gender ?? this.gender,
      trainsGenderPreference:
          trainsGenderPreference ?? this.trainsGenderPreference,
      bio: bio ?? this.bio,
      specialties: specialties ?? this.specialties,
      experienceYears: experienceYears ?? this.experienceYears,
      cityId: cityId ?? this.cityId,
      hourlyRate: hourlyRate ?? this.hourlyRate,
      category: category ?? this.category,
      verificationStatus: verificationStatus ?? this.verificationStatus,
      verificationDocuments: verificationDocuments ?? this.verificationDocuments,
      certificationDocuments: certificationDocuments ?? this.certificationDocuments,
      adminReviewNotes: adminReviewNotes ?? this.adminReviewNotes,
      approvedAt: approvedAt ?? this.approvedAt,
      approvedBy: approvedBy ?? this.approvedBy,
      isActive: isActive ?? this.isActive,
      ratingAvg: ratingAvg ?? this.ratingAvg,
      totalReviews: totalReviews ?? this.totalReviews,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      photoUrl: photoUrl ?? this.photoUrl,
      dateOfBirth: dateOfBirth ?? this.dateOfBirth,
      languages: languages ?? this.languages,
      clientTypes: clientTypes ?? this.clientTypes,
      trainingGoals: trainingGoals ?? this.trainingGoals,
      trainingMethods: trainingMethods ?? this.trainingMethods,
      trainingApproach: trainingApproach ?? this.trainingApproach,
      professionalExperience: professionalExperience ?? this.professionalExperience,
      trainsAtHome: trainsAtHome ?? this.trainsAtHome,
      trainsAtGym: trainsAtGym ?? this.trainsAtGym,
      otherTrainingLocations: otherTrainingLocations ?? this.otherTrainingLocations,
      serviceAreas: serviceAreas ?? this.serviceAreas,
      workingDays: workingDays ?? this.workingDays,
      workingHours: workingHours ?? this.workingHours,
      primaryGymName: primaryGymName ?? this.primaryGymName,
      primaryGymAddress: primaryGymAddress ?? this.primaryGymAddress,
      primaryGymLat: primaryGymLat ?? this.primaryGymLat,
      primaryGymLng: primaryGymLng ?? this.primaryGymLng,
      activeLocationName: activeLocationName ?? this.activeLocationName,
      activeLocationAddress: activeLocationAddress ?? this.activeLocationAddress,
      activeLat: activeLat ?? this.activeLat,
      activeLng: activeLng ?? this.activeLng,
      activeLocationUpdatedAt: activeLocationUpdatedAt ?? this.activeLocationUpdatedAt,
      travelRadiusKm: travelRadiusKm ?? this.travelRadiusKm,
      profileCompletionScore: profileCompletionScore ?? this.profileCompletionScore,
      isProfileCompleted: isProfileCompleted ?? this.isProfileCompleted,
      submittedAt: submittedAt ?? this.submittedAt,
      verifiedQualifications: verifiedQualifications ?? this.verifiedQualifications,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      if (fullName != null) 'fullName': fullName,
      if (phoneNumber != null) 'phoneNumber': phoneNumber,
      if (gender != null) 'gender': gender!.toFirestore(),
      if (trainsGenderPreference != null)
        'trainsGenderPreference': trainsGenderPreference!.toFirestore(),
      'bio': bio,
      'specialties': specialties,
      'experienceYears': experienceYears,
      'cityId': cityId,
      'hourlyRate': hourlyRate,
      'category': category.toFirestore(),
      'verificationStatus': verificationStatus.toFirestore(),
      'verificationDocuments': verificationDocuments,
      'certificationDocuments': certificationDocuments,
      'adminReviewNotes': adminReviewNotes,
      'approvedAt': approvedAt != null ? Timestamp.fromDate(approvedAt!) : null,
      'approvedBy': approvedBy,
      'isActive': isActive,
      'ratingAvg': ratingAvg,
      'totalReviews': totalReviews,
      'photoUrl': photoUrl,
      'dateOfBirth': dateOfBirth,
      'languages': languages,
      'clientTypes': clientTypes,
      'trainingGoals': trainingGoals,
      'trainingMethods': trainingMethods,
      'trainingApproach': trainingApproach,
      'professionalExperience': professionalExperience,
      'trainsAtHome': trainsAtHome,
      'trainsAtGym': trainsAtGym,
      'otherTrainingLocations': otherTrainingLocations,
      'serviceAreas': serviceAreas,
      'workingDays': workingDays,
      'workingHours': workingHours,
      'primaryGymName': primaryGymName,
      'primaryGymAddress': primaryGymAddress,
      'primaryGymLat': primaryGymLat,
      'primaryGymLng': primaryGymLng,
      'activeLocationName': activeLocationName,
      'activeLocationAddress': activeLocationAddress,
      'activeLat': activeLat,
      'activeLng': activeLng,
      'activeLocationUpdatedAt': activeLocationUpdatedAt != null ? Timestamp.fromDate(activeLocationUpdatedAt!) : null,
      'travelRadiusKm': travelRadiusKm,
      'profileCompletionScore': profileCompletionScore,
      'isProfileCompleted': isProfileCompleted,
      'submittedAt': submittedAt != null ? Timestamp.fromDate(submittedAt!) : null,
      if (verifiedQualifications.isNotEmpty)
        'verifiedQualifications': verifiedQualifications.map((q) => q.toMap()).toList(),
      'createdAt': createdAt != null ? Timestamp.fromDate(createdAt!) : FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  factory TrainerProfileModel.fromMap(Map<String, dynamic> map, {required String uid}) {
    DateTime? parseTimestamp(dynamic val) {
      if (val is Timestamp) return val.toDate();
      if (val is String) return DateTime.tryParse(val);
      return null;
    }

    return TrainerProfileModel(
      uid: uid,
      fullName: (map['fullName'] as String?) ?? (map['displayName'] as String?),
      phoneNumber: map['phoneNumber'] as String?,
      gender: Gender.fromFirestore(map['gender']),
      trainsGenderPreference:
          TrainsGenderPreference.fromFirestore(map['trainsGenderPreference']),
      bio: map['bio'] as String?,
      specialties: (map['specialties'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      experienceYears: (map['experienceYears'] as num?)?.toDouble() ?? 0.0,
      cityId: map['cityId'] as String?,
      hourlyRate: (map['hourlyRate'] as num?)?.toInt() ?? 500,
      category: TrainerCategory.fromFirestore(map['category']),
      verificationStatus: TrainerVerificationStatus.fromFirestore(map['verificationStatus']),
      verificationDocuments: (map['verificationDocuments'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      certificationDocuments: (map['certificationDocuments'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      adminReviewNotes: map['adminReviewNotes'] as String?,
      approvedAt: parseTimestamp(map['approvedAt']),
      approvedBy: map['approvedBy'] as String?,
      isActive: map['isActive'] as bool? ?? true,
      ratingAvg: (map['ratingAvg'] as num?)?.toDouble() ?? 5.0,
      totalReviews: (map['totalReviews'] as num?)?.toInt() ?? 0,
      createdAt: parseTimestamp(map['createdAt']),
      updatedAt: parseTimestamp(map['updatedAt']),
      photoUrl: map['photoUrl'] as String?,
      dateOfBirth: map['dateOfBirth'] as String?,
      languages: (map['languages'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      clientTypes: (map['clientTypes'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      trainingGoals: (map['trainingGoals'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      trainingMethods: (map['trainingMethods'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      trainingApproach: map['trainingApproach'] as String?,
      professionalExperience: map['professionalExperience'] as String?,
      trainsAtHome: map['trainsAtHome'] as bool? ?? false,
      trainsAtGym: map['trainsAtGym'] as bool? ?? false,
      otherTrainingLocations: (map['otherTrainingLocations'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      serviceAreas: (map['serviceAreas'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      workingDays: (map['workingDays'] as List<dynamic>?)?.map((e) => e.toString()).toList() ?? [],
      workingHours: map['workingHours'] as String?,
      primaryGymName: map['primaryGymName'] as String?,
      primaryGymAddress: map['primaryGymAddress'] as String?,
      primaryGymLat: (map['primaryGymLat'] as num?)?.toDouble(),
      primaryGymLng: (map['primaryGymLng'] as num?)?.toDouble(),
      activeLocationName: map['activeLocationName'] as String?,
      activeLocationAddress: map['activeLocationAddress'] as String?,
      activeLat: (map['activeLat'] as num?)?.toDouble(),
      activeLng: (map['activeLng'] as num?)?.toDouble(),
      activeLocationUpdatedAt: parseTimestamp(map['activeLocationUpdatedAt']),
      travelRadiusKm: (map['travelRadiusKm'] as num?)?.toDouble() ?? 15.0,
      profileCompletionScore: (map['profileCompletionScore'] as num?)?.toInt() ?? 0,
      isProfileCompleted: map['isProfileCompleted'] as bool? ?? false,
      submittedAt: parseTimestamp(map['submittedAt']),
      verifiedQualifications: (map['verifiedQualifications'] as List<dynamic>?)
              ?.map((item) => VerifiedQualification.fromMap(Map<String, dynamic>.from(item as Map)))
              .toList() ??
          const [],
    );
  }

  factory TrainerProfileModel.fromDocument(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return TrainerProfileModel.fromMap(data, uid: doc.id);
  }
}

/// Aggregated display model for verified trainers rendered on Client Dashboard and Discovery screens
class TrainerDisplayModel {
  final TrainerProfileModel profile;
  final String uid;
  final String displayName;
  final String? photoUrl;
  final Gender gender;
  final String? email;
  final String? phoneNumber;
  final String? gymName;
  final List<String> specialties;
  final double experienceYears;
  final String? cityId;
  final String? serviceArea;
  final double ratingAvg;
  final int totalReviews;
  final int hourlyRate;
  final bool hasAvailableSlots;
  final List<String> trainingGoals;
  final List<String> certifications;
  final Map<int, List<({int startMin, int endMin})>>? weeklySchedule;

  const TrainerDisplayModel({
    required this.profile,
    required this.uid,
    required this.displayName,
    this.photoUrl,
    required this.gender,
    this.email,
    this.phoneNumber,
    this.gymName,
    required this.specialties,
    required this.experienceYears,
    this.cityId,
    this.serviceArea,
    required this.ratingAvg,
    required this.totalReviews,
    required this.hourlyRate,
    this.hasAvailableSlots = true,
    this.trainingGoals = const [],
    this.certifications = const [],
    this.weeklySchedule,
  });

  static const Map<String, int> _dayNameToNumber = {
    'MON': 1,
    'MONDAY': 1,
    'TUE': 2,
    'TUESDAY': 2,
    'WED': 3,
    'WEDNESDAY': 3,
    'THU': 4,
    'THURSDAY': 4,
    'FRI': 5,
    'FRIDAY': 5,
    'SAT': 6,
    'SATURDAY': 6,
    'SUN': 7,
    'SUNDAY': 7,
  };

  /// Checks whether this trainer is available on [dayOfWeek] (1=Mon..7=Sun),
  /// during [timePeriod] ('Morning', 'Afternoon', 'Evening', or 'All'),
  /// and/or for a specific 1-hour slot starting at [exactHour] (0-23, e.g. 19 = 7-8 PM).
  ///
  /// Uses live [profile.workingDays] & [profile.workingHoursRanges] first so any
  /// profile edit immediately re-filters clients; falls back to [weeklySchedule]
  /// or the platform baseline when unconfigured.
  bool isAvailableOn({
    int? dayOfWeek,
    String timePeriod = 'All',
    int? exactHour,
  }) {
    final periodRange = switch (timePeriod) {
      'Morning' => (start: 5 * 60, end: 12 * 60),
      'Afternoon' => (start: 12 * 60, end: 16 * 60),
      'Evening' => (start: 16 * 60, end: 22 * 60),
      _ => null,
    };

    if (dayOfWeek == null && periodRange == null && exactHour == null) {
      return true;
    }

    Map<int, List<({int startMin, int endMin})>>? liveProfileSchedule;
    if (profile.workingDays.isNotEmpty || profile.workingHoursRanges.isNotEmpty) {
      final days = profile.workingDays.isNotEmpty
          ? profile.workingDays
              .map((d) => _dayNameToNumber[d.trim().toUpperCase()])
              .whereType<int>()
              .toList()
          : [1, 2, 3, 4, 5, 6];
      final ranges = profile.workingHoursRanges.isNotEmpty
          ? profile.workingHoursRanges
          : const [(startMin: 360, endMin: 1260)];
      if (days.isNotEmpty) {
        liveProfileSchedule = {for (final d in days) d: ranges};
      }
    }

    final effectiveSchedule = liveProfileSchedule ??
        weeklySchedule ??
        const {
          1: [(startMin: 360, endMin: 660), (startMin: 960, endMin: 1200)],
          2: [(startMin: 360, endMin: 660), (startMin: 960, endMin: 1200)],
          3: [(startMin: 360, endMin: 660), (startMin: 960, endMin: 1200)],
          4: [(startMin: 360, endMin: 660), (startMin: 960, endMin: 1200)],
          5: [(startMin: 360, endMin: 660), (startMin: 960, endMin: 1200)],
          6: [(startMin: 360, endMin: 660), (startMin: 960, endMin: 1200)],
        };

    bool windowsMatch(List<({int startMin, int endMin})> windows) {
      if (windows.isEmpty) return false;
      final matchesPeriod = periodRange == null ||
          windows.any(
            (w) => w.startMin < periodRange.end && w.endMin > periodRange.start,
          );
      if (!matchesPeriod) return false;
      if (exactHour != null) {
        final slotStart = exactHour * 60;
        final slotEnd = (exactHour + 1) * 60;
        return windows.any((w) => w.startMin <= slotStart && w.endMin >= slotEnd);
      }
      return true;
    }

    if (dayOfWeek != null) {
      final windows = effectiveSchedule[dayOfWeek];
      if (windows == null) return false;
      return windowsMatch(windows);
    }

    return effectiveSchedule.values.any(windowsMatch);
  }

  String get experienceText =>
      '${experienceYears % 1 == 0 ? experienceYears.toInt() : experienceYears}+ ${experienceYears == 1 ? 'Year' : 'Years'} Exp';
  double get rating => ratingAvg;
  String get ratingText => ratingAvg.toStringAsFixed(1);
  String get primarySpecialty => specialties.isNotEmpty ? specialties.first : 'Personal Trainer';
  String get displayLocation => serviceArea ?? (gymName != null && gymName!.isNotEmpty ? gymName! : (cityId ?? 'All Cities'));
  String get availabilityText => hasAvailableSlots ? 'Slots Available' : 'Fully Booked';
  TrainerCategory get category => profile.category;
  TrainsGenderPreference? get trainsGenderPreference =>
      profile.trainsGenderPreference;
  bool acceptsClientGender(Gender clientGender) =>
      profile.acceptsClientGender(clientGender, fallbackTrainerGender: gender);
  List<VerifiedQualification> get verifiedQualifications => profile.verifiedQualifications;
  double? get effectiveLat => profile.effectiveLat;
  double? get effectiveLng => profile.effectiveLng;
  double get travelRadiusKm => profile.travelRadiusKm;
  String get effectiveLocationName => profile.effectiveLocationName;
  bool isGymWithinTravelRadius(double gymLat, double gymLng) => profile.isGymWithinTravelRadius(gymLat, gymLng);
  double? calculateDistanceToGym(double gymLat, double gymLng) => profile.calculateDistanceToGym(gymLat, gymLng);

  TrainerDisplayModel copyWith({
    TrainerProfileModel? profile,
    String? uid,
    String? displayName,
    String? photoUrl,
    Gender? gender,
    String? email,
    String? phoneNumber,
    String? gymName,
    List<String>? specialties,
    double? experienceYears,
    String? cityId,
    String? serviceArea,
    double? ratingAvg,
    int? totalReviews,
    int? hourlyRate,
    bool? hasAvailableSlots,
    List<String>? trainingGoals,
    List<String>? certifications,
  }) {
    return TrainerDisplayModel(
      profile: profile ?? this.profile,
      uid: uid ?? this.uid,
      displayName: displayName ?? this.displayName,
      photoUrl: photoUrl ?? this.photoUrl,
      gender: gender ?? this.gender,
      email: email ?? this.email,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      gymName: gymName ?? this.gymName,
      specialties: specialties ?? this.specialties,
      experienceYears: experienceYears ?? this.experienceYears,
      cityId: cityId ?? this.cityId,
      serviceArea: serviceArea ?? this.serviceArea,
      ratingAvg: ratingAvg ?? this.ratingAvg,
      totalReviews: totalReviews ?? this.totalReviews,
      hourlyRate: hourlyRate ?? this.hourlyRate,
      hasAvailableSlots: hasAvailableSlots ?? this.hasAvailableSlots,
      trainingGoals: trainingGoals ?? this.trainingGoals,
      certifications: certifications ?? this.certifications,
    );
  }
}

