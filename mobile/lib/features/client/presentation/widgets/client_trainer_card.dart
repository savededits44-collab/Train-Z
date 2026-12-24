import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../shared/models/trainer_profile_model.dart';
import '../../../../shared/models/user_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';
import '../../../../widgets/book_session_sheet.dart';
import '../screens/trainer_detail_screen.dart';

/// Professional card displaying an approved personal trainer.
class ClientTrainerCard extends StatelessWidget {
  final TrainerDisplayModel trainer;
  final Gender clientGender;
  final String? clientId;
  final VoidCallback? onBooked;

  const ClientTrainerCard({
    super.key,
    required this.trainer,
    required this.clientGender,
    this.clientId,
    this.onBooked,
  });

  void _openDetail(BuildContext context) {
    HapticFeedback.lightImpact();
    Navigator.push(
      context,
      appleRoute(
        TrainerDetailScreen(
          trainer: trainer,
          clientGender: clientGender,
          clientId: clientId ?? '',
          onBooked: onBooked,
        ),
      ),
    );
  }

  void _openBookingSheet(BuildContext context) async {
    HapticFeedback.lightImpact();
    final booked = await BookSessionSheet.show(
      context,
      trainerName: trainer.displayName,
      gymName: trainer.gymName,
      trainerId: trainer.uid,
      clientGender: clientGender,
      trainerGender: trainer.gender,
    );

    if (booked == true) {
      onBooked?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final expYears = trainer.experienceYears % 1 == 0
        ? trainer.experienceYears.toInt().toString()
        : trainer.experienceYears.toStringAsFixed(1);
    final metaLine = trainer.experienceYears > 0
        ? '${trainer.primarySpecialty} · $expYears+ yrs'
        : trainer.primarySpecialty;

    return ApplePressScale(
      scaleDown: 0.975,
      pressedOpacity: 0.95,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFECECEC)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: () => _openDetail(context),
          borderRadius: BorderRadius.circular(18),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── Top Row: Avatar, Name / Specialty / Location & Clean Rating ──
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Stack(
                      children: [
                        CircleAvatar(
                          radius: (26.0 * sf).clamp(23.0, 29.0),
                          backgroundColor: kDark,
                          backgroundImage: (trainer.photoUrl != null &&
                                  trainer.photoUrl!.isNotEmpty)
                              ? NetworkImage(trainer.photoUrl!)
                              : null,
                          child: (trainer.photoUrl == null ||
                                  trainer.photoUrl!.isEmpty)
                              ? Text(
                                  trainer.displayName.isNotEmpty
                                      ? trainer.displayName[0].toUpperCase()
                                      : 'T',
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: (18.0 * sf).clamp(16.0, 21.0),
                                    fontWeight: FontWeight.w600,
                                    color: kLime,
                                  ),
                                )
                              : null,
                        ),
                        Positioned(
                          right: -1,
                          bottom: -1,
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.verified_rounded,
                              size: 14,
                              color: Color(0xFF16A34A),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  trainer.displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: (15.5 * sf).clamp(14.5, 17.5),
                                    fontWeight: FontWeight.w600,
                                    color: kDark,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.star_rounded,
                                    size: 15,
                                    color: Color(0xFFF59E0B),
                                  ),
                                  const SizedBox(width: 2),
                                  Text(
                                    trainer.ratingText,
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: (12.5 * sf).clamp(11.5, 14.0),
                                      fontWeight: FontWeight.w600,
                                      color: kDark,
                                    ),
                                  ),
                                  if (trainer.totalReviews > 0) ...[
                                    const SizedBox(width: 2),
                                    Text(
                                      '(${trainer.totalReviews})',
                                      style: TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: (11.0 * sf).clamp(10.0, 12.0),
                                        color: kGrey,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            metaLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (12.5 * sf).clamp(11.5, 13.5),
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF555555),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              const Icon(
                                Iconsax.location,
                                size: 12,
                                color: Color(0xFF9CA3AF),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  trainer.displayLocation,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: (11.5 * sf).clamp(10.5, 12.5),
                                    color: kGrey,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Divider(height: 1, thickness: 1, color: Color(0xFFF3F4F6)),
                ),

                // ── Bottom Row: Clear Price & Single Book Action ──
                Row(
                  children: [
                    RichText(
                      text: TextSpan(
                        children: [
                          TextSpan(
                            text: '₹${trainer.hourlyRate}',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (16.0 * sf).clamp(14.5, 18.0),
                              fontWeight: FontWeight.w700,
                              color: kDark,
                            ),
                          ),
                          TextSpan(
                            text: ' / session',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (12.0 * sf).clamp(11.0, 13.0),
                              color: kGrey,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    if (trainer.hasAvailableSlots)
                      SizedBox(
                        height: 36,
                        child: ElevatedButton(
                          onPressed: () => _openBookingSheet(context),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: kLime,
                            foregroundColor: kDark,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: const Text(
                            'Book',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: kDark,
                            ),
                          ),
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          'Fully Booked',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }
}

