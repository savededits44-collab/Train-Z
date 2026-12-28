export type PaymentStatus = 'Completed' | 'Pending' | 'Failed' | 'Refunded';

export type PaymentMethod = 
  | 'Credit Card' 
  | 'Debit Card' 
  | 'UPI' 
  | 'Bank Transfer' 
  | 'Apple Pay' 
  | 'PayPal' 
  | 'Cash'
  | 'Stripe';

export type TransactionType = 
  | 'Membership' 
  | 'Trainer Payout' 
  | 'Session Fee' 
  | 'Nutrition & Diet' 
  | 'Gym Gear'
  | 'Personal Training'
  | 'Merchandise'
  | 'Equipment'
  | 'Facility / Utilities'
  | 'Other';

export interface AdminUser {
  id: string;
  username?: string;
  name: string;
  email: string;
  role: 'superadmin' | 'SuperAdmin';
  avatar: string;
  lastLogin: string;
}

export type TrainerStatus =
  | 'Active'
  | 'Pending Approval'
  | 'Changes Requested'
  | 'Rejected'
  | 'Suspended'
  | 'On Leave'
  | 'Inactive';

export interface AdminAuditLog {
  id: string;
  adminUid: string;
  action: string;
  targetType: string;
  targetId: string;
  previousStatus: string;
  newStatus: string;
  reason?: string | null;
  createdAt?: string;
}

export interface Trainer {
  id: string;
  name: string;
  email: string;
  phone: string;
  specialization: string;
  specialties?: string[];
  bio: string;
  experience?: string;
  experienceYears?: number;
  certifications?: string[];
  rating: number;
  totalReviews?: number;
  activeClientsCount: number;
  commissionRate: number; // percentage, e.g. 70
  monthlyEarnings: number;
  pendingPayout: number;
  status: TrainerStatus;
  verificationStatus?: string;
  hasPendingChanges?: boolean;
  submissionVersion?: number;
  avatar: string;
  joinedDate: string;
  appliedDate?: string;
  approvedAt?: string;
  rejectionReason?: string;
  changesRequestedNotes?: string;
  suspensionReason?: string;
  createdAt?: string;
  updatedAt?: string;
  createdAtMs?: number;
  submittedAtMs?: number;
  updatedAtMs?: number;
  joinedTimeLabel?: string;
  // Synced from Flutter TrainerProfileModel & UserModel
  category?: string; // TRAINER | ADVANCED_TRAINER | PROFESSIONAL_TRAINER
  gender?: string; // MALE | FEMALE
  trainsGenderPreference?: string; // MEN | WOMEN | ANYONE
  dateOfBirth?: string;
  hourlyRate?: number;
  languages?: string[];
  clientTypes?: string[];
  trainingGoals?: string[];
  trainingMethods?: string[];
  trainingApproach?: string;
  professionalExperience?: string;
  trainsAtHome?: boolean;
  trainsAtGym?: boolean;
  otherTrainingLocations?: string[];
  serviceAreas?: string[];
  workingDays?: string[];
  workingHours?: string;
  primaryGymName?: string;
  primaryGymAddress?: string;
  activeLocationName?: string;
  activeLocationAddress?: string;
  travelRadiusKm?: number;
  profileCompletionScore?: number;
  isProfileCompleted?: boolean;
  submittedAt?: string;
  isActive?: boolean;
  cityId?: string;
}

export interface Client {
  id: string;
  name: string;
  email: string;
  phone: string;
  avatar: string;
  assignedTrainerId: string;
  assignedTrainerName: string;
  planId: string;
  planName: string;
  planAmount: number;
  billingCycle: 'Monthly' | 'Quarterly' | 'Yearly';
  status: 'Active' | 'Pending Payment' | 'Expired';
  startDate: string;
  renewDate: string;
  fitnessGoal: string;
  currentWeight: number; // kg
  targetWeight: number; // kg
  // Synced from Flutter ClientProfileModel & UserModel
  age?: number;
  gender?: string; // MALE | FEMALE
  dateOfBirth?: string;
  gymName?: string;
  gymAddress?: string;
  preferredWorkoutTime?: string;
  fitnessGoals?: string[];
  fitnessLevel?: string;
  preferredTrainingTypes?: string[];
  fitnessInterests?: string[];
  preferredCityId?: string;
  preferredTrainingLocation?: string;
  privateAddress?: string;
  emergencyContact?: string;
  activePackageId?: string;
  favoriteTrainerIds?: string[];
  isOnboarded?: boolean;
  isEmailVerified?: boolean;
  createdAt?: string;
  updatedAt?: string;
  createdAtMs?: number;
  updatedAtMs?: number;
  joinedTimeLabel?: string;
}

export interface MembershipPlan {
  id: string;
  name: string;
  price: number;
  billingCycle: 'Monthly' | 'Quarterly' | 'Yearly';
  description: string;
  features: string[];
  activeClientsCount: number;
  status: 'Active' | 'Archived';
  isPopular?: boolean;
}

export interface Transaction {
  id: string;
  invoiceNumber: string;
  date: string;
  amount: number;
  type: TransactionType;
  category: 'inflow' | 'outflow';
  status: PaymentStatus;
  clientId?: string;
  clientName?: string;
  trainerId?: string;
  trainerName?: string;
  paymentMethod: PaymentMethod;
  description: string;
  notes?: string;
}

export type BookingStatus = 'Active' | 'Closed' | 'Cancelled';

export interface Booking {
  id: string;
  clientId?: string;
  clientName: string;
  clientAvatar?: string;
  clientEmail?: string;
  trainerId?: string;
  trainerName: string;
  trainerAvatar?: string;
  planId?: string;
  planName?: string;
  planPrice?: number;
  sessionType: string;
  date: string;
  startTime?: string;
  endTime?: string;
  time: string;
  status: BookingStatus;
  duration: string;
  location?: string;
  amount?: number;
  notes?: string;
  createdAt?: string;
  updatedAt?: string;
  createdAtMs?: number;
  updatedAtMs?: number;
  createdTimeLabel?: string;
  rawStatus?: string;
  paymentStatus?: string;
  sessionsCount?: number;
  validityDays?: number;
  clientPhone?: string;
  fitnessGoal?: string;
}
