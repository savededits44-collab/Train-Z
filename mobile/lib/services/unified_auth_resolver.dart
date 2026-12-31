import '../shared/models/client_profile_model.dart';
import '../shared/models/trainer_profile_model.dart';
import '../shared/models/user_model.dart';

enum UnifiedAuthNextStep {
  pickRole,
  clientProfileSetup,
  clientLocationSetup,
  clientHome,
  trainerOnboarding,
  trainerPendingApproval,
  trainerApprovedDashboard,
  trainerRejected,
  suspended,
  adminBlocked,
}

class UnifiedAuthResolution {
  final UnifiedAuthNextStep step;
  final UserModel? userModel;
  final ClientProfileModel? clientProfile;
  final TrainerProfileModel? trainerProfile;

  const UnifiedAuthResolution({
    required this.step,
    this.userModel,
    this.clientProfile,
    this.trainerProfile,
  });

  bool get isExistingCompleteUser => switch (step) {
    UnifiedAuthNextStep.clientHome ||
    UnifiedAuthNextStep.clientLocationSetup ||
    UnifiedAuthNextStep.trainerApprovedDashboard ||
    UnifiedAuthNextStep.trainerPendingApproval ||
    UnifiedAuthNextStep.trainerRejected =>
      true,
    _ => false,
  };
}

UnifiedAuthNextStep _resolveTrainerStep(TrainerProfileModel? trainerProfile) {
  if (trainerProfile == null) {
    return UnifiedAuthNextStep.trainerOnboarding;
  }
  switch (trainerProfile.verificationStatus) {
    case TrainerVerificationStatus.suspended:
      return UnifiedAuthNextStep.suspended;
    case TrainerVerificationStatus.rejected:
      return UnifiedAuthNextStep.trainerRejected;
    case TrainerVerificationStatus.approved:
      return UnifiedAuthNextStep.trainerApprovedDashboard;
    case TrainerVerificationStatus.draft:
      final missingSchedule =
          trainerProfile.workingDays.isEmpty ||
          (trainerProfile.workingHours ?? '').trim().isEmpty;
      return missingSchedule
          ? UnifiedAuthNextStep.trainerOnboarding
          : UnifiedAuthNextStep.trainerPendingApproval;
    case TrainerVerificationStatus.pending:
    case TrainerVerificationStatus.changesRequested:
      return UnifiedAuthNextStep.trainerPendingApproval;
  }
}

bool _hasSubstantialClientData(ClientProfileModel? profile) {
  if (profile == null) return false;
  return (profile.age != null && profile.age! >= 12) ||
      (profile.preferredWorkoutTime ?? '').trim().isNotEmpty;
}

/// Properly classifies a signed-in Google user as OLD (route straight into the app)
/// or NEW/incomplete (ask only missing role or onboarding details).
UnifiedAuthResolution resolveUnifiedAuthResolution({
  required UserModel? userModel,
  required ClientProfileModel? clientProfile,
  required TrainerProfileModel? trainerProfile,
  bool hasSavedClientAddress = false,
}) {
  if (userModel != null &&
      (userModel.status == UserStatus.suspended ||
          userModel.status == UserStatus.deleted)) {
    return UnifiedAuthResolution(
      step: UnifiedAuthNextStep.suspended,
      userModel: userModel,
      clientProfile: clientProfile,
      trainerProfile: trainerProfile,
    );
  }

  if (userModel?.role == UserRole.admin) {
    return UnifiedAuthResolution(
      step: UnifiedAuthNextStep.adminBlocked,
      userModel: userModel,
      clientProfile: clientProfile,
      trainerProfile: trainerProfile,
    );
  }

  // Fallback inference when users/{uid} is missing or role was left null
  UserRole? resolvedRole = userModel?.role;
  if (resolvedRole == null) {
    if (trainerProfile != null) {
      resolvedRole = UserRole.trainer;
    } else if (_hasSubstantialClientData(clientProfile)) {
      resolvedRole = UserRole.client;
    }
  }

  if (resolvedRole == UserRole.trainer) {
    return UnifiedAuthResolution(
      step: _resolveTrainerStep(trainerProfile),
      userModel: userModel,
      clientProfile: clientProfile,
      trainerProfile: trainerProfile,
    );
  }

  if (resolvedRole == UserRole.client) {
    final hasAllDetails = ClientProfileModel.hasRequiredDetails(
      user: userModel,
      profile: clientProfile,
    );
    if (!hasAllDetails) {
      return UnifiedAuthResolution(
        step: UnifiedAuthNextStep.clientProfileSetup,
        userModel: userModel,
        clientProfile: clientProfile,
        trainerProfile: trainerProfile,
      );
    }
    return UnifiedAuthResolution(
      step: hasSavedClientAddress
          ? UnifiedAuthNextStep.clientHome
          : UnifiedAuthNextStep.clientLocationSetup,
      userModel: userModel,
      clientProfile: clientProfile,
      trainerProfile: trainerProfile,
    );
  }

  return UnifiedAuthResolution(
    step: UnifiedAuthNextStep.pickRole,
    userModel: userModel,
    clientProfile: clientProfile,
    trainerProfile: trainerProfile,
  );
}
