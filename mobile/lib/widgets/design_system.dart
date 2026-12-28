import 'dart:convert';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'app_widgets.dart';
import 'apple_motion.dart';

/// Decodes a `data:image/...;base64,...` URI into bytes when present.
Uint8List? decodeDataImageBytes(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (!trimmed.startsWith('data:image/')) return null;
  final commaIndex = trimmed.indexOf(',');
  if (commaIndex == -1 || commaIndex + 1 >= trimmed.length) return null;
  try {
    return base64Decode(trimmed.substring(commaIndex + 1));
  } catch (_) {
    return null;
  }
}

/// Resolves either a standard network URL or an inline `data:image/...` URI
/// into a safe Flutter [ImageProvider].
ImageProvider? resolveAppImageProvider(String? imageUrl) {
  if (imageUrl == null) return null;
  final trimmed = imageUrl.trim();
  if (trimmed.isEmpty) return null;
  final bytes = decodeDataImageBytes(trimmed);
  if (bytes != null) return MemoryImage(bytes);
  return NetworkImage(trimmed);
}

/// Shared spacing scale for consistent rhythm across TRAIN Z screens.
class AppSpacing {
  AppSpacing._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// Shared corner radii scale.
class AppRadii {
  AppRadii._();

  static const double sm = 10;
  static const double md = 14;
  static const double lg = 18;
  static const double xl = 24;
}

/// Shared surface colors that adapt cleanly between Light and Dark mode.
class AppPalette {
  AppPalette._();

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color scaffold(BuildContext context) =>
      isDark(context) ? const Color(0xFF0B0B0F) : const Color(0xFFF9FAFB);

  static Color card(BuildContext context) =>
      isDark(context) ? const Color(0xFF141419) : Colors.white;

  static Color field(BuildContext context) =>
      isDark(context) ? const Color(0xFF1C1C23) : kField;

  static Color border(BuildContext context) =>
      isDark(context) ? const Color(0xFF2B2B35) : const Color(0xFFECECEC);

  static Color textPrimary(BuildContext context) =>
      isDark(context) ? const Color(0xFFF9FAFB) : kDark;

  static Color textSecondary(BuildContext context) =>
      isDark(context) ? const Color(0xFFA1A1AA) : const Color(0xFF555555);

  static Color textMuted(BuildContext context) =>
      isDark(context) ? const Color(0xFF71717A) : kGrey;

  static Color shimmerBase(BuildContext context) =>
      isDark(context) ? const Color(0xFF1F1F27) : const Color(0xFFF0F1F4);
}

/// Cached, memory-bounded circular avatar with optional Hero transition.
class AppCachedAvatar extends StatelessWidget {
  final String? imageUrl;
  final String fallbackText;
  final double radius;
  final String? heroTag;
  final Color backgroundColor;
  final Color fallbackTextColor;

  const AppCachedAvatar({
    super.key,
    required this.imageUrl,
    required this.fallbackText,
    required this.radius,
    this.heroTag,
    this.backgroundColor = kDark,
    this.fallbackTextColor = kLime,
  });

  Widget _buildAvatar() {
    final diameter = radius * 2;
    final trimmedUrl = imageUrl?.trim() ?? '';
    final dataBytes = decodeDataImageBytes(trimmedUrl);
    final hasUrl = trimmedUrl.isNotEmpty;
    final initial =
        fallbackText.trim().isNotEmpty ? fallbackText.trim()[0].toUpperCase() : 'T';

    Widget fallback() => Container(
          width: diameter,
          height: diameter,
          color: backgroundColor,
          alignment: Alignment.center,
          child: Text(
            initial,
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (radius * 0.68).clamp(14.0, 42.0),
              fontWeight: FontWeight.w600,
              color: fallbackTextColor,
            ),
          ),
        );

    final Widget content;
    if (dataBytes != null) {
      content = Image.memory(
        dataBytes,
        width: diameter,
        height: diameter,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback(),
      );
    } else if (hasUrl) {
      content = CachedNetworkImage(
        imageUrl: trimmedUrl,
        width: diameter,
        height: diameter,
        fit: BoxFit.cover,
        memCacheWidth: (diameter * 3).round(),
        memCacheHeight: (diameter * 3).round(),
        fadeInDuration: const Duration(milliseconds: 220),
        placeholder: (_, _) => fallback(),
        errorWidget: (_, _, _) => fallback(),
      );
    } else {
      content = fallback();
    }

    return ClipOval(
      child: SizedBox(
        width: diameter,
        height: diameter,
        child: content,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final avatar = _buildAvatar();
    if (heroTag == null || heroTag!.isEmpty) return avatar;
    return Hero(tag: heroTag!, child: avatar);
  }
}

/// Lightweight GPU-composited skeleton pulse block (respects reduce motion).
class AppSkeletonBox extends StatefulWidget {
  final double width;
  final double height;
  final double borderRadius;

  const AppSkeletonBox({
    super.key,
    required this.width,
    required this.height,
    this.borderRadius = 8,
  });

  @override
  State<AppSkeletonBox> createState() => _AppSkeletonBoxState();
}

class _AppSkeletonBoxState extends State<AppSkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
      lowerBound: 0.42,
      upperBound: 0.95,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = 0.72;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = AppPalette.shimmerBase(context);
    return FadeTransition(
      opacity: _controller,
      child: Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: base,
          borderRadius: BorderRadius.circular(widget.borderRadius),
        ),
      ),
    );
  }
}

/// Skeleton placeholder matching [ClientTrainerCard] geometry.
class TrainerCardSkeleton extends StatelessWidget {
  const TrainerCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppPalette.card(context),
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: AppPalette.border(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const AppSkeletonBox(width: 52, height: 52, borderRadius: 26),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const [
                    AppSkeletonBox(width: 140, height: 14, borderRadius: 6),
                    SizedBox(height: 8),
                    AppSkeletonBox(width: 105, height: 11, borderRadius: 6),
                    SizedBox(height: 8),
                    AppSkeletonBox(width: 125, height: 10, borderRadius: 6),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: const [
              AppSkeletonBox(width: 88, height: 16, borderRadius: 6),
              AppSkeletonBox(width: 72, height: 34, borderRadius: 10),
            ],
          ),
        ],
      ),
    );
  }
}

/// Vertical list of [TrainerCardSkeleton] placeholders for smooth loading states.
class TrainerListSkeleton extends StatelessWidget {
  final int count;
  const TrainerListSkeleton({super.key, this.count = 3});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List.generate(count, (_) => const TrainerCardSkeleton()),
    );
  }
}

/// Animated success checkmark (respects reduce motion, fires light haptic).
class AppSuccessCheckmark extends StatefulWidget {
  final double size;
  final Color? backgroundColor;
  final Color? iconColor;
  final bool triggerHaptic;

  const AppSuccessCheckmark({
    super.key,
    this.size = 64,
    this.backgroundColor,
    this.iconColor,
    this.triggerHaptic = true,
  });

  @override
  State<AppSuccessCheckmark> createState() => _AppSuccessCheckmarkState();
}

class _AppSuccessCheckmarkState extends State<AppSuccessCheckmark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );
    _scale = CurvedAnimation(parent: _controller, curve: kAppleCurve);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (widget.triggerHaptic) {
      HapticFeedback.lightImpact();
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1.0;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bg = widget.backgroundColor ?? kLime;
    final fg = widget.iconColor ?? kDark;

    return ScaleTransition(
      scale: _scale,
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: bg,
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.check_rounded,
          color: fg,
          size: widget.size * 0.56,
        ),
      ),
    );
  }
}

/// Smooth, keyboard-safe, dark-mode-aware bottom sheet helper with drag handle.
Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isDismissible = true,
  bool enableDrag = true,
  bool isScrollControlled = true,
}) {
  final isDark = AppPalette.isDark(context);
  return showModalBottomSheet<T>(
    context: context,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    isScrollControlled: isScrollControlled,
    backgroundColor: AppPalette.card(context),
    constraints: const BoxConstraints(maxWidth: 640),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.xl)),
    ),
    builder: (ctx) {
      final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;
      return SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF3A3A46) : const Color(0xFFD9DCE2),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 8),
              Flexible(child: builder(ctx)),
            ],
          ),
        ),
      );
    },
  );
}
