import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../shared/models/trainer_profile_model.dart';
import '../../../../shared/models/user_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';
import '../../../../widgets/design_system.dart';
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

  String? _buildScheduleSummary() {
    final days = trainer.profile.workingDays;
    final hours = trainer.profile.workingHours?.trim() ?? '';
    if (days.isEmpty && hours.isEmpty) return null;
    final daysStr = days.isEmpty ? '' : days.join(', ');
    if (daysStr.isNotEmpty && hours.isNotEmpty) return '$daysStr · $hours';
    return daysStr.isNotEmpty ? daysStr : hours;
  }

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final isDark = AppPalette.isDark(context);
    final cardColor = AppPalette.card(context);
    final borderColor = AppPalette.border(context);
    final primaryText = AppPalette.textPrimary(context);
    final secondaryText = AppPalette.textSecondary(context);
    final mutedText = AppPalette.textMuted(context);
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
        color: cardColor,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        child: InkWell(
          onTap: () => _openDetail(context),
          borderRadius: BorderRadius.circular(AppRadii.lg),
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
                        AppCachedAvatar(
                          imageUrl: trainer.photoUrl,
                          fallbackText: trainer.displayName,
                          radius: (26.0 * sf).clamp(23.0, 29.0),
                          heroTag: 'trainer-avatar-${trainer.uid}',
                        ),
                        Positioned(
                          right: -1,
                          bottom: -1,
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              color: cardColor,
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
                                    color: primaryText,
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
                                      color: primaryText,
                                    ),
                                  ),
                                  if (trainer.totalReviews > 0) ...[
                                    const SizedBox(width: 2),
                                    Text(
                                      '(${trainer.totalReviews})',
                                      style: TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: (11.0 * sf).clamp(10.0, 12.0),
                                        color: mutedText,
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
                              color: secondaryText,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Icon(
                                Iconsax.location,
                                size: 12,
                                color: mutedText,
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
                                    color: mutedText,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_buildScheduleSummary() != null) ...[
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Icon(
                                  Iconsax.clock,
                                  size: 12,
                                  color: mutedText,
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    _buildScheduleSummary()!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: (11.0 * sf).clamp(10.0, 12.0),
                                      fontWeight: FontWeight.w500,
                                      color: secondaryText,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),

                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Divider(height: 1, thickness: 1, color: borderColor),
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
                              color: primaryText,
                            ),
                          ),
                          TextSpan(
                            text: ' / session',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (12.0 * sf).clamp(11.0, 13.0),
                              color: mutedText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    SizedBox(
                      height: 36,
                      child: ElevatedButton.icon(
                        onPressed: () => _openDetail(context),
                        iconAlignment: IconAlignment.end,
                        icon: const Icon(
                          Icons.arrow_forward_rounded,
                          size: 16,
                          color: kDark,
                        ),
                        label: const Text(
                          'Explore',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: kDark,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: kLime,
                          foregroundColor: kDark,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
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

