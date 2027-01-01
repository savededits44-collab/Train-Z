import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../core/config/auth_config.dart';
import '../../../../services/booking_service.dart';
import '../../../../services/instant_booking_service.dart';
import '../../../../services/siren_alert_service.dart';
import '../../../../shared/models/booking_model.dart';
import '../../../../shared/models/instant_booking_models.dart';
import '../../../../theme/app_theme.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';

/// Wraps an approved Trainer Dashboard and listens in real time for incoming
/// Instant Booking siren alerts. Automatically rings (up to 60s), shows the
/// full-screen Accept/Decline overlay, and silences/dismisses immediately if
/// another trainer accepts or the 2-minute window expires.
class TrainerInstantAlertListener extends StatefulWidget {
  final String trainerId;
  final bool isEligible;
  final Widget child;

  const TrainerInstantAlertListener({
    super.key,
    required this.trainerId,
    required this.isEligible,
    required this.child,
  });

  @override
  State<TrainerInstantAlertListener> createState() =>
      _TrainerInstantAlertListenerState();
}

class _TrainerInstantAlertListenerState
    extends State<TrainerInstantAlertListener> {
  StreamSubscription<List<InstantBookingAlert>>? _sub;
  StreamSubscription<List<BroadcastBookingRequestModel>>? _broadcastSub;
  final Set<String> _dismissedIds = {};
  final Set<String> _dismissedBroadcastIds = {};
  String? _showingBookingId;
  String? _showingBroadcastId;
  bool _dialogOpen = false;

  @override
  void initState() {
    super.initState();
    _syncListener();
  }

  @override
  void didUpdateWidget(covariant TrainerInstantAlertListener oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trainerId != widget.trainerId ||
        oldWidget.isEligible != widget.isEligible) {
      _syncListener();
    }
  }

  void _syncListener() {
    _sub?.cancel();
    _sub = null;
    _broadcastSub?.cancel();
    _broadcastSub = null;

    if (!widget.isEligible || widget.trainerId.trim().isEmpty) {
      if (_showingBookingId != null) {
        SirenAlertService.instance.stopSiren(bookingId: _showingBookingId);
        _showingBookingId = null;
      }
      if (_showingBroadcastId != null) {
        SirenAlertService.instance.stopSiren(bookingId: _showingBroadcastId);
        _showingBroadcastId = null;
      }
      return;
    }

    _sub = InstantBookingService.instance
        .streamTrainerPendingAlerts(widget.trainerId)
        .listen(_handleAlerts, onError: (_) {});

    _broadcastSub = BookingService.instance
        .streamTrainerFixedBroadcastRequests(widget.trainerId)
        .listen(_handleBroadcastAlerts, onError: (_) {});
  }

  void _handleAlerts(List<InstantBookingAlert> alerts) {
    if (!mounted) return;

    // If currently showing an alert that disappeared (TAKEN_BY_OTHER / EXPIRED), dismiss it immediately.
    if (_showingBookingId != null) {
      final stillPending = alerts.any((a) => a.bookingId == _showingBookingId);
      if (!stillPending) {
        final closingId = _showingBookingId!;
        _showingBookingId = null;
        SirenAlertService.instance.stopSiren(bookingId: closingId);
        if (_dialogOpen && mounted) {
          Navigator.of(context, rootNavigator: true).maybePop();
        }
        return;
      }
    }

    // Pick earliest pending non-dismissed alert.
    final next = alerts
        .where((a) => !_dismissedIds.contains(a.bookingId) && !a.isExpired)
        .toList();
    if (next.isEmpty || _dialogOpen) return;

    final alert = next.first;
    _showOverlay(alert);
  }

  void _handleBroadcastAlerts(List<BroadcastBookingRequestModel> requests) {
    if (!mounted) return;

    // Dismiss immediately if another trainer accepted or request was cancelled.
    if (_showingBroadcastId != null) {
      final stillPending = requests.any(
        (r) =>
            r.bookingId == _showingBroadcastId &&
            r.status.toUpperCase() == 'PENDING',
      );
      if (!stillPending) {
        final closingId = _showingBroadcastId!;
        _showingBroadcastId = null;
        SirenAlertService.instance.stopSiren(bookingId: closingId);
        if (_dialogOpen && mounted) {
          Navigator.of(context, rootNavigator: true).maybePop();
        }
        return;
      }
    }

    final next = requests
        .where(
          (r) =>
              r.status.toUpperCase() == 'PENDING' &&
              !_dismissedBroadcastIds.contains(r.bookingId),
        )
        .toList();
    if (next.isEmpty || _dialogOpen) return;

    _showBroadcastOverlay(next.first);
  }

  Future<void> _showBroadcastOverlay(BroadcastBookingRequestModel req) async {
    _dialogOpen = true;
    _showingBroadcastId = req.bookingId;

    // Start loud Ola/Uber-style siren + vibration + high-priority local notification
    SirenAlertService.instance.startSiren(
      bookingId: req.bookingId,
      maxDuration: const Duration(seconds: 60),
    );
    SirenAlertService.instance.showBackgroundSirenNotification(
      bookingId: req.bookingId,
      area: req.displayAddress,
      city: '',
      goal: '${req.packageName} (${req.planDurationLabel})',
      priceRupees: req.packagePrice.toString(),
    );

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'New Booking Request',
      barrierColor: Colors.black.withValues(alpha: 0.92),
      transitionDuration: const Duration(milliseconds: 300),
      transitionBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(parent: animation, curve: kAppleCurve);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
      pageBuilder: (dialogCtx, _, _) {
        return BroadcastBookingSirenOverlay(
          request: req,
          trainerId: widget.trainerId,
          onDone: (dismissLocally) {
            if (dismissLocally) {
              _dismissedBroadcastIds.add(req.bookingId);
            }
            SirenAlertService.instance.stopSiren(bookingId: req.bookingId);
            if (dialogCtx.mounted) {
              Navigator.of(dialogCtx).pop();
            }
          },
        );
      },
    );

    await SirenAlertService.instance.stopSiren(bookingId: req.bookingId);
    _dialogOpen = false;
    _showingBroadcastId = null;
  }

  Future<void> _showOverlay(InstantBookingAlert alert) async {
    _dialogOpen = true;
    _showingBookingId = alert.bookingId;

    final sirenSecs = alert.secondsUntilSirenStop;
    if (sirenSecs > 0) {
      SirenAlertService.instance.startSiren(
        bookingId: alert.bookingId,
        maxDuration: Duration(seconds: sirenSecs),
      );
    }

    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'Instant Booking Alert',
      barrierColor: Colors.black.withValues(alpha: 0.92),
      transitionDuration: const Duration(milliseconds: 300),
      transitionBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(parent: animation, curve: kAppleCurve);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
      pageBuilder: (dialogCtx, _, _) {
        return InstantBookingSirenOverlay(
          alert: alert,
          onDone: (dismissLocally) {
            if (dismissLocally) {
              _dismissedIds.add(alert.bookingId);
            }
            SirenAlertService.instance.stopSiren(bookingId: alert.bookingId);
            if (dialogCtx.mounted) {
              Navigator.of(dialogCtx).pop();
            }
          },
        );
      },
    );

    await SirenAlertService.instance.stopSiren(bookingId: alert.bookingId);
    _dialogOpen = false;
    _showingBookingId = null;
  }

  @override
  void dispose() {
    _sub?.cancel();
    _broadcastSub?.cancel();
    if (_showingBookingId != null) {
      SirenAlertService.instance.stopSiren(bookingId: _showingBookingId);
    }
    if (_showingBroadcastId != null) {
      SirenAlertService.instance.stopSiren(bookingId: _showingBroadcastId);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Dramatic full-screen Ola/Uber-style alert modal shown to eligible trainers.
/// Displays ONLY `area` & `city` before acceptance — never exact address or phone.
class InstantBookingSirenOverlay extends StatefulWidget {
  final InstantBookingAlert alert;
  final void Function(bool dismissLocally) onDone;

  const InstantBookingSirenOverlay({
    super.key,
    required this.alert,
    required this.onDone,
  });

  @override
  State<InstantBookingSirenOverlay> createState() =>
      _InstantBookingSirenOverlayState();
}

class _InstantBookingSirenOverlayState extends State<InstantBookingSirenOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ringController;
  Timer? _tickTimer;
  bool _isBusy = false;
  bool _muted = false;
  String? _statusError;

  @override
  void initState() {
    super.initState();
    _ringController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (widget.alert.isExpired) {
        widget.onDone(true);
        return;
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    _ringController.dispose();
    super.dispose();
  }

  Future<void> _handleAccept() async {
    if (_isBusy) return;
    HapticFeedback.heavyImpact();
    setState(() {
      _isBusy = true;
      _statusError = null;
    });
    await SirenAlertService.instance.muteSiren();

    try {
      await InstantBookingService.instance.respondToAlert(
        bookingId: widget.alert.bookingId,
        accept: true,
        clientId: widget.alert.clientId,
        requestNotificationId: widget.alert.requestId,
      );
      if (!mounted) return;
      widget.onDone(true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AuthConfig.onlinePaymentsEnabled
                ? 'Request accepted! Client details unlock after confirmation.'
                : 'Request accepted! Exact workout address is unlocked in Bookings.',
          ),
          backgroundColor: const Color(0xFF16A34A),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().toLowerCase();
      if (msg.contains('already') ||
          msg.contains('no longer available') ||
          msg.contains('expired')) {
        widget.onDone(true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Already claimed — another coach accepted this request.'),
          ),
        );
        return;
      }
      setState(() {
        _isBusy = false;
        _statusError = 'Could not accept booking. Please try again.';
      });
    }
  }

  Future<void> _handleDecline() async {
    if (_isBusy) return;
    HapticFeedback.selectionClick();
    setState(() => _isBusy = true);
    await SirenAlertService.instance.stopSiren(bookingId: widget.alert.bookingId);
    try {
      await InstantBookingService.instance.respondToAlert(
        bookingId: widget.alert.bookingId,
        accept: false,
        clientId: widget.alert.clientId,
        requestNotificationId: widget.alert.requestId,
      );
    } catch (_) {}
    if (mounted) widget.onDone(true);
  }

  Future<void> _toggleMute() async {
    setState(() => _muted = true);
    await SirenAlertService.instance.muteSiren();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.alert;
    final remaining = a.secondsUntilExpiry;
    final mm = (remaining ~/ 60).toString().padLeft(2, '0');
    final ss = (remaining % 60).toString().padLeft(2, '0');

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.darkOverlayStyle,
      child: PopScope(
      canPop: false,
      child: Material(
        color: const Color(0xFF0B0B0F),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 24),
            child: Column(
              children: [
                // Top Alert Bar
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDC2626),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Iconsax.flash_1, size: 14, color: Colors.white),
                          SizedBox(width: 6),
                          Text(
                            'INSTANT BOOKING',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _muted ? null : _toggleMute,
                      icon: Icon(
                        _muted ? Iconsax.volume_slash : Iconsax.volume_high,
                        size: 18,
                        color: _muted ? Colors.white38 : Colors.white,
                      ),
                      label: Text(
                        _muted ? 'Muted' : 'Mute',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          color: _muted ? Colors.white38 : Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),

                const Spacer(),

                // Pulsing Countdown Ring
                AnimatedBuilder(
                  animation: _ringController,
                  builder: (_, child) {
                    final glow = 0.25 + (_ringController.value * 0.45);
                    return Container(
                      width: 148,
                      height: 148,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF141419),
                        border: Border.all(
                          color: AppTheme.accentLime,
                          width: 3,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.accentLime.withValues(alpha: glow),
                            blurRadius: 36,
                            spreadRadius: 6,
                          ),
                        ],
                      ),
                      child: child,
                    );
                  },
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text(
                        'TIME LEFT',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white60,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$mm:$ss',
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 34,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.accentLime,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 28),

                // Payout & Details Card
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141419),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFF2B2B35)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            a.goal,
                            style: const TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            '₹${a.trainerPayoutAmount}',
                            style: const TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.accentLime,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Est. coach payout (session price ₹${a.priceRupees}) • ${a.sessionDurationMinutes} min',
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 12,
                          color: Colors.white60,
                        ),
                      ),
                      const Divider(color: Color(0xFF2B2B35), height: 24),
                      Row(
                        children: [
                          const Icon(Iconsax.location, size: 18, color: AppTheme.accentLime),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              a.areaCity,
                              style: const TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          if (a.distanceKm != null)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1C1C23),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${a.distanceKm!.toStringAsFixed(1)} km',
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.accentLime,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Row(
                        children: [
                          Icon(Iconsax.clock, size: 16, color: Colors.white60),
                          SizedBox(width: 8),
                          Text(
                            'Starts within ~60 minutes • Exact address unlocks once confirmed',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 11.5,
                              color: Colors.white60,
                            ),
                          ),
                        ],
                      ),
                      if (a.notes.trim().isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          'Note: ${a.notes}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 12,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                if (_statusError != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _statusError!,
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 12.5,
                      color: Color(0xFFFCA5A5),
                    ),
                  ),
                ],

                const Spacer(),

                // Accept / Decline Action Row
                Row(
                  children: [
                    Expanded(
                      child: ApplePressScale(
                        child: SizedBox(
                          height: 56,
                          child: OutlinedButton(
                            onPressed: _isBusy ? null : _handleDecline,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Color(0xFF3F3F46)),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            child: const Text(
                              'DECLINE',
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      flex: 2,
                      child: ApplePressScale(
                        child: SizedBox(
                          height: 56,
                          child: ElevatedButton(
                            onPressed: _isBusy ? null : _handleAccept,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.accentLime,
                              foregroundColor: kDark,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                              elevation: 0,
                            ),
                            child: _isBusy
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: kDark,
                                    ),
                                  )
                                : const Text(
                                    'ACCEPT NOW',
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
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

/// Dramatic full-screen Ola/Uber-style siren overlay for incoming client
/// plan/fixed-plan bookings. Clearly displays client name, gender, full address,
/// plan name, duration, sessions, price, and Accept & Confirm / Pass actions.
class BroadcastBookingSirenOverlay extends StatefulWidget {
  final BroadcastBookingRequestModel request;
  final String trainerId;
  final void Function(bool dismissLocally) onDone;

  const BroadcastBookingSirenOverlay({
    super.key,
    required this.request,
    required this.trainerId,
    required this.onDone,
  });

  @override
  State<BroadcastBookingSirenOverlay> createState() =>
      _BroadcastBookingSirenOverlayState();
}

class _BroadcastBookingSirenOverlayState
    extends State<BroadcastBookingSirenOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ringController;
  bool _isBusy = false;
  bool _muted = false;
  String? _statusError;

  @override
  void initState() {
    super.initState();
    _ringController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ringController.dispose();
    super.dispose();
  }

  Future<void> _handleAccept() async {
    if (_isBusy) return;
    HapticFeedback.heavyImpact();
    setState(() {
      _isBusy = true;
      _statusError = null;
    });
    await SirenAlertService.instance.muteSiren();

    try {
      await BookingService.instance.respondFixedPlanBroadcastBooking(
        bookingId: widget.request.bookingId,
        action: 'ACCEPT',
        trainerId: widget.trainerId,
      );
      if (!mounted) return;
      widget.onDone(true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AuthConfig.onlinePaymentsEnabled
                ? 'Booking accepted! Slot held for client checkout.'
                : 'Booking confirmed! Check Bookings for client details.',
          ),
          backgroundColor: const Color(0xFF16A34A),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().toLowerCase();
      if (msg.contains('already') || msg.contains('no longer available')) {
        widget.onDone(true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Already claimed — another coach accepted this booking.'),
          ),
        );
        return;
      }
      setState(() {
        _isBusy = false;
        _statusError = e.toString().replaceFirst('AuthException: ', '');
      });
    }
  }

  Future<void> _handlePass() async {
    if (_isBusy) return;
    HapticFeedback.selectionClick();
    setState(() => _isBusy = true);
    await SirenAlertService.instance.stopSiren(bookingId: widget.request.bookingId);
    try {
      await BookingService.instance.respondFixedPlanBroadcastBooking(
        bookingId: widget.request.bookingId,
        action: 'DECLINE',
        trainerId: widget.trainerId,
      );
    } catch (_) {}
    if (mounted) widget.onDone(true);
  }

  Future<void> _toggleMute() async {
    setState(() => _muted = true);
    await SirenAlertService.instance.muteSiren();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final dateStr =
        '${r.sessionDate.day.toString().padLeft(2, '0')}/${r.sessionDate.month.toString().padLeft(2, '0')}/${r.sessionDate.year}';

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.darkOverlayStyle,
      child: PopScope(
        canPop: false,
        child: Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.45),
              radius: 1.05,
              colors: [
                Color(0xFF1A2A12),
                Color(0xFF0B0B0F),
                Color(0xFF07070A),
              ],
            ),
          ),
          child: Material(
            color: Colors.transparent,
            child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 24),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFDC2626),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Iconsax.flash_1, size: 14, color: Colors.white),
                            SizedBox(width: 6),
                            Text(
                              'NEW BOOKING ALERT',
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _muted ? null : _toggleMute,
                        icon: Icon(
                          _muted ? Iconsax.volume_slash : Iconsax.volume_high,
                          size: 18,
                          color: _muted ? Colors.white38 : Colors.white,
                        ),
                        label: Text(
                          _muted ? 'Muted' : 'Mute',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            color: _muted ? Colors.white38 : Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  AnimatedBuilder(
                    animation: _ringController,
                    builder: (_, child) {
                      final t = _ringController.value;
                      final glow = 0.25 + (t * 0.45);
                      return SizedBox(
                        width: 196,
                        height: 196,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            // Outer pulsing radar ring
                            Container(
                              width: 140 + (t * 56),
                              height: 140 + (t * 56),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppTheme.accentLime.withValues(alpha: (1 - t) * 0.50),
                                  width: 2.2,
                                ),
                              ),
                            ),
                            // Inner pulsing radar ring
                            Container(
                              width: 128 + (t * 32),
                              height: 128 + (t * 32),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppTheme.accentLime.withValues(alpha: (1 - t * 0.6) * 0.40),
                                  width: 1.6,
                                ),
                              ),
                            ),
                            // Core glowing price badge
                            Container(
                              width: 128,
                              height: 128,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF141812),
                                border: Border.all(
                                  color: AppTheme.accentLime,
                                  width: 3.2,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppTheme.accentLime.withValues(alpha: glow),
                                    blurRadius: 42,
                                    spreadRadius: 8,
                                  ),
                                ],
                              ),
                              child: child,
                            ),
                          ],
                        ),
                      );
                    },
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          'PLAN PRICE',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Colors.white60,
                            letterSpacing: 1.0,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '₹${r.packagePrice}',
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.accentLime,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFF141419),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFF2B2B35)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                r.packageName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1C1C23),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                r.planDurationLabel,
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.accentLime,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${r.sessionsCount} session${r.sessionsCount == 1 ? '' : 's'} • $dateStr • ${r.startTime} - ${r.endTime}',
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 12.5,
                            color: Colors.white60,
                          ),
                        ),
                        const Divider(color: Color(0xFF2B2B35), height: 22),
                        Row(
                          children: [
                            const Icon(Iconsax.user, size: 17, color: AppTheme.accentLime),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                r.displayClientName,
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF27272F),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                r.displayClientGender,
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Iconsax.location, size: 17, color: AppTheme.accentLime),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                r.displayAddress,
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                  color: Colors.white,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (r.notes != null && r.notes!.trim().isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            'Note: ${r.notes!.trim()}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 12,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (_statusError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _statusError!,
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 12.5,
                        color: Color(0xFFFCA5A5),
                      ),
                    ),
                  ],
                  const Spacer(),
                  Row(
                    children: [
                      Expanded(
                        child: ApplePressScale(
                          child: SizedBox(
                            height: 56,
                            child: OutlinedButton(
                              onPressed: _isBusy ? null : _handlePass,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Color(0xFF3F3F46)),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              child: const Text(
                                'PASS',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        flex: 2,
                        child: ApplePressScale(
                          child: SizedBox(
                            height: 56,
                            child: ElevatedButton(
                              onPressed: _isBusy ? null : _handleAccept,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.accentLime,
                                foregroundColor: kDark,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                elevation: 0,
                              ),
                              child: _isBusy
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.5,
                                        color: kDark,
                                      ),
                                    )
                                  : Text(
                                      AuthConfig.onlinePaymentsEnabled
                                          ? 'ACCEPT NOW'
                                          : 'ACCEPT & CONFIRM',
                                      style: const TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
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
      ),
    );
  }
}
