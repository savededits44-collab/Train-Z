import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import '../../../../services/flexible_booking_service.dart';
import '../../../../shared/models/flexible_booking_models.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';

/// Live status screen for a flexible multi-date booking.
/// Handles Pending, Accepted (awaiting payment + live countdown + Razorpay checkout),
/// Confirmed, Declined, Expired, Completed, Cancelled, per-session cancellation,
/// completion confirmation, and verified ratings/reviews.
class ClientFlexibleBookingStatusScreen extends StatefulWidget {
  final String bookingId;
  const ClientFlexibleBookingStatusScreen({super.key, required this.bookingId});

  @override
  State<ClientFlexibleBookingStatusScreen> createState() =>
      _ClientFlexibleBookingStatusScreenState();
}

class _ClientFlexibleBookingStatusScreenState
    extends State<ClientFlexibleBookingStatusScreen> {
  final _service = FlexibleBookingService.instance;
  Razorpay? _razorpay;
  Timer? _ticker;
  String? _activePaymentDocId;
  String? _activeOrderId;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    _razorpay = Razorpay();
    _razorpay!.on(Razorpay.EVENT_PAYMENT_SUCCESS, _onPaymentSuccess);
    _razorpay!.on(Razorpay.EVENT_PAYMENT_ERROR, _onPaymentError);
    _razorpay!.on(Razorpay.EVENT_EXTERNAL_WALLET, (_) {});
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _razorpay?.clear();
    super.dispose();
  }

  String _formatCountdown(DateTime? target) {
    if (target == null) return '';
    final diff = target.difference(DateTime.now());
    if (diff.isNegative) return 'Expired';
    final h = diff.inHours;
    final m = diff.inMinutes.remainder(60);
    final s = diff.inSeconds.remainder(60);
    if (h > 0) return '${h}h ${m}m left';
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')} left';
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg, style: const TextStyle(fontFamily: 'Outfit')),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _startPayment(FlexibleBookingModel booking) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final order = await _service.createRazorpayOrder(bookingId: booking.id);
      _activePaymentDocId = order['paymentDocId']?.toString();
      _activeOrderId = order['orderId']?.toString();
      final user = FirebaseAuth.instance.currentUser;

      _razorpay!.open({
        'key': order['keyId'],
        'amount': order['amount'],
        'name': 'TRAIN Z',
        'description':
            '${booking.sessionsCount} session(s) with ${booking.trainerName ?? 'Trainer'}',
        'order_id': _activeOrderId,
        'prefill': {
          'name': booking.clientName,
          'email': user?.email ?? '',
        },
        'theme': {'color': '#111111'},
      });
    } catch (e) {
      _toast('Could not start payment: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _onPaymentSuccess(PaymentSuccessResponse response) async {
    if (_activePaymentDocId == null || _activeOrderId == null) return;
    setState(() => _busy = true);
    try {
      await _service.verifyRazorpayPayment(
        paymentDocId: _activePaymentDocId!,
        razorpayOrderId: response.orderId ?? _activeOrderId!,
        razorpayPaymentId: response.paymentId ?? '',
        razorpaySignature: response.signature ?? '',
      );
      HapticFeedback.mediumImpact();
      _toast('Payment verified! Your booking is confirmed.');
    } catch (e) {
      _toast('Payment verification failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _onPaymentError(PaymentFailureResponse response) {
    _toast('Payment not completed (${response.message ?? 'cancelled'}). You can retry before the hold expires.');
  }

  Future<void> _cancelWholeOrSession(
    FlexibleBookingModel booking, {
    BookingSessionModel? session,
  }) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          session == null ? 'Cancel Booking?' : 'Cancel Session?',
          style: const TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600),
        ),
        content: Text(
          session == null
              ? 'No payment has been charged yet. Your request and slot holds will be released.'
              : 'Full refund if cancelled more than 24 hours before the session start. No refund within 24 hours.',
          style: const TextStyle(fontFamily: 'Outfit', fontSize: 13, color: Color(0xFF555555)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep', style: TextStyle(fontFamily: 'Outfit', color: kGrey)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            child: const Text('Cancel', style: TextStyle(fontFamily: 'Outfit', color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _busy = true);
    try {
      final res = await _service.cancelSession(
        bookingId: booking.id,
        sessionId: session?.id,
      );
      final refund = (res['refundAmount'] as num?)?.toInt() ?? 0;
      _toast(refund > 0
          ? 'Cancelled. Refund of ₹$refund initiated.'
          : 'Cancelled successfully.');
    } catch (e) {
      _toast('Cancel failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmSession(BookingSessionModel session) async {
    setState(() => _busy = true);
    try {
      await _service.confirmSessionByClient(
        bookingId: session.bookingId,
        sessionId: session.id,
      );
      HapticFeedback.mediumImpact();
      _toast('Session confirmed! You can now rate your trainer.');
    } catch (e) {
      _toast('Failed to confirm: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openReviewDialog(BookingSessionModel session) async {
    double rating = 5;
    final commentCtrl = TextEditingController();
    final submit = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text(
            'Rate your session',
            style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(5, (i) {
                  final star = i + 1;
                  return IconButton(
                    icon: Icon(
                      Icons.star_rounded,
                      size: 32,
                      color: star <= rating
                          ? const Color(0xFFF59E0B)
                          : const Color(0xFFE5E7EB),
                    ),
                    onPressed: () => setModalState(() => rating = star.toDouble()),
                  );
                }),
              ),
              TextField(
                controller: commentCtrl,
                maxLines: 3,
                style: const TextStyle(fontFamily: 'Outfit', fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'Share how the session went...',
                  filled: true,
                  fillColor: kField,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Later', style: TextStyle(fontFamily: 'Outfit', color: kGrey)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: kDark),
              child: const Text('Submit', style: TextStyle(fontFamily: 'Outfit', color: kLime)),
            ),
          ],
        ),
      ),
    );
    if (submit != true) {
      commentCtrl.dispose();
      return;
    }

    setState(() => _busy = true);
    try {
      await _service.submitReview(
        bookingId: session.bookingId,
        sessionId: session.id,
        rating: rating,
        comment: commentCtrl.text.trim(),
      );
      _toast('Thank you for your review!');
    } catch (e) {
      _toast('Could not submit review: $e');
    } finally {
      commentCtrl.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'CONFIRMED':
      case 'COMPLETED':
        return const Color(0xFF16A34A);
      case 'ACCEPTED_AWAITING_PAYMENT':
        return const Color(0xFFD97706);
      case 'DECLINED':
      case 'EXPIRED':
      case 'CANCELLED':
        return const Color(0xFFDC2626);
      default:
        return kDark;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Iconsax.arrow_left, color: kDark),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text(
          'Booking Status',
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: kDark,
          ),
        ),
        centerTitle: true,
      ),
      body: StreamBuilder<FlexibleBookingModel?>(
        stream: _service.streamBooking(widget.bookingId),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: kDark, strokeWidth: 2),
            );
          }
          if (snap.hasError) {
            return Center(
              child: Text('Error loading booking: ${snap.error}',
                  style: const TextStyle(fontFamily: 'Outfit')),
            );
          }
          final booking = snap.data;
          if (booking == null) {
            return const Center(
              child: Text('Booking not found.',
                  style: TextStyle(fontFamily: 'Outfit', color: kGrey)),
            );
          }

          final color = _statusColor(booking.status);
          final countdown = booking.status == 'ACCEPTED_AWAITING_PAYMENT'
              ? _formatCountdown(booking.paymentDueAt)
              : booking.status == 'PENDING'
                  ? _formatCountdown(booking.requestExpiresAt)
                  : '';

          return ListView(
            padding: const EdgeInsets.all(20),
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            children: [
              // Status Hero Card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: kDark,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            booking.statusLabel.toUpperCase(),
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: color == kDark ? kLime : color,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (countdown.isNotEmpty)
                          Text(
                            countdown,
                            style: const TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: kLime,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      booking.trainerName?.isNotEmpty == true
                          ? booking.trainerName!
                          : booking.bookingMode == 'QUICK_MATCH'
                              ? 'Matching you with top trainers...'
                              : 'Waiting for trainer response',
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${booking.goal} · ${booking.gymName}',
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 13,
                        color: Colors.white70,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${booking.sessionsCount} session(s)',
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 12.5,
                            color: Colors.white70,
                          ),
                        ),
                        Text(
                          booking.totalPrice != null
                              ? '₹${booking.totalPrice}'
                              : '₹${booking.estimatedMinTotal}–₹${booking.estimatedMaxTotal}',
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: kLime,
                          ),
                        ),
                      ],
                    ),
                    if (booking.status == 'ACCEPTED_AWAITING_PAYMENT') ...[
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: ElevatedButton(
                          onPressed: _busy ? null : () => _startPayment(booking),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: kLime,
                            foregroundColor: kDark,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: _busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: kDark),
                                )
                              : Text(
                                  'Pay ₹${booking.totalPrice ?? 0} Now',
                                  style: const TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: kDark,
                                  ),
                                ),
                        ),
                      ),
                    ],
                    if (booking.status == 'PENDING' ||
                        booking.status == 'ACCEPTED_AWAITING_PAYMENT') ...[
                      const SizedBox(height: 8),
                      Center(
                        child: TextButton(
                          onPressed: _busy
                              ? null
                              : () => _cancelWholeOrSession(booking),
                          child: const Text(
                            'Cancel Request',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 12.5,
                              color: Colors.white60,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 22),
              const Text(
                'SESSIONS',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                  color: kGrey,
                ),
              ),
              const SizedBox(height: 10),

              StreamBuilder<List<BookingSessionModel>>(
                stream: _service.streamBookingSessions(booking.id),
                builder: (context, sSnap) {
                  if (sSnap.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.all(20),
                      child: Center(
                        child: CircularProgressIndicator(
                            color: kDark, strokeWidth: 2),
                      ),
                    );
                  }
                  final sessions = sSnap.data ?? const [];
                  if (sessions.isEmpty) {
                    return const Text(
                      'No session dates found.',
                      style: TextStyle(fontFamily: 'Outfit', color: kGrey),
                    );
                  }

                  return Column(
                    children: List.generate(sessions.length, (i) {
                      final s = sessions[i];
                      return AppleEntrance(
                        index: i,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFAFAFA),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: kBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      s.slot.displayDate,
                                      style: const TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w600,
                                        color: kDark,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: kBorder),
                                    ),
                                    child: Text(
                                      s.statusLabel,
                                      style: const TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: kDark,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${s.slot.displayTimeRange} · ${s.gymName}',
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 12,
                                  color: kGrey,
                                ),
                              ),
                              if (s.refundAmount != null && s.refundAmount! > 0) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'Refund: ₹${s.refundAmount} (${s.refundStatus ?? 'INITIATED'})',
                                  style: const TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF16A34A),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                children: [
                                  if (s.status == 'CONFIRMED')
                                    OutlinedButton(
                                      onPressed: _busy
                                          ? null
                                          : () => _cancelWholeOrSession(
                                                booking,
                                                session: s,
                                              ),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor:
                                            const Color(0xFFDC2626),
                                        side: const BorderSide(
                                            color: Color(0xFFFECACA)),
                                        minimumSize: const Size(0, 34),
                                      ),
                                      child: const Text('Cancel',
                                          style: TextStyle(
                                              fontFamily: 'Outfit',
                                              fontSize: 12)),
                                    ),
                                  if (s.status == 'TRAINER_MARKED_COMPLETE')
                                    ElevatedButton(
                                      onPressed: _busy
                                          ? null
                                          : () => _confirmSession(s),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: kLime,
                                        foregroundColor: kDark,
                                        elevation: 0,
                                        minimumSize: const Size(0, 34),
                                      ),
                                      child: const Text('Confirm Completed',
                                          style: TextStyle(
                                              fontFamily: 'Outfit',
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700)),
                                    ),
                                  if (s.status == 'COMPLETED' &&
                                      !s.reviewSubmitted)
                                    ElevatedButton(
                                      onPressed: _busy
                                          ? null
                                          : () => _openReviewDialog(s),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: kDark,
                                        foregroundColor: kLime,
                                        elevation: 0,
                                        minimumSize: const Size(0, 34),
                                      ),
                                      child: const Text('Rate & Review',
                                          style: TextStyle(
                                              fontFamily: 'Outfit',
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600)),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}
