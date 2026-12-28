import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'app_widgets.dart';

/// Editorial obsidian-and-lime hero card used in Google-only sign-in & onboarding.
class LuxuryAuthShowcaseCard extends StatelessWidget {
  final String eyebrow;
  final String title;
  final String subtitle;
  final List<({IconData icon, String label})> highlights;
  final double sf;

  const LuxuryAuthShowcaseCard({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.highlights,
    required this.sf,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 520),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 14 * (1 - value)),
            child: child,
          ),
        );
      },
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: kDark,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.14),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Stack(
            children: [
              Positioned(
                top: -42,
                right: -28,
                child: Container(
                  width: 148,
                  height: 148,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        kLime.withValues(alpha: 0.24),
                        kLime.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.all((20.0 * sf).clamp(16.0, 24.0)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: kLime.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: kLime.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: kLime,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            eyebrow,
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (10.0 * sf).clamp(9.0, 11.5),
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.0,
                              color: kLime,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: (14.0 * sf).clamp(10.0, 18.0)),
                    Text(
                      title,
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (20.0 * sf).clamp(17.5, 24.0),
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        height: 1.18,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (12.0 * sf).clamp(10.5, 13.5),
                        color: Colors.white.withValues(alpha: 0.72),
                        height: 1.45,
                      ),
                    ),
                    SizedBox(height: (16.0 * sf).clamp(12.0, 20.0)),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: highlights.map((item) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.12),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(item.icon, size: 13, color: kLime),
                              const SizedBox(width: 6),
                              Text(
                                item.label,
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: (11.0 * sf).clamp(10.0, 12.5),
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Elevated tactile Google CTA pill with an animated arrow badge and security note.
class LuxuryGoogleContinueButton extends StatelessWidget {
  final String label;
  final bool loading;
  final VoidCallback? onTap;
  final String? securityCaption;

  const LuxuryGoogleContinueButton({
    super.key,
    required this.label,
    this.loading = false,
    required this.onTap,
    this.securityCaption = 'Instant access • Zero passwords needed',
  });

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final radius = (16.0 * sf).clamp(13.0, 20.0);

    return Column(
      children: [
        Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(radius),
          elevation: 0,
          child: InkWell(
            onTap: loading ? null : onTap,
            borderRadius: BorderRadius.circular(radius),
            child: Ink(
              height: (58.0 * sf).clamp(52.0, 64.0),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(color: kDark, width: 1.6),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: kField,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: loading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: kDark,
                            ),
                          )
                        : const GoogleLogo(size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      loading ? 'Connecting Google...' : label,
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (14.5 * sf).clamp(13.0, 16.0),
                        fontWeight: FontWeight.w700,
                        color: kDark,
                      ),
                    ),
                  ),
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: kDark,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Iconsax.arrow_right_3,
                      size: 16,
                      color: kLime,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (securityCaption != null) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Iconsax.shield_tick, size: 13, color: kGrey),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  securityCaption!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (11.0 * sf).clamp(10.0, 12.0),
                    color: kGrey,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
