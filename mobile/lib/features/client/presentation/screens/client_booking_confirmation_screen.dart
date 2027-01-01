import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../core/config/auth_config.dart';
import '../../../../services/booking_service.dart';
import '../../../../services/credit_service.dart';
import '../../../../services/firestore_service.dart';
import '../../../../services/notification_service.dart';
import '../../../../services/siren_alert_service.dart';
import '../../../../shared/models/booking_model.dart';
import '../../../../shared/models/session_credit_model.dart';
import '../../../../shared/models/trainer_profile_model.dart';
import '../../../../shared/models/training_plan_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/design_system.dart';
import 'client_home_screen.dart';
import 'client_payment_screen.dart';

/// Screen displaying the temporary reservation status or final confirmed booking.
/// For pending payments: clearly explains the booking is NOT yet confirmed,
/// shows 15-minute countdown timer, preparation hook for payment module, and slot cancellation.
/// For confirmed bookings: displays booking details, verified credentials, and navigation to bookings.
class ClientBookingConfirmationScreen extends StatefulWidget {
  final BookingModel booking;
  final TrainerDisplayModel? trainer;
  final TrainingPlanModel? plan;

  const ClientBookingConfirmationScreen({
    super.key,
    required this.booking,
    this.trainer,
    this.plan,
  });

  @override
  State<ClientBookingConfirmationScreen> createState() => _ClientBookingConfirmationScreenState();
}

class _ClientBookingConfirmationScreenState extends State<ClientBookingConfirmationScreen> {
  final _firestoreService = FirestoreService();
  late BookingModel _currentBooking;
  StreamSubscription<List<BookingModel>>? _streamSubscription;
  StreamSubscription<BookingModel?>? _remoteBookingSub;
  Timer? _countdownTimer;
  int _secondsLeft = 900; // 15 mins default
  bool _isCancelling = false;
  bool _isConfirmingWithCredit = false;
  String? _statusMessage;

  TrainerDisplayModel get effectiveTrainer {
    if (widget.trainer != null) return widget.trainer!;
    return TrainerDisplayModel(
      profile: TrainerProfileModel(
        uid: _currentBooking.trainerId,
        fullName: _currentBooking.displayTrainerName,
        primaryGymName: _currentBooking.displayGymName,
        photoUrl: _currentBooking.trainerPhotoUrl,
      ),
      uid: _currentBooking.trainerId,
      displayName: _currentBooking.displayTrainerName,
      photoUrl: _currentBooking.trainerPhotoUrl,
      gender: _currentBooking.trainerGender,
      specialties: [_currentBooking.displayWorkoutType],
      experienceYears: 5.0,
      ratingAvg: 5.0,
      totalReviews: 12,
      hourlyRate: 1500,
      hasAvailableSlots: true,
      trainingGoals: ['Strength', 'Fitness'],
      certifications: ['Certified Commercial Gym Trainer'],
    );
  }

  TrainingPlanModel get effectivePlan {
    if (widget.plan != null) return widget.plan!;
    return TrainingPlanModel(
      id: _currentBooking.resolvedPackageId,
      title: _currentBooking.resolvedPackageName,
      description: 'Personal commercial gym training package',
      sessionsCount: _currentBooking.resolvedTotalSessions > 0 ? _currentBooking.resolvedTotalSessions : 12,
      validityDays: _currentBooking.resolvedTotalDays > 0 ? _currentBooking.resolvedTotalDays : 60,
      price: _currentBooking.packagePrice ?? 10799,
      isApproved: true,
      approvalStatus: PackageApprovalStatus.approved,
    );
  }

  @override
  void initState() {
    super.initState();
    _currentBooking = widget.booking;
    if (_currentBooking.status == BookingStatus.reserved) {
      _secondsLeft = _currentBooking.secondsRemaining > 0 ? _currentBooking.secondsRemaining : 900;
      _startCountdown();
    }

    // Live reactive listener for trainer acceptance / assignment / rejection
    void handleUpdated(BookingModel match) {
      if (!mounted) return;
      final changed = match.status != _currentBooking.status ||
          match.paymentStatus != _currentBooking.paymentStatus ||
          match.trainerId != _currentBooking.trainerId ||
          match.trainerName != _currentBooking.trainerName ||
          match.trainerPhotoUrl != _currentBooking.trainerPhotoUrl ||
          match.trainerGender != _currentBooking.trainerGender;
      if (!changed) return;
      final wasPending = _currentBooking.status == BookingStatus.pending;
      setState(() {
        _currentBooking = match;
        if (wasPending && match.status == BookingStatus.reserved) {
          _secondsLeft =
              match.secondsRemaining > 0 ? match.secondsRemaining : 900;
          _startCountdown();
        }
        if (match.status == BookingStatus.confirmed) {
          _countdownTimer?.cancel();
          if (wasPending) {
            SirenAlertService.instance.showBookingConfirmedNotification(
              bookingId: match.id,
              trainerName: match.displayTrainerName,
              planName: match.resolvedPackageName,
            );
          }
        }
      });
    }

    _streamSubscription = BookingService.instance.streamBookings.listen((bookings) {
      for (final b in bookings) {
        if (b.id == _currentBooking.id) {
          handleUpdated(b);
          break;
        }
      }
    });

    _remoteBookingSub = _firestoreService.streamBooking(_currentBooking.id).listen(
      (match) {
        if (match != null) handleUpdated(match);
      },
    );
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_secondsLeft <= 1) {
        timer.cancel();
        setState(() {
          _secondsLeft = 0;
          _currentBooking = _currentBooking.copyWith(
            status: BookingStatus.expired,
            paymentStatus: PaymentStatus.failed,
          );
        });
      } else {
        setState(() => _secondsLeft--);
      }
    });
  }

  @override
  void dispose() {
    _streamSubscription?.cancel();
    _remoteBookingSub?.cancel();
    _countdownTimer?.cancel();
    super.dispose();
  }

  String get _formattedCountdown {
    final mins = _secondsLeft ~/ 60;
    final secs = _secondsLeft % 60;
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  /// Opens Razorpay checkout or confirms Pay-After-Session when online payments are off
  Future<void> _handleProceedToPayment() async {
    HapticFeedback.mediumImpact();
    if (!AuthConfig.onlinePaymentsEnabled) {
      await _handleConfirmPayAfterSession();
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ClientPaymentScreen(
          plan: effectivePlan,
          trainer: effectiveTrainer,
          booking: _currentBooking,
          clientId: _currentBooking.clientId,
          clientName: _currentBooking.clientName ?? 'TRAIN Z Athlete',
          clientPhone: _currentBooking.clientPhone ?? '+91 98201 54321',
        ),
      ),
    );
  }

  Future<void> _handleConfirmPayAfterSession() async {
    if (_isConfirmingWithCredit || _isCancelling) return;
    setState(() {
      _isConfirmingWithCredit = true;
      _statusMessage = null;
    });
    try {
      final confirmed = await BookingService.instance.confirmBookingPayAfterSession(
        bookingId: _currentBooking.id,
      );
      if (!mounted) return;
      _countdownTimer?.cancel();
      setState(() {
        _currentBooking = confirmed;
        _isConfirmingWithCredit = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isConfirmingWithCredit = false;
        _statusMessage = 'Could not confirm booking: $e';
      });
    }
  }

  /// Confirms the reserved slot immediately using an existing session credit
  Future<void> _handleConfirmWithCredit() async {
    if (_isConfirmingWithCredit || _isCancelling) return;
    setState(() {
      _isConfirmingWithCredit = true;
      _statusMessage = null;
    });
    HapticFeedback.mediumImpact();

    try {
      final txId = await CreditService.instance.reserveCreditForBooking(
        clientId: _currentBooking.clientId,
        bookingId: _currentBooking.id,
      );

      final confirmed = await _firestoreService.confirmBookingPayment(
        bookingId: _currentBooking.id,
        paymentTransactionId: 'CREDIT_$txId',
      );

      try {
        await NotificationService.instance.sendNotification(
          userId: _currentBooking.clientId,
          title: 'Session Confirmed! 📅',
          body: 'Your 60-minute training session on ${_currentBooking.formattedDate} at ${_currentBooking.startTime} with ${_currentBooking.displayTrainerName} is confirmed.',
          type: 'BOOKING_CONFIRMED',
          relatedId: _currentBooking.id,
        );
      } catch (_) {}

      if (!mounted) return;
      _countdownTimer?.cancel();
      setState(() {
        _currentBooking = confirmed;
        _isConfirmingWithCredit = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isConfirmingWithCredit = false;
        _statusMessage = 'Failed to confirm booking with credit: $e';
      });
    }
  }

  /// Releases the temporary slot reservation immediately if client cancels or backs out
  Future<void> _handleCancelReservation() async {
    final shouldCancel = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Cancel Reservation?', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600)),
        content: const Text(
          'Releasing this reservation will free up the time slot for other athletes.',
          style: TextStyle(fontFamily: 'Outfit', fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Slot', style: TextStyle(fontFamily: 'Outfit', color: kDark)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              elevation: 0,
            ),
            child: const Text('Release Slot', style: TextStyle(fontFamily: 'Outfit', color: Colors.white)),
          ),
        ],
      ),
    );

    if (shouldCancel != true) return;

    setState(() => _isCancelling = true);
    HapticFeedback.mediumImpact();

    try {
      await _firestoreService.releaseBookingReservation(
        bookingId: _currentBooking.id,
        reason: 'USER_CANCELLED',
      );

      if (!mounted) return;
      _countdownTimer?.cancel();
      Navigator.pop(context); // Return to scheduling screen
    } catch (e) {
      if (!mounted) return;
      setState(() => _isCancelling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final w = MediaQuery.of(context).size.width;
    final hPad = (w * 0.05).clamp(16.0, 24.0);
    final isConfirmed = _currentBooking.status == BookingStatus.confirmed &&
        (_currentBooking.paymentStatus == PaymentStatus.completed ||
            _currentBooking.paymentStatus == PaymentStatus.payAfterSession ||
            !AuthConfig.onlinePaymentsEnabled);
    final isPending = _currentBooking.status == BookingStatus.pending;
    final isReserved = _currentBooking.status == BookingStatus.reserved;
    final isRejected = _currentBooking.status == BookingStatus.rejected;
    final isExpired = _currentBooking.status == BookingStatus.expired || (isReserved && _secondsLeft == 0);

    return PopScope(
      canPop: isConfirmed || isPending,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleCancelReservation();
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF8F9FA),
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.close, size: 20, color: kDark),
            onPressed: () {
              if (isConfirmed || isPending) {
                Navigator.popUntil(context, (route) => route.isFirst);
              } else {
                _handleCancelReservation();
              }
            },
          ),
          title: Text(
            isConfirmed
                ? 'Booking Confirmed'
                : isPending
                    ? (_currentBooking.isAwaitingTrainerAssignment
                        ? 'Finding a Coach'
                        : 'Booking Requested')
                    : isReserved
                        ? (AuthConfig.onlinePaymentsEnabled
                            ? 'Coach Assigned · Pay Now'
                            : 'Coach Assigned · Confirm')
                        : isRejected
                            ? 'Request Declined'
                            : (AuthConfig.onlinePaymentsEnabled
                                ? 'Checkout & Hold'
                                : 'Booking Hold'),
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (18.0 * sf).clamp(16.0, 21.0),
              fontWeight: FontWeight.w600,
              color: kDark,
            ),
          ),
          centerTitle: true,
        ),
        body: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── 1. STATUS HEADER CARD ──
              if (isConfirmed)
                _buildConfirmedHeader(sf)
              else if (isRejected)
                _buildRejectedHeader(sf)
              else if (isExpired)
                _buildExpiredHeader(sf)
              else if (isReserved)
                _buildPendingPaymentHeader(sf)
              else
                _buildPendingRequestHeader(sf),

              const SizedBox(height: 20),

              // ── 2. BOOKING DETAILS CARD ──
              _buildBookingDetailsCard(sf, isConfirmed, isPending, isReserved, isRejected),

              const SizedBox(height: 20),

              // ── 3. TRAINING PACKAGE & PRICING CARD ──
              _buildPackagePricingCard(sf),

              const SizedBox(height: 20),

              // ── 4. LOCATION & PRIVACY CARD ──
              _buildLocationInfoCard(sf),

              if (_statusMessage != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFCA5A5)),
                  ),
                  child: Text(
                    _statusMessage!,
                    style: const TextStyle(fontFamily: 'Outfit', fontSize: 12, color: Color(0xFFB91C1C)),
                  ),
                ),
              ],
            ],
          ),
        ),
        // ── BOTTOM ACTION BAR ──
        bottomNavigationBar: ResponsiveBottomBar(
          backgroundColor: Colors.white,
          topPadding: 12,
          bottomMinPadding: 10,
          child: isConfirmed
                ? Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () {
                            Navigator.pushAndRemoveUntil(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const ClientHomeScreen(initialTab: 0),
                              ),
                              (r) => false,
                            );
                          },
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Color(0xFFE5E5E5)),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          child: const Text('Home Dashboard', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w500, color: kDark)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton(
                          onPressed: () {
                            Navigator.pushAndRemoveUntil(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const ClientHomeScreen(initialTab: 2),
                              ),
                              (r) => false,
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: kDark,
                            foregroundColor: kLime,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            elevation: 0,
                          ),
                          child: const Text('View in My Bookings', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w500, color: kLime)),
                        ),
                      ),
                    ],
                  )
                : isPending
                    ? Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () {
                                Navigator.pushAndRemoveUntil(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const ClientHomeScreen(initialTab: 2),
                                  ),
                                  (r) => false,
                                );
                              },
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: Color(0xFFE5E5E5)),
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              child: const Text('My Bookings', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w500, color: kDark)),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton(
                              onPressed: () {
                                Navigator.pushAndRemoveUntil(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const ClientHomeScreen(initialTab: 0),
                                  ),
                                  (r) => false,
                                );
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: kDark,
                                foregroundColor: kLime,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                elevation: 0,
                              ),
                              child: const Text('Home Dashboard', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w500, color: kLime)),
                            ),
                          ),
                        ],
                      )
                : (isExpired || isRejected)
                    ? SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () => Navigator.pop(context),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: kDark,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          child: const Text('Choose Another Slot / Coach', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w500)),
                        ),
                      )
                    : StreamBuilder<SessionCreditModel?>(
                        stream: CreditService.instance.streamClientCredits(_currentBooking.clientId),
                        builder: (context, creditSnap) {
                          final creditModel = creditSnap.data;
                          final hasCredit = creditModel != null && creditModel.availableBalance >= 1;

                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (hasCredit) ...[
                                SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton(
                                    onPressed: (_isCancelling || _isConfirmingWithCredit) ? null : _handleConfirmWithCredit,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: kLime,
                                      foregroundColor: kDark,
                                      padding: const EdgeInsets.symmetric(vertical: 16),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                      elevation: 0,
                                    ),
                                    child: _isConfirmingWithCredit
                                        ? const SizedBox(
                                            width: 20,
                                            height: 20,
                                            child: CircularProgressIndicator(strokeWidth: 2, color: kDark),
                                          )
                                        : Row(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            children: [
                                              const Icon(Iconsax.ticket, size: 18, color: kDark),
                                              const SizedBox(width: 8),
                                              Flexible(
                                                child: Text(
                                                  'Confirm with 1 Credit (${creditModel.availableBalance} Available)',
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontFamily: 'Outfit',
                                                    fontSize: (14.0 * sf).clamp(12.0, 16.0),
                                                    fontWeight: FontWeight.w600,
                                                    color: kDark,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                  ),
                                ),
                                if (AuthConfig.onlinePaymentsEnabled) ...[
                                  const SizedBox(height: 8),
                                  SizedBox(
                                    width: double.infinity,
                                    child: OutlinedButton(
                                      onPressed: (_isCancelling || _isConfirmingWithCredit) ? null : _handleProceedToPayment,
                                      style: OutlinedButton.styleFrom(
                                        side: const BorderSide(color: Color(0xFFD1D5DB)),
                                        padding: const EdgeInsets.symmetric(vertical: 12),
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                      ),
                                      child: Text(
                                        'Pay ₹${effectivePlan.price} Online Instead',
                                        style: const TextStyle(fontFamily: 'Outfit', fontSize: 13, fontWeight: FontWeight.w500, color: kDark),
                                      ),
                                    ),
                                  ),
                                ],
                              ] else ...[
                                SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton(
                                    onPressed: (_isCancelling || _isConfirmingWithCredit) ? null : _handleProceedToPayment,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: kDark,
                                      foregroundColor: kLime,
                                      padding: const EdgeInsets.symmetric(vertical: 16),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                      elevation: 0,
                                    ),
                                    child: _isConfirmingWithCredit
                                        ? const SizedBox(
                                            width: 20,
                                            height: 20,
                                            child: CircularProgressIndicator(strokeWidth: 2, color: kLime),
                                          )
                                        : Row(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            children: [
                                              Icon(
                                                AuthConfig.onlinePaymentsEnabled
                                                    ? Iconsax.card_tick
                                                    : Iconsax.tick_circle,
                                                size: 18,
                                                color: kLime,
                                              ),
                                              const SizedBox(width: 8),
                                              Flexible(
                                                child: Text(
                                                  AuthConfig.onlinePaymentsEnabled
                                                      ? 'Pay ₹${effectivePlan.price} & Confirm'
                                                      : 'Confirm Booking (Pay After Session)',
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontFamily: 'Outfit',
                                                    fontSize: (14.5 * sf).clamp(13.0, 16.5),
                                                    fontWeight: FontWeight.w600,
                                                    color: kLime,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 8),
                              TextButton(
                                onPressed: (_isCancelling || _isConfirmingWithCredit) ? null : _handleCancelReservation,
                                child: _isCancelling
                                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                    : const Text(
                                        'Cancel & Release Slot',
                                        style: TextStyle(fontFamily: 'Outfit', fontSize: 12, color: Color(0xFFDC2626), fontWeight: FontWeight.w600),
                                      ),
                              ),
                            ],
                          );
                        },
                      ),
          ),
      ),
    );
  }

  // ── Pending Request Banner ──
  Widget _buildPendingRequestHeader(double sf) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(
              color: kDark,
              shape: BoxShape.circle,
            ),
            child: const Icon(Iconsax.clock, size: 24, color: kLime),
          ),
          const SizedBox(height: 12),
          Text(
            _currentBooking.isAwaitingTrainerAssignment
                ? 'Request Sent to All Coaches'
                : 'Booking Request Sent',
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (18.0 * sf).clamp(16.0, 21.0),
              fontWeight: FontWeight.w700,
              color: kDark,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _currentBooking.isAwaitingTrainerAssignment
                ? (AuthConfig.onlinePaymentsEnabled
                    ? 'Notified ${_currentBooking.notifiedCount != null && _currentBooking.notifiedCount! > 0 ? "${_currentBooking.notifiedCount} approved coaches" : "all approved coaches"} in your city. The first coach who accepts gets assigned automatically — you pay only after they accept.'
                    : 'Notified ${_currentBooking.notifiedCount != null && _currentBooking.notifiedCount! > 0 ? "${_currentBooking.notifiedCount} approved coaches" : "all approved coaches"} in your city. Once a coach accepts, your booking is confirmed automatically — no extra confirmation needed!')
                : (AuthConfig.onlinePaymentsEnabled
                    ? 'Waiting for Coach ${effectiveTrainer.displayName} to accept your session request at ${_currentBooking.displayGymName}.\n\nOnce accepted, your 15-minute checkout hold begins. No payment has been charged yet.'
                    : 'Waiting for Coach ${effectiveTrainer.displayName} to accept your session request at ${_currentBooking.displayGymName}.\n\nOnce accepted, your booking is confirmed automatically.'),
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (11.5 * sf).clamp(10.5, 13.0),
              color: const Color(0xFF4B5563),
              height: 1.4,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFD1D5DB)),
            ),
            child: Text(
              'REQUEST ID: ${_currentBooking.id.toUpperCase()}',
              style: const TextStyle(
                fontFamily: 'Outfit',
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF374151),
                letterSpacing: 0.6,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Rejected / Declined Request Header ──
  Widget _buildRejectedHeader(double sf) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFFCA5A5)),
      ),
      child: Column(
        children: [
          const Icon(Iconsax.close_circle, size: 32, color: Color(0xFFDC2626)),
          const SizedBox(height: 8),
          const Text(
            'Session Request Declined',
            style: TextStyle(fontFamily: 'Outfit', fontSize: 18, fontWeight: FontWeight.w600, color: Color(0xFF991B1B)),
          ),
          const SizedBox(height: 4),
          Text(
            _currentBooking.cancellationReason ?? 'Coach was unable to accommodate this session. No charge was made.',
            style: const TextStyle(fontFamily: 'Outfit', fontSize: 11.5, color: Color(0xFF7F1D1D)),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  // ── Confirmed Booking Banner ──
  Widget _buildConfirmedHeader(double sf) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F9F2),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFBBF7D0)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(
              color: Color(0xFF16A34A),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.check, size: 28, color: Colors.white),
          ),
          const SizedBox(height: 12),
          Text(
            'Booking Confirmed!',
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (20.0 * sf).clamp(18.0, 24.0),
              fontWeight: FontWeight.w600,
              color: const Color(0xFF14532D),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _currentBooking.paymentStatus == PaymentStatus.payAfterSession
                ? 'Slot confirmed! Your coach is notified. Pay ₹${effectivePlan.price} directly after your session.'
                : 'Payment verified. Your trainer is notified & scheduled.',
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (11.5 * sf).clamp(10.5, 13.0),
              color: const Color(0xFF166534),
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFBBF7D0)),
            ),
            child: Text(
              'REF: ${_currentBooking.id.toUpperCase()}',
              style: const TextStyle(
                fontFamily: 'Outfit',
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: Color(0xFF15803D),
                letterSpacing: 0.8,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Pending Payment Banner with Countdown ──
  Widget _buildPendingPaymentHeader(double sf) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFD97706),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'SLOT TEMPORARILY RESERVED',
                  style: TextStyle(fontFamily: 'Outfit', fontSize: 9.5, fontWeight: FontWeight.w600, color: Colors.white),
                ),
              ),
              Row(
                children: [
                  const Icon(Icons.timer_outlined, size: 16, color: Color(0xFFB45309)),
                  const SizedBox(width: 4),
                  Text(
                    _formattedCountdown,
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFB45309),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            AuthConfig.onlinePaymentsEnabled
                ? 'Coach Accepted! Complete Payment'
                : 'Coach Accepted! Confirm Slot',
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (17.0 * sf).clamp(15.0, 20.0),
              fontWeight: FontWeight.w600,
              color: const Color(0xFF92400E),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            AuthConfig.onlinePaymentsEnabled
                ? 'Your time slot is held for 15 minutes. Complete payment to confirm the appointment. If unpaid, the slot automatically releases.'
                : 'Your time slot is held for 15 minutes. Tap below to confirm your booking and share your exact address — pay ₹${effectivePlan.price} directly after your session.',
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (11.0 * sf).clamp(10.0, 12.5),
              color: const Color(0xFF78350F),
              height: 1.4,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  // ── Expired Reservation Banner ──
  Widget _buildExpiredHeader(double sf) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFFCA5A5)),
      ),
      child: Column(
        children: [
          const Icon(Icons.alarm_off, size: 32, color: Color(0xFFDC2626)),
          const SizedBox(height: 8),
          const Text(
            'Reservation Expired',
            style: TextStyle(fontFamily: 'Outfit', fontSize: 18, fontWeight: FontWeight.w600, color: Color(0xFF991B1B)),
          ),
          const SizedBox(height: 4),
          const Text(
            'The 15-minute checkout window has elapsed and the time slot was released.',
            style: TextStyle(fontFamily: 'Outfit', fontSize: 11.5, color: Color(0xFF7F1D1D)),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  // ── 2. Booking Details ──
  Widget _buildBookingDetailsCard(
    double sf,
    bool isConfirmed,
    bool isPending,
    bool isReserved,
    bool isRejected,
  ) {
    String statusBadgeLabel;
    Color statusBadgeBg;
    Color statusBadgeFg;

    if (isConfirmed) {
      statusBadgeLabel = 'CONFIRMED';
      statusBadgeBg = const Color(0xFFDCFCE7);
      statusBadgeFg = const Color(0xFF15803D);
    } else if (isReserved) {
      statusBadgeLabel = 'COACH ACCEPTED (15m HOLD)';
      statusBadgeBg = const Color(0xFFFEF3C7);
      statusBadgeFg = const Color(0xFFB45309);
    } else if (isPending) {
      statusBadgeLabel = 'PENDING COACH';
      statusBadgeBg = const Color(0xFFF3F4F6);
      statusBadgeFg = const Color(0xFF4B5563);
    } else if (isRejected) {
      statusBadgeLabel = 'DECLINED';
      statusBadgeBg = const Color(0xFFFEE2E2);
      statusBadgeFg = const Color(0xFFDC2626);
    } else {
      statusBadgeLabel = 'EXPIRED';
      statusBadgeBg = const Color(0xFFFEE2E2);
      statusBadgeFg = const Color(0xFFDC2626);
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEEEEEE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Coach Info
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 48,
                  height: 48,
                  color: const Color(0xFFF3F4F6),
                  child: () {
                    final provider =
                        resolveAppImageProvider(effectiveTrainer.photoUrl);
                    if (provider != null) {
                      return Image(
                        image: provider,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const Icon(Iconsax.user),
                      );
                    }
                    return const Icon(Iconsax.user);
                  }(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      effectiveTrainer.displayName,
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (14.5 * sf).clamp(13.0, 16.5),
                        fontWeight: FontWeight.w600,
                        color: kDark,
                      ),
                    ),
                    Text(
                      '${_currentBooking.displayTrainerGender} · ${effectiveTrainer.category == TrainerCategory.advancedTrainer ? 'Advanced Trainer' : 'Personal Trainer'}',
                      style: const TextStyle(fontFamily: 'Outfit', fontSize: 11, color: kGrey),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusBadgeBg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  statusBadgeLabel,
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: statusBadgeFg,
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 24, color: Color(0xFFF0F0F0)),
          _buildInfoRow(Iconsax.calendar_1, 'Session Date', '${_currentBooking.sessionDate.day} ${_getShortMonth(_currentBooking.sessionDate.month)} ${_currentBooking.sessionDate.year}'),
          const SizedBox(height: 10),
          _buildInfoRow(Iconsax.clock, 'Session Time', '${_currentBooking.startTime} - ${_currentBooking.endTime} (60 min)'),
          const SizedBox(height: 10),
          _buildInfoRow(
            Iconsax.location,
            _currentBooking.hasWorkoutLocation ? 'Workout Location' : 'Training Venue',
            _currentBooking.displayLocation,
          ),
          if (!_currentBooking.hasWorkoutLocation && _currentBooking.displayGymAddress.isNotEmpty) ...[
            const SizedBox(height: 10),
            _buildInfoRow(Iconsax.building, 'Venue Address', _currentBooking.displayGymAddress),
          ],
          if (_currentBooking.trainerTravelDistanceKm != null) ...[
            const SizedBox(height: 10),
            _buildInfoRow(Iconsax.routing_2, 'Coach Travel Distance', '${_currentBooking.trainerTravelDistanceKm!.toStringAsFixed(1)} km (Travel expenses included)'),
          ],
          if (!_currentBooking.hasWorkoutLocation && _currentBooking.googleMapsUrl.isNotEmpty) ...[
            const SizedBox(height: 10),
            _buildInfoRow(Iconsax.map, 'Google Maps Pin', _currentBooking.googleMapsUrl),
          ],
        ],
      ),
    );
  }

  // ── 3. Package & Pricing Breakdown ──
  Widget _buildPackagePricingCard(double sf) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEEEEEE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Selected Package',
                style: TextStyle(fontFamily: 'Outfit', fontSize: 13, fontWeight: FontWeight.w600, color: kDark),
              ),
              Text(
                effectivePlan.title,
                style: const TextStyle(fontFamily: 'Outfit', fontSize: 13, fontWeight: FontWeight.w600, color: kDark),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _buildSummaryLine('Sessions Included', '${effectivePlan.sessionsCount} Sessions (60 mins each)'),
          _buildSummaryLine('Package Validity', '${effectivePlan.validityDays} Days'),
          _buildSummaryLine('Rate Per Session', '₹${effectivePlan.pricePerSession.round()}/session'),
          const Divider(height: 18, color: Color(0xFFF0F0F0)),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Total Amount', style: TextStyle(fontFamily: 'Outfit', fontSize: 14, fontWeight: FontWeight.w600, color: kDark)),
              Text('₹${effectivePlan.price}', style: const TextStyle(fontFamily: 'Outfit', fontSize: 17, fontWeight: FontWeight.w600, color: kDark)),
            ],
          ),
        ],
      ),
    );
  }

  // ── 4. Location & Cancellation Policy ──
  Widget _buildLocationInfoCard(double sf) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF9FAFB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEEEEEE)),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Iconsax.shield_tick, size: 16, color: Color(0xFF2563EB)),
              SizedBox(width: 8),
              Text('Privacy & Policy Terms', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700, fontSize: 11.5, color: kDark)),
            ],
          ),
          SizedBox(height: 6),
          Text(
            '• Training session takes place at the designated commercial gym facility.\n• Cancel at least 12 hours prior to start time to retain session credit.\n• Platform credit allocation is processed upon verified payment.',
            style: TextStyle(fontFamily: 'Outfit', fontSize: 10.5, color: Color(0xFF555555), height: 1.45),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: kDark),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontFamily: 'Outfit', fontSize: 10.5, color: kGrey)),
              Text(value, style: const TextStyle(fontFamily: 'Outfit', fontSize: 12, fontWeight: FontWeight.w600, color: kDark)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryLine(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontFamily: 'Outfit', fontSize: 11, color: kGrey)),
          Text(value, style: const TextStyle(fontFamily: 'Outfit', fontSize: 11, fontWeight: FontWeight.w600, color: kDark)),
        ],
      ),
    );
  }

  String _getShortMonth(int month) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return months[(month - 1) % 12];
  }
}
