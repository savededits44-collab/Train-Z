import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';

/// Responsive 5-tab bottom navigation bar for TRAIN Z Client experience.
/// Scales cleanly from 320px compact phones to tablets and large font sizes
/// while always staying safely above the system navigation bar.
class ClientBottomNav extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final int unreadMessageCount;

  const ClientBottomNav({
    super.key,
    required this.currentIndex,
    required this.onTap,
    this.unreadMessageCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final screenW = MediaQuery.sizeOf(context).width;
    final sf = scaleFactor(context);
    final isCompact = screenW < 360;
    final hPad = (screenW * 0.025).clamp(6.0, 16.0);
    final navBg = isDark ? const Color(0xFF141419) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF26262E) : const Color(0xFFEEEEEE);
    final activePillBg = isDark ? const Color(0xFF25252F) : kDark;
    final inactiveIconColor =
        isDark ? const Color(0xFF71717A) : const Color(0xFF888888);

    final items = const [
      (Iconsax.home, Iconsax.home_1, 'Home'),
      (Iconsax.search_normal_1, Iconsax.search_normal, 'Explore'),
      (Iconsax.calendar_1, Iconsax.calendar, 'Bookings'),
      (Iconsax.message, Iconsax.message_text, 'Messages'),
      (Iconsax.user, Iconsax.profile_circle, 'Profile'),
    ];

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: navBg,
        border: Border(top: BorderSide(color: borderColor, width: 0.9)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.04),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        left: true,
        right: true,
        minimum: const EdgeInsets.only(bottom: 4),
        child: Align(
          heightFactor: 1.0,
          alignment: Alignment.center,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 8),
              child: Row(
                children: List.generate(items.length, (index) {
                  final item = items[index];
                  final isSelected = currentIndex == index;

                  return Flexible(
                    flex: isSelected ? 2 : 1,
                    child: Center(
                      heightFactor: 1.0,
                      child: ApplePressScale(
                        scaleDown: 0.92,
                        pressedOpacity: 0.9,
                        child: InkWell(
                          onTap: () {
                            if (currentIndex != index) {
                              HapticFeedback.selectionClick();
                              onTap(index);
                            }
                          },
                          borderRadius: BorderRadius.circular(16),
                          child: AnimatedContainer(
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 240),
                            curve: kAppleCurve,
                            padding: EdgeInsets.symmetric(
                              horizontal: isSelected
                                  ? (isCompact ? 10 : 12)
                                  : (isCompact ? 6 : 8),
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? activePillBg
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    AnimatedScale(
                                      scale: isSelected ? 1.06 : 1.0,
                                      duration: reduceMotion
                                          ? Duration.zero
                                          : const Duration(milliseconds: 220),
                                      curve: Curves.easeOutBack,
                                      child: Icon(
                                        isSelected ? item.$2 : item.$1,
                                        size: (20.0 * sf).clamp(18.0, 22.0),
                                        color: isSelected
                                            ? kLime
                                            : inactiveIconColor,
                                      ),
                                    ),
                                    if (index == 3 && unreadMessageCount > 0)
                                      Positioned(
                                        top: -2,
                                        right: -4,
                                        child: Container(
                                          padding: const EdgeInsets.all(2.5),
                                          decoration: const BoxDecoration(
                                            color: Color(0xFFDC2626),
                                            shape: BoxShape.circle,
                                          ),
                                          constraints: const BoxConstraints(
                                            minWidth: 9,
                                            minHeight: 9,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                if (isSelected) ...[
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      item.$3,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      softWrap: false,
                                      style: TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: (11.0 * sf).clamp(9.5, 12.0),
                                        fontWeight: FontWeight.w500,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
