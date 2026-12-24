import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../services/instant_booking_service.dart';
import '../../../../shared/models/instant_booking_models.dart';
import '../../../../theme/app_theme.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';
import 'client_home_screen.dart';
import 'client_instant_booking_screen.dart';

/// Classic iOS-style live status screen while nearby coaches receive the siren alert.
/// Uses smooth AnimatedSwitcher transitions, thin concentric radar rings, spring
/// checkmark reveal, and hairline summary cards.
class ClientInstantBookingStatusScreen extends StatefulWidget {
  final String bookingId;

  const ClientInstantBookingStatusScreen({
    super.key,
    required this.bookingId,
  });

  @override
  State<ClientInstantBookingStatusScreen> createState() =>
      _ClientInstantBookingStatusScreenState();
}

class _ClientInstantBookingStatusScreenState
    extends State<ClientInstantBookingStatusScreen>
    with SingleTickerProviderStateMixin {
  final _service = InstantBookingService.instance;
  late final Stream<InstantBookingStatusSnapshot?> _statusStream;
  late final AnimationController _pulseController;
  Timer? _tickTimer;
  bool _expireTriggered = false;
  bool _isCancelling = false;
  bool _confirmedHapticPlayed = false;

  @override
  void initState() {
    super.initState();
    _statusStream = _service.streamBookingStatus(widget.bookingId);
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1900),
    )..repeat();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _triggerExpiryIfNeeded(InstantBookingStatusSnapshot snap) async {
    if (_expireTriggered || !snap.isSearching || snap.secondsRemaining > 0) return;
    _expireTriggered = true;
    try {
      await _service.cancelOrExpire(bookingId: widget.bookingId, expired: true);
    } catch (_) {
      _expireTriggered = false;
    }
  }

  Future<void> _handleCancel() async {
    if (_isCancelling) return;
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('Cancel Instant Booking?'),
        content: const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text(
            'Your payment will be automatically refunded if no trainer has accepted yet.',
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep Searching'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Cancel & Refund'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isCancelling = true);
    try {
      await _service.cancelOrExpire(bookingId: widget.bookingId, expired: false);
    } finally {
      if (mounted) setState(() => _isCancelling = false);
    }
  }

  String _formatCountdown(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF000000) : const Color(0xFFF2F2F7);
    final cardColor = isDark ? const Color(0xFF141419) : Colors.white;
    final hairline = isDark ? const Color(0xFF26262E) : const Color(0xFFE5E5EA);
    final primaryText = isDark ? Colors.white : kDark;
    final mutedText = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark ? AppTheme.darkOverlayStyle : AppTheme.lightOverlayStyle,
      child: Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: cardColor,
        foregroundColor: primaryText,
        systemOverlayStyle:
            isDark ? AppTheme.darkOverlayStyle : AppTheme.lightOverlayStyle,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(0.6),
          child: Container(height: 0.6, color: hairline),
        ),
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded,
              size: 18, color: primaryText),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          'Instant Booking',
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: 17,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
            color: primaryText,
          ),
        ),
        centerTitle: true,
      ),
      body: StreamBuilder<InstantBookingStatusSnapshot?>(
        stream: _statusStream,
        builder: (context, snapshot) {
          final data = snapshot.data;
          Widget child;
          if (snapshot.connectionState == ConnectionState.waiting && data == null) {
            child = const Center(
              key: ValueKey('waiting'),
              child: CupertinoActivityIndicator(radius: 13),
            );
          } else if (data == null) {
            child = Center(
              key: const ValueKey('empty'),
              child: Text(
                'Loading instant booking status...',
                style: TextStyle(fontFamily: 'Outfit', color: mutedText),
              ),
            );
          } else if (data.isSearching) {
            _triggerExpiryIfNeeded(data);
            child = KeyedSubtree(
              key: const ValueKey('searching'),
              child: _buildSearchingView(
                  data, isDark, cardColor, hairline, primaryText, mutedText),
            );
          } else if (data.isConfirmed) {
            if (!_confirmedHapticPlayed) {
              _confirmedHapticPlayed = true;
              HapticFeedback.mediumImpact();
            }
            child = KeyedSubtree(
              key: const ValueKey('confirmed'),
              child: _buildConfirmedView(
                  data, isDark, cardColor, hairline, primaryText, mutedText),
            );
          } else {
            child = KeyedSubtree(
              key: ValueKey('failed_${data.status}'),
              child: _buildFailedView(
                  data, isDark, cardColor, hairline, primaryText, mutedText),
            );
          }

          return AnimatedSwitcher(
            duration: const Duration(milliseconds: 360),
            switchInCurve: kAppleCurve,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (w, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.03),
                  end: Offset.zero,
                ).animate(anim),
                child: w,
              ),
            ),
            child: child,
          );
        },
      ),
      ),
    );
  }

  Widget _buildSearchingView(
    InstantBookingStatusSnapshot data,
    bool isDark,
    Color cardColor,
    Color hairline,
    Color primaryText,
    Color mutedText,
  ) {
    final remaining = data.secondsRemaining;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 24),
        child: Column(
          children: [
            const Spacer(),
            SizedBox(
              width: 224,
              height: 224,
              child: AnimatedBuilder(
                animation: _pulseController,
                builder: (_, child) {
                  final t = _pulseController.value;
                  final t2 = (t + 0.5) % 1.0;
                  final ringBase = isDark ? AppTheme.accentLime : kDark;
                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      _RadarRing(t: t, color: ringBase),
                      _RadarRing(t: t2, color: ringBase),
                      child!,
                    ],
                  );
                },
                child: Container(
                  width: 108,
                  height: 108,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: cardColor,
                    border: Border.all(
                      color: isDark ? AppTheme.accentLime : kDark,
                      width: 2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                        blurRadius: 24,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Iconsax.flash_1,
                        size: 22,
                        color: isDark ? AppTheme.accentLime : kDark,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _formatCountdown(remaining),
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          color: primaryText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 26),
            Text(
              'Alerting ${data.notifiedCount} nearby coach${data.notifiedCount == 1 ? '' : 'es'}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 22,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.3,
                color: primaryText,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${data.goal} • ${data.areaCity}\nFirst coach to accept will be assigned instantly.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 13.5,
                color: mutedText,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: hairline, width: 0.8),
              ),
              child: Text(
                'Paid ₹${data.totalPrice} • Auto-refunds if nobody accepts',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: primaryText,
                ),
              ),
            ),
            const Spacer(),
            ApplePressScale(
              scaleDown: 0.975,
              enabled: !_isCancelling,
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: OutlinedButton(
                  onPressed: _isCancelling ? null : _handleCancel,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFDC2626),
                    backgroundColor: cardColor,
                    side: BorderSide(
                      color: isDark
                          ? const Color(0xFF7F1D1D)
                          : const Color(0xFFFECACA),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _isCancelling
                      ? const CupertinoActivityIndicator(radius: 9)
                      : const Text(
                          'Cancel & Auto-Refund',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConfirmedView(
    InstantBookingStatusSnapshot data,
    bool isDark,
    Color cardColor,
    Color hairline,
    Color primaryText,
    Color mutedText,
  ) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 24),
        child: Column(
          children: [
            const Spacer(),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.6, end: 1.0),
              duration: const Duration(milliseconds: 520),
              curve: Curves.elasticOut,
              builder: (_, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: Container(
                width: 82,
                height: 82,
                decoration: const BoxDecoration(
                  color: Color(0xFF16A34A),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check_rounded,
                    size: 44, color: Colors.white),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Coach Assigned',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: primaryText,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${data.trainerName ?? 'Your coach'} accepted your request and is preparing to arrive within ~60 minutes.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 13.5,
                color: mutedText,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 22),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: hairline, width: 0.8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    data.goal,
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: primaryText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Divider(height: 0.7, thickness: 0.7, color: hairline),
                  const SizedBox(height: 8),
                  Text(
                    data.isExactAddressShared &&
                            (data.exactAddress?.isNotEmpty ?? false)
                        ? 'Exact address unlocked for your coach:\n${data.exactAddress}'
                        : 'Location: ${data.areaCity}',
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 12.5,
                      color: mutedText,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            const Spacer(),
            ApplePressScale(
              scaleDown: 0.975,
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).pushAndRemoveUntil(
                      appleRoute(const ClientHomeScreen(initialTab: 2)),
                      (route) => false,
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDark ? AppTheme.accentLime : kDark,
                    foregroundColor: isDark ? kDark : Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                    ),
                    elevation: 0,
                  ),
                  child: const Text(
                    'Go to My Bookings',
                    style: TextStyle(
                        fontFamily: 'Outfit', fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFailedView(
    InstantBookingStatusSnapshot data,
    bool isDark,
    Color cardColor,
    Color hairline,
    Color primaryText,
    Color mutedText,
  ) {
    final isCancelled = data.status == 'CANCELLED_BY_CLIENT';
    final refundMsg = switch (data.refundStatus) {
      'PROCESSED' => 'Your ₹${data.totalPrice} payment has been auto-refunded.',
      'INITIATED' => 'Initiating your ₹${data.totalPrice} auto-refund...',
      _ => 'Your ₹${data.totalPrice} refund is queued for processing.',
    };

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 24),
        child: Column(
          children: [
            const Spacer(),
            Container(
              width: 78,
              height: 78,
              decoration: BoxDecoration(
                color: cardColor,
                shape: BoxShape.circle,
                border: Border.all(color: hairline, width: 1),
              ),
              child: const Icon(
                Iconsax.timer_pause,
                size: 34,
                color: Color(0xFFDC2626),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              isCancelled
                  ? 'Instant Booking Cancelled'
                  : 'No coach available right now',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 22,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.3,
                color: primaryText,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              refundMsg,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 13.5,
                color: mutedText,
                height: 1.4,
              ),
            ),
            const Spacer(),
            ApplePressScale(
              scaleDown: 0.975,
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.of(context).pushReplacement(
                      appleRoute(const ClientInstantBookingScreen()),
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDark ? AppTheme.accentLime : kDark,
                    foregroundColor: isDark ? kDark : Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                    ),
                    elevation: 0,
                  ),
                  child: const Text(
                    'Try Again',
                    style: TextStyle(
                        fontFamily: 'Outfit', fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            ApplePressScale(
              scaleDown: 0.975,
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.of(context).pushAndRemoveUntil(
                      appleRoute(const ClientHomeScreen(initialTab: 1)),
                      (route) => false,
                    );
                  },
                  style: OutlinedButton.styleFrom(
                    backgroundColor: cardColor,
                    foregroundColor: primaryText,
                    side: BorderSide(color: hairline),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Browse Trainers',
                    style: TextStyle(
                        fontFamily: 'Outfit', fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RadarRing extends StatelessWidget {
  final double t;
  final Color color;
  const _RadarRing({required this.t, required this.color});

  @override
  Widget build(BuildContext context) {
    final size = 108.0 + (116.0 * t);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: color.withValues(alpha: (1.0 - t) * 0.42),
          width: 1.6,
        ),
      ),
    );
  }
}
