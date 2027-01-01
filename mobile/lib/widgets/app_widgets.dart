import 'package:flutter/material.dart';
import 'apple_motion.dart';

// ─── Shared design tokens ────────────────────────────────────────────────────
const kDark   = Color(0xFF111111);
const kLime   = Color(0xFFB2FF59);
const kGrey   = Color(0xFF999999);
const kField  = Color(0xFFF7F7F7);
const kBorder = Color(0xFFEEEEEE);

// ─── Responsive scale factor ─────────────────────────────────────────────────
double scaleFactor(BuildContext context) {
  final w = MediaQuery.of(context).size.width;
  return (w / 360).clamp(0.75, 1.3);
}

// ─── App logo (TRAIN Z) ──────────────────────────────────────────────────────
class AppLogo extends StatelessWidget {
  final double fontSize;
  final Color? textColor;
  const AppLogo({super.key, this.fontSize = 16, this.textColor});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryText =
        textColor ?? (isDark ? const Color(0xFFF9FAFB) : kDark);
    return RichText(
      text: TextSpan(
        children: [
          TextSpan(
            text: 'Train',
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: fontSize,
              fontWeight: FontWeight.w700,
              color: primaryText,
              letterSpacing: fontSize * 0.04,
            ),
          ),
          TextSpan(
            text: 'Z',
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: fontSize,
              fontWeight: FontWeight.w700,
              color: kLime,
              letterSpacing: fontSize * 0.04,
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Responsive input field ───────────────────────────────────────────────────
class AppTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool obscure;
  final TextInputType? keyboardType;
  final Widget? suffixIcon;
  final String? Function(String?)? validator;
  final int maxLines;

  const AppTextField({
    super.key,
    required this.controller,
    required this.label,
    required this.icon,
    this.obscure = false,
    this.keyboardType,
    this.suffixIcon,
    this.validator,
    this.maxLines = 1,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sf = scaleFactor(context);
    final fontSize  = (13.0 * sf).clamp(11.0, 15.0);
    final iconSize  = (17.0 * sf).clamp(14.0, 20.0);
    final radius    = (13.0 * sf).clamp(10.0, 16.0);
    final vPad      = (14.0 * sf).clamp(12.0, 18.0);
    final fillColor = isDark ? const Color(0xFF1C1C23) : kField;
    final textColor = isDark ? const Color(0xFFF9FAFB) : kDark;
    final labelColor = isDark ? const Color(0xFFA1A1AA) : kGrey;
    final prefixColor = isDark ? const Color(0xFF71717A) : const Color(0xFFAAAAAA);

    return TextFormField(
      controller: controller,
      obscureText: obscure,
      maxLines: obscure ? 1 : maxLines,
      keyboardType: keyboardType,
      validator: validator,
      cursorColor: textColor,
      style: TextStyle(
        fontFamily: 'Outfit',
        fontSize: fontSize,
        fontWeight: FontWeight.w500,
        color: textColor,
      ),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(
          fontFamily: 'Outfit',
          fontSize: fontSize - 1,
          color: labelColor,
        ),
        prefixIcon: Icon(icon, size: iconSize, color: prefixColor),
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: fillColor,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: const BorderSide(color: kLime, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: const BorderSide(color: Color(0xFFFF5252), width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: const BorderSide(color: Color(0xFFFF5252), width: 2),
        ),
        contentPadding: EdgeInsets.symmetric(
          horizontal: iconSize * 0.9,
          vertical: vPad,
        ),
      ),
    );
  }
}

// ─── Primary black button ─────────────────────────────────────────────────────
class AppPrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool loading;

  const AppPrimaryButton({
    super.key,
    required this.label,
    this.onTap,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark    = Theme.of(context).brightness == Brightness.dark;
    final sf        = scaleFactor(context);
    final h         = MediaQuery.of(context).size.height;
    final btnH      = (h * 0.062 * sf).clamp(44.0, 58.0);
    final fontSize  = (14.0 * sf).clamp(13.0, 16.0);
    final radius    = (13.0 * sf).clamp(10.0, 16.0);
    final iconSize  = (17.0 * sf).clamp(14.0, 20.0);
    final bg        = isDark ? kLime : kDark;
    final fg        = isDark ? kDark : Colors.white;

    return ApplePressScale(
      scaleDown: 0.97,
      pressedOpacity: 0.94,
      enabled: !loading && onTap != null,
      child: SizedBox(
        width: double.infinity,
        height: btnH,
        child: ElevatedButton(
          onPressed: loading ? null : onTap,
          style: ElevatedButton.styleFrom(
            backgroundColor: bg,
            foregroundColor: fg,
            disabledBackgroundColor: bg.withValues(alpha: 0.5),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radius),
            ),
          ),
          child: loading
              ? SizedBox(
                  width: iconSize,
                  height: iconSize,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: fg,
                  ),
                )
              : Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: fontSize,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.5,
                    color: fg,
                  ),
                ),
        ),
      ),
    );
  }
}

// ─── Google G logo (CustomPainter, official colors) ───────────────────────────
class GoogleLogo extends StatelessWidget {
  final double size;
  const GoogleLogo({super.key, this.size = 20});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _GoogleGPainter()),
    );
  }
}

class _GoogleGPainter extends CustomPainter {
  static const double _pi = 3.14159265358979;
  static double _rad(double deg) => deg * _pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final r  = size.width / 2;
    final sw = r * 0.37;              // stroke width for the ring
    final ir = r - sw / 2;           // inner radius center of stroke

    final rect = Rect.fromCircle(
      center: Offset(r, r),
      radius: ir,
    );

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = sw
      ..strokeCap = StrokeCap.butt;

    // ── Ring segments (CW from 3-o'clock = 0°) ───────────────────────────
    // Blue   : from -88° → ~8°  (gap before crossbar)
    paint.color = const Color(0xFF4285F4);
    canvas.drawArc(rect, _rad(-88), _rad(96), false, paint);

    // Green  : 8° → 90°
    paint.color = const Color(0xFF34A853);
    canvas.drawArc(rect, _rad(8), _rad(82), false, paint);

    // Yellow : 90° → 210°
    paint.color = const Color(0xFFFBBC05);
    canvas.drawArc(rect, _rad(90), _rad(120), false, paint);

    // Red    : 210° → 272°
    paint.color = const Color(0xFFEA4335);
    canvas.drawArc(rect, _rad(210), _rad(62), false, paint);

    // ── Blue crossbar ─────────────────────────────────────────────────────
    final barH   = sw * 0.98;
    final barTop = r - barH / 2;
    final barLeft  = r + ir * 0.03;         // slightly past center
    final barRight = r + ir + sw / 2 - 1.0; // to outer edge

    final fillPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.fill;

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(barLeft, barTop, barRight, barTop + barH),
        const Radius.circular(1),
      ),
      fillPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ─── or-divider row ───────────────────────────────────────────────────────────
class OrDivider extends StatelessWidget {
  const OrDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sf = scaleFactor(context);
    final lineColor = isDark ? const Color(0xFF2B2B35) : kBorder;
    return Row(
      children: [
        Expanded(child: Divider(color: lineColor)),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: (12.0 * sf).clamp(8, 14)),
          child: Text(
            'or',
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (12.0 * sf).clamp(10, 13),
              color: isDark ? const Color(0xFF71717A) : const Color(0xFFCCCCCC),
            ),
          ),
        ),
        Expanded(child: Divider(color: lineColor)),
      ],
    );
  }
}

// ─── Google sign-in outlined button ──────────────────────────────────────────
class GoogleSignInButton extends StatelessWidget {
  final VoidCallback? onTap;
  const GoogleSignInButton({super.key, this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark   = Theme.of(context).brightness == Brightness.dark;
    final sf       = scaleFactor(context);
    final h        = MediaQuery.of(context).size.height;
    final w        = MediaQuery.of(context).size.width;
    final btnH     = (h * 0.062 * sf).clamp(44.0, 58.0);
    final fontSize = (13.0 * sf).clamp(11.0, 15.0);
    final radius   = (13.0 * sf).clamp(10.0, 16.0);
    final logoSz   = (19.0 * sf).clamp(15.0, 22.0);
    final border   = isDark ? const Color(0xFF2B2B35) : const Color(0xFFE0E0E0);
    final textClr  = isDark ? const Color(0xFFF9FAFB) : kDark;

    return ApplePressScale(
      scaleDown: 0.97,
      pressedOpacity: 0.94,
      enabled: onTap != null,
      child: SizedBox(
        width: double.infinity,
        height: btnH,
        child: OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: border, width: 1.5),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radius),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              GoogleLogo(size: logoSz),
              SizedBox(width: (w * 0.025).clamp(8, 12)),
              Text(
                'Continue with Google',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: fontSize,
                  fontWeight: FontWeight.w500,
                  color: textClr,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Screen-size responsive sticky bottom action bar.
/// - Paints [backgroundColor] edge-to-edge behind the system navigation bar.
/// - Always keeps [child] above gesture pills and 3-button nav bars via
///   [SafeArea] (`top: false`, minimum bottom breathing room).
/// - Clamps horizontal padding on small/large phones and caps width on tablets.
class ResponsiveBottomBar extends StatelessWidget {
  final Widget child;
  final Color? backgroundColor;
  final Color? topBorderColor;
  final double topPadding;
  final double bottomMinPadding;
  final bool showShadow;
  final double maxContentWidth;

  const ResponsiveBottomBar({
    super.key,
    required this.child,
    this.backgroundColor,
    this.topBorderColor,
    this.topPadding = 12,
    this.bottomMinPadding = 10,
    this.showShadow = true,
    this.maxContentWidth = 640,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = backgroundColor ?? (isDark ? const Color(0xFF141419) : Colors.white);
    final border = topBorderColor ??
        (isDark ? const Color(0xFF26262E) : const Color(0xFFEEEEEE));
    final w = MediaQuery.sizeOf(context).width;
    final hPad = (w * 0.048).clamp(14.0, 24.0);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: bg,
        border: Border(top: BorderSide(color: border, width: 0.8)),
        boxShadow: showShadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
                  blurRadius: 14,
                  offset: const Offset(0, -4),
                ),
              ]
            : null,
      ),
      child: SafeArea(
        top: false,
        left: true,
        right: true,
        minimum: EdgeInsets.only(bottom: bottomMinPadding),
        child: Align(
          heightFactor: 1.0,
          alignment: Alignment.center,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxContentWidth),
            child: Padding(
              padding: EdgeInsets.fromLTRB(hPad, topPadding, hPad, 2),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

