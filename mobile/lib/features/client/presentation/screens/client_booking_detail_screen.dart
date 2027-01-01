import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/config/auth_config.dart';
import '../../../../services/firestore_service.dart';
import '../../../../services/review_service.dart';
import '../../../../shared/models/booking_model.dart';
import '../../../../shared/models/conversation_model.dart';
import '../../../../shared/models/payment_model.dart';
import '../../../../shared/models/review_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/design_system.dart';
import '../widgets/client_reschedule_modal.dart';
import '../widgets/client_review_modal.dart';
import 'client_booking_confirmation_screen.dart';
import 'client_chat_screen.dart';
import 'client_payment_receipt_screen.dart';
import 'client_submit_ticket_screen.dart';

/// Detailed screen displaying full session booking metrics,
/// 60-minute duration, training address, verified status,
/// 12-hour cancellation policy actions, and session rescheduling.
class ClientBookingDetailScreen extends StatefulWidget {
  final BookingModel booking;

  const ClientBookingDetailScreen({
    super.key,
    required this.booking,
  });

  @override
  State<ClientBookingDetailScreen> createState() => _ClientBookingDetailScreenState();
}

class _ClientBookingDetailScreenState extends State<ClientBookingDetailScreen> {
  final _firestoreService = FirestoreService();
  late BookingModel _currentBooking;
  bool _isCancelling = false;

  @override
  void initState() {
    super.initState();
    _currentBooking = widget.booking;
  }

  /// Cancels booking per Section 8:
  /// >= 12 hours: credit returned
  /// < 12 hours: credit forfeited
  Future<void> _handleCancelBooking() async {
    final hoursUntil = _currentBooking.hoursUntilSession;
    final isEarly = _currentBooking.isCancellationCreditRefundable;

    final shouldCancel = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isEarly ? const Color(0xFFFEF3C7) : const Color(0xFFFEE2E2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                isEarly ? Iconsax.info_circle : Iconsax.warning_2,
                color: isEarly ? const Color(0xFFD97706) : const Color(0xFFDC2626),
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Cancel Session?',
                style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600, fontSize: 17),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isEarly
                  ? 'You are cancelling ${hoursUntil.toStringAsFixed(1)} hours before your workout.'
                  : 'You are cancelling only ${hoursUntil.toStringAsFixed(1)} hours before your workout.',
              style: const TextStyle(fontFamily: 'Outfit', fontSize: 12.5, fontWeight: FontWeight.w600, color: kDark),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isEarly ? const Color(0xFFF0FDF4) : const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isEarly ? const Color(0xFFBBF7D0) : const Color(0xFFFECACA),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    isEarly ? Iconsax.tick_circle : Icons.error_outline,
                    size: 16,
                    color: isEarly ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isEarly
                          ? 'Full Credit Return: Since this is >= 12h before start, 1 session credit will be returned to your account balance.'
                          : 'Late Cancellation Penalty: Cancellations within 12h forfeit the session credit per Section 8 policy.',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 11.5,
                        color: isEarly ? const Color(0xFF15803D) : const Color(0xFFB91C1C),
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Your trainer will be notified immediately.',
              style: TextStyle(fontFamily: 'Outfit', fontSize: 11, color: kGrey),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep Booking', style: TextStyle(fontFamily: 'Outfit', color: kDark)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text(
              'Confirm Cancel',
              style: TextStyle(fontFamily: 'Outfit', color: Colors.white, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );

    if (shouldCancel != true) return;

    setState(() => _isCancelling = true);
    HapticFeedback.mediumImpact();

    try {
      final returned = await _firestoreService.cancelBookingAsClient(
        bookingId: _currentBooking.id,
        clientId: _currentBooking.clientId,
      );

      if (!mounted) return;

      setState(() {
        _isCancelling = false;
        _currentBooking = _currentBooking.copyWith(
          status: returned ? BookingStatus.cancelledClientEarly : BookingStatus.cancelledClientLate,
        );
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            returned
                ? 'Booking cancelled. 1 session credit returned to your balance.'
                : 'Booking cancelled. Credit forfeited due to late cancellation (<12h).',
            style: const TextStyle(fontFamily: 'Outfit', color: Colors.white, fontWeight: FontWeight.w600),
          ),
          backgroundColor: returned ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isCancelling = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Cancellation failed: $e'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
    }
  }

  void _handleReschedule() {
    HapticFeedback.mediumImpact();
    ClientRescheduleModal.show(
      context,
      booking: _currentBooking,
      onRescheduled: () async {
        final updated = await _firestoreService.getBooking(_currentBooking.id);
        if (updated != null && mounted) {
          setState(() => _currentBooking = updated);
        }
      },
    );
  }

  void _handleViewReceipt() {
    final payment = PaymentModel(
      id: _currentBooking.paymentTransactionId ?? 'pay_${_currentBooking.id}',
      clientId: _currentBooking.clientId,
      planId: _currentBooking.resolvedPackageId,
      packageName: _currentBooking.resolvedPackageName,
      sessionsCount: _currentBooking.sessionsCount ?? _currentBooking.resolvedTotalSessions,
      validityDays: _currentBooking.validityDays ?? _currentBooking.resolvedTotalDays,
      amount: _currentBooking.packagePrice ?? 10799,
      status: PaymentStatus.success,
      gatewayOrderId: 'order_${_currentBooking.id}',
      receiptNumber: 'REC-${_currentBooking.id.substring(0, 8).toUpperCase()}',
      bookingId: _currentBooking.id,
      trainerId: _currentBooking.trainerId,
      trainerName: _currentBooking.displayTrainerName,
      creditsGranted: true,
      verifiedAt: _currentBooking.createdAt,
    );

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ClientPaymentReceiptScreen(payment: payment),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final w = MediaQuery.of(context).size.width;
    final hPad = (w * 0.05).clamp(16.0, 24.0);

    return StreamBuilder<BookingModel?>(
      stream: _firestoreService.streamBooking(widget.booking.id),
      initialData: _currentBooking,
      builder: (context, snapshot) {
        if (snapshot.hasData && snapshot.data != null) {
          _currentBooking = snapshot.data!;
        }

        return Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            backgroundColor: Colors.white,
            elevation: 0,
            scrolledUnderElevation: 0,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new, size: 18, color: kDark),
              onPressed: () => Navigator.pop(context),
            ),
            title: Text(
              'Booking Details',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: (16.5 * sf).clamp(15.0, 18.0),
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
                // ── 0. RESERVED / PENDING PAYMENT BANNER ──
                _buildAwaitingPaymentBanner(sf),

                // ── 0. CANCELLATION OUTCOME BANNER (IF CANCELLED) ──
                _buildCancellationOutcomeBanner(sf),

                // ── 1. TRAINER IDENTITY CARD ──
                _buildTrainerCard(sf),
                const SizedBox(height: 16),

                // ── 2. DATE, TIME & 60-MIN DURATION CARD ──
                _buildTimingCard(sf),
                const SizedBox(height: 16),

                // ── 3. TRAINING LOCATION ──
                _buildLocationCard(sf),
                const SizedBox(height: 16),

                // ── 4. PACKAGE & PAYMENT STATUS CARD ──
                _buildPackageStatusCard(sf),
                const SizedBox(height: 16),

                // ── 5. SESSION REVIEW CARD (FOR COMPLETED SESSIONS) ──
                if (_currentBooking.isCompleted) ...[
                  _buildReviewCard(sf),
                  const SizedBox(height: 16),
                ],

                // ── 6. SECTION 8 CANCELLATION ADVISORY CARD ──
                _buildPolicyAdvisoryCard(sf),
                const SizedBox(height: 14),

                // ── 7. SUPPORT / REPORT AN ISSUE ──
                _buildSupportLinkCard(sf),
              ],
            ),
          ),
          bottomNavigationBar: _buildBottomActions(sf, hPad),
        );
      },
    );
  }

  Widget _buildAwaitingPaymentBanner(double sf) {
    if (!_currentBooking.isAwaitingPayment) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.timer_outlined, size: 20, color: Color(0xFFD97706)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AuthConfig.onlinePaymentsEnabled
                      ? 'Coach Accepted • Pay within 15 Minutes'
                      : 'Coach Accepted • Confirm Within 15 Minutes',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (13.0 * sf).clamp(12.0, 14.5),
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF92400E),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  AuthConfig.onlinePaymentsEnabled
                      ? 'Your session slot at ${_currentBooking.displayGymName} is temporarily reserved. Complete payment to confirm your booking and lock in your coach.'
                      : 'Your session slot at ${_currentBooking.displayGymName} is temporarily reserved. Confirm now to lock in your coach and pay after your session.',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (11.0 * sf).clamp(10.0, 12.0),
                    color: const Color(0xFF92400E),
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCancellationOutcomeBanner(double sf) {
    if (!_currentBooking.isCancelled) return const SizedBox.shrink();

    final isReturned = _currentBooking.isCreditReturned;
    final isForfeited = _currentBooking.isCreditForfeited;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isReturned ? const Color(0xFFF0FDF4) : const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isReturned ? const Color(0xFFBBF7D0) : const Color(0xFFFECACA),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isReturned ? Iconsax.tick_circle : Iconsax.warning_2,
            size: 20,
            color: isReturned ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isReturned
                      ? 'Session Cancelled • 1 Credit Returned'
                      : (isForfeited
                          ? 'Session Cancelled • 1 Credit Forfeited'
                          : 'Session Cancelled'),
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (13.0 * sf).clamp(12.0, 14.5),
                    fontWeight: FontWeight.w600,
                    color: isReturned ? const Color(0xFF15803D) : const Color(0xFFB91C1C),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  isReturned
                      ? 'Because this session was cancelled >= 12h before start (or by trainer/platform), 1 session credit has been safely returned to your available balance.'
                      : 'Because this session was cancelled within 12h of workout start, 1 session credit was forfeited in accordance with Section 8 policy.',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (11.0 * sf).clamp(10.0, 12.0),
                    color: isReturned ? const Color(0xFF166534) : const Color(0xFF991B1B),
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrainerCard(double sf) {
    final hasAssignedTrainer = _currentBooking.trainerId.trim().isNotEmpty;
    return FutureBuilder<Map<String, String>>(
      future: hasAssignedTrainer &&
              (_currentBooking.trainerPhotoUrl == null ||
                  _currentBooking.trainerPhotoUrl!.trim().isEmpty)
          ? _loadTrainerFallbackProfile(_currentBooking.trainerId)
          : null,
      builder: (context, snap) {
        final fallback = snap.data ?? const <String, String>{};
        final resolvedPhoto =
            (_currentBooking.trainerPhotoUrl?.trim().isNotEmpty ?? false)
                ? _currentBooking.trainerPhotoUrl!.trim()
                : (fallback['photoUrl'] ?? '');
        final resolvedName =
            _currentBooking.displayTrainerName.startsWith('Coach #') &&
                    (fallback['name']?.isNotEmpty ?? false)
                ? fallback['name']!
                : _currentBooking.displayTrainerName;
        final resolvedGender = (fallback['gender']?.isNotEmpty ?? false)
            ? fallback['gender']!
            : _currentBooking.displayTrainerGender;

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFEEEEEE)),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 32,
                backgroundColor: kDark,
                backgroundImage:
                    resolvedPhoto.isNotEmpty
                        ? resolveAppImageProvider(resolvedPhoto)
                        : null,
                child: resolvedPhoto.isEmpty
                    ? Text(
                        resolvedName.isNotEmpty
                            ? resolvedName[0].toUpperCase()
                            : 'C',
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 22,
                          color: kLime,
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            resolvedName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (16.5 * sf).clamp(15.0, 18.0),
                              fontWeight: FontWeight.w700,
                              color: kDark,
                            ),
                          ),
                        ),
                        if (hasAssignedTrainer) ...[
                          const SizedBox(width: 6),
                          const Icon(Icons.verified, size: 16, color: Color(0xFF2563EB)),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${_currentBooking.displayWorkoutType} • Personal Trainer',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (11.5 * sf).clamp(10.5, 12.5),
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (hasAssignedTrainer)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF3F4F6),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'Gender: $resolvedGender',
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: (10.5 * sf).clamp(9.5, 11.5),
                                fontWeight: FontWeight.w600,
                                color: kDark,
                              ),
                            ),
                          ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0FDF4),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            hasAssignedTrainer ? 'Verified Coach' : 'Matching Coach',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (10.5 * sf).clamp(9.5, 11.5),
                              fontWeight: FontWeight.w600,
                              color: hasAssignedTrainer
                                  ? const Color(0xFF15803D)
                                  : kDark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    InkWell(
                      onTap: () {
                        HapticFeedback.lightImpact();
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ClientChatScreen(
                              conversation: ConversationModel(
                            id: ConversationModel.generateId(_currentBooking.clientId, _currentBooking.trainerId),
                            clientId: _currentBooking.clientId,
                            trainerId: _currentBooking.trainerId,
                            bookingId: _currentBooking.id,
                            trainerName: resolvedName,
                            trainerPhotoUrl: resolvedPhoto.isNotEmpty
                                ? resolvedPhoto
                                : _currentBooking.trainerPhotoUrl,
                            clientName: FirebaseAuth.instance.currentUser?.displayName ?? 'Athlete',
                          ),
                        ),
                      ),
                    );
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: kDark,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Iconsax.message, size: 13, color: kLime),
                        SizedBox(width: 5),
                        Text(
                          'Message Trainer',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
      },
    );
  }

  Future<Map<String, String>> _loadTrainerFallbackProfile(String trainerId) async {
    final result = <String, String>{};
    try {
      final fs = FirebaseFirestore.instance;
      final profSnap = await fs.collection('trainer_profiles').doc(trainerId).get();
      final p = profSnap.data() ?? const <String, dynamic>{};
      final pPhoto = (p['photoUrl'] ?? p['selfieUrl'] ?? '').toString().trim();
      final pName = (p['fullName'] ?? p['displayName'] ?? '').toString().trim();
      final pGender = (p['gender'] ?? '').toString().trim().toUpperCase();
      if (pPhoto.isNotEmpty) result['photoUrl'] = pPhoto;
      if (pName.isNotEmpty) result['name'] = pName;
      if (pGender == 'FEMALE' || pGender == 'WOMEN') {
        result['gender'] = 'Female';
      } else if (pGender == 'MALE' || pGender == 'MEN') {
        result['gender'] = 'Male';
      }
      if (!result.containsKey('photoUrl') || !result.containsKey('gender')) {
        final uSnap = await fs.collection('users').doc(trainerId).get();
        final u = uSnap.data() ?? const <String, dynamic>{};
        final uPhoto = (u['photoUrl'] ?? '').toString().trim();
        final uName = (u['displayName'] ?? u['name'] ?? '').toString().trim();
        final uGender = (u['gender'] ?? '').toString().trim().toUpperCase();
        if (!result.containsKey('photoUrl') && uPhoto.isNotEmpty) {
          result['photoUrl'] = uPhoto;
        }
        if (!result.containsKey('name') && uName.isNotEmpty) {
          result['name'] = uName;
        }
        if (!result.containsKey('gender')) {
          if (uGender == 'FEMALE' || uGender == 'WOMEN') {
            result['gender'] = 'Female';
          } else if (uGender == 'MALE' || uGender == 'MEN') {
            result['gender'] = 'Male';
          }
        }
      }
    } catch (_) {}
    return result;
  }

  Widget _buildTimingCard(double sf) {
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
                'WORKOUT SCHEDULE',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: (11.0 * sf).clamp(10.0, 12.0),
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF888888),
                  letterSpacing: 0.8,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: kLime.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  '60 Mins',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: kDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildInfoRow(
            icon: Iconsax.calendar_1,
            label: 'Session Date',
            value: _formatFullDate(_currentBooking.sessionDate),
            sf: sf,
          ),
          const SizedBox(height: 10),
          _buildInfoRow(
            icon: Iconsax.clock,
            label: 'Session Time',
            value: '${_currentBooking.startTime} - ${_currentBooking.endTime}',
            sf: sf,
          ),
          const SizedBox(height: 10),
          _buildInfoRow(
            icon: Iconsax.timer_1,
            label: 'Duration',
            value: _currentBooking.sessionDurationDisplay,
            sf: sf,
          ),
          if (_currentBooking.isRescheduled) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Row(
                children: [
                  const Icon(Iconsax.refresh, size: 14, color: Color(0xFFD97706)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Rescheduled from ${_formatShortDate(_currentBooking.previousSessionDate)} (${_currentBooking.previousStartTime ?? "prev slot"})',
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 11,
                        color: Color(0xFF92400E),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLocationCard(double sf) {
    final mapsUrl = _currentBooking.gymMapsUrl ??
        ((_currentBooking.gymLat != null && _currentBooking.gymLng != null)
            ? 'https://maps.google.com/?q=${_currentBooking.gymLat},${_currentBooking.gymLng}'
            : null);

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
              Row(
                children: [
                  const Icon(Icons.fitness_center_rounded, size: 16, color: kDark),
                  const SizedBox(width: 8),
                  Text(
                    'COMMERCIAL GYM LOCATION',
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: (11.0 * sf).clamp(10.0, 12.0),
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF888888),
                      letterSpacing: 0.8,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.shield_outlined, size: 11, color: Color(0xFF16A34A)),
                    SizedBox(width: 3),
                    Text(
                      'Commercial Gym',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF16A34A),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _currentBooking.displayGymName,
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (13.5 * sf).clamp(12.5, 15.0),
              fontWeight: FontWeight.w700,
              color: kDark,
              height: 1.3,
            ),
          ),
          if (_currentBooking.displayGymAddress.isNotEmpty &&
              _currentBooking.displayGymAddress != _currentBooking.displayGymName) ...[
            const SizedBox(height: 4),
            Text(
              _currentBooking.displayGymAddress,
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: (11.5 * sf).clamp(10.5, 12.5),
                color: const Color(0xFF4B5563),
                height: 1.35,
              ),
            ),
          ],
          if (_currentBooking.trainerTravelDistanceKm != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.directions_car_filled_outlined, size: 13, color: Color(0xFF2563EB)),
                  const SizedBox(width: 5),
                  Text(
                    '${_currentBooking.trainerTravelDistanceKm!.toStringAsFixed(1)} km coach travel to this gym',
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1D4ED8),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (mapsUrl != null) ...[
            const SizedBox(height: 10),
            InkWell(
              onTap: () async {
                HapticFeedback.lightImpact();
                final uri = Uri.parse(mapsUrl);
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                } else {
                  await Clipboard.setData(ClipboardData(text: mapsUrl));
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Maps link copied to clipboard!'),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  }
                }
              },
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.map_outlined, size: 14, color: kDark),
                    SizedBox(width: 6),
                    Text(
                      'Open Gym in Google Maps',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: kDark,
                      ),
                    ),
                    SizedBox(width: 4),
                    Icon(Icons.open_in_new, size: 12, color: Color(0xFF6B7280)),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFF9FAFB),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                const Icon(Icons.shield_outlined, size: 14, color: Color(0xFF16A34A)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Partner commercial gym • Facility access fee handled by TRAIN Z. Client gym membership not required.',
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: (10.0 * sf).clamp(9.0, 11.0),
                      color: const Color(0xFF4B5563),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPackageStatusCard(double sf) {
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
                'PACKAGE & STATUS DETAILS',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: (11.0 * sf).clamp(10.0, 12.0),
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF888888),
                  letterSpacing: 0.8,
                ),
              ),
              InkWell(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: _currentBooking.bookingReference));
                  HapticFeedback.selectionClick();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Booking reference copied to clipboard!'),
                      duration: Duration(seconds: 2),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
                child: Row(
                  children: [
                    Text(
                      _currentBooking.bookingReference,
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: kDark,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Iconsax.copy, size: 12, color: Color(0xFF6B7280)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildInfoRow(
            icon: Iconsax.card,
            label: 'Training Package',
            value: _currentBooking.resolvedPackageName,
            sf: sf,
          ),
          const SizedBox(height: 10),
          _buildInfoRow(
            icon: Iconsax.calendar_tick,
            label: 'Package Validity',
            value: '${_currentBooking.resolvedTotalDays} Days (${_currentBooking.resolvedDaysRemaining} days left)',
            sf: sf,
          ),
          const SizedBox(height: 10),
          _buildInfoRow(
            icon: Iconsax.ticket,
            label: 'Session Allowance',
            value: '${_currentBooking.resolvedSessionsCompleted} done / ${_currentBooking.resolvedTotalSessions} total',
            sf: sf,
          ),
          const SizedBox(height: 10),
          _buildInfoRow(
            icon: Iconsax.verify,
            label: 'Booking Status',
            valueWidget: _buildBookingStatusChip(_currentBooking),
            sf: sf,
          ),
          const SizedBox(height: 10),
          _buildInfoRow(
            icon: Iconsax.wallet_check,
            label: 'Payment Status',
            valueWidget: _buildPaymentStatusChip(_currentBooking),
            sf: sf,
          ),
          if (_currentBooking.packagePrice != null) ...[
            const SizedBox(height: 10),
            _buildInfoRow(
              icon: Iconsax.receipt,
              label: 'Package Price',
              value: '₹${_currentBooking.packagePrice}',
              sf: sf,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPolicyAdvisoryCard(double sf) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFAFAFA),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEEEEEE)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Iconsax.info_circle, size: 18, color: kDark),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '12-Hour Cancellation Rule (Section 8)',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (11.5 * sf).clamp(10.5, 12.5),
                    fontWeight: FontWeight.w700,
                    color: kDark,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '• Cancellations 12+ hours before session: full credit returned.\n• Cancellations < 12 hours: session credit forfeited.\n• Trainer or platform cancellation: credit returned.',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (10.5 * sf).clamp(9.5, 11.5),
                    color: const Color(0xFF4B5563),
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSupportLinkCard(double sf) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEEEEEE)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              const Icon(Iconsax.message_question, size: 16, color: Color(0xFF6B7280)),
              const SizedBox(width: 8),
              Text(
                'Have an issue with this session?',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: (11.0 * sf).clamp(10.0, 12.0),
                  color: const Color(0xFF4B5563),
                ),
              ),
            ],
          ),
          InkWell(
            onTap: () {
              HapticFeedback.lightImpact();
              final user = FirebaseAuth.instance.currentUser;
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ClientSubmitTicketScreen(
                    clientId: _currentBooking.clientId,
                    clientName: user?.displayName ?? 'Athlete',
                    clientEmail: user?.email,
                    initialBooking: _currentBooking,
                  ),
                ),
              );
            },
            child: const Text(
              'Report Issue',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Color(0xFF2563EB),
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReviewCard(double sf) {
    return StreamBuilder<ReviewModel?>(
      stream: ReviewService.instance.streamReviewForBooking(_currentBooking.id),
      builder: (context, snapshot) {
        final review = snapshot.data;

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
                  Row(
                    children: [
                      const Icon(Icons.star_rounded, size: 18, color: Color(0xFFD97706)),
                      const SizedBox(width: 8),
                      Text(
                        review != null ? 'YOUR SESSION REVIEW' : 'RATE THIS WORKOUT',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: (11.0 * sf).clamp(10.0, 12.0),
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF888888),
                          letterSpacing: 0.8,
                        ),
                      ),
                    ],
                  ),
                  if (review != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDCFCE7),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.verified, size: 11, color: Color(0xFF16A34A)),
                          SizedBox(width: 3),
                          Text(
                            'Verified Review',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF16A34A),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (review != null) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Row(
                          children: List.generate(
                            5,
                            (i) => Icon(
                              i < review.rating.round() ? Icons.star_rounded : Icons.star_outline_rounded,
                              size: 18,
                              color: const Color(0xFFD97706),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          review.ratingText,
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: (14.0 * sf).clamp(13.0, 16.0),
                            fontWeight: FontWeight.w600,
                            color: kDark,
                          ),
                        ),
                      ],
                    ),
                    TextButton.icon(
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        ClientReviewModal.show(
                          context,
                          booking: _currentBooking,
                          existingReview: review,
                        );
                      },
                      icon: const Icon(Icons.edit_outlined, size: 14, color: kDark),
                      label: const Text(
                        'Edit',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: kDark,
                        ),
                      ),
                    ),
                  ],
                ),
                if (review.categories.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: review.categories.map((cat) {
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          cat,
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF374151),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF9FAFB),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFEEEEEE)),
                  ),
                  child: Text(
                    '"${review.comment}"',
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: (12.0 * sf).clamp(11.0, 13.0),
                      color: const Color(0xFF333333),
                      height: 1.4,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Submitted on ${review.formattedDate}',
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 10,
                    color: Color(0xFF9CA3AF),
                  ),
                ),
              ] else if (_currentBooking.isCompleted) ...[
            // View Receipt button
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _handleViewReceipt,
                icon: const Icon(Iconsax.receipt, size: 15, color: kDark),
                label: const Text(
                  'Receipt',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontWeight: FontWeight.w500,
                    fontSize: 12.5,
                    color: kDark,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFFE5E7EB)),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            // Review button
            Expanded(
              flex: 2,
              child: StreamBuilder<ReviewModel?>(
                stream: ReviewService.instance.streamReviewForBooking(_currentBooking.id),
                builder: (context, reviewSnap) {
                  final review = reviewSnap.data;
                  return ElevatedButton.icon(
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      ClientReviewModal.show(
                        context,
                        booking: _currentBooking,
                        existingReview: review,
                      );
                    },
                    icon: Icon(
                      review != null ? Icons.edit_outlined : Icons.star_outline_rounded,
                      size: 16,
                      color: kDark,
                    ),
                    label: Text(
                      review != null ? 'Edit Review (${review.ratingText} ★)' : 'Rate & Review',
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontWeight: FontWeight.w500,
                        fontSize: 13,
                        color: kDark,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kLime,
                      foregroundColor: kDark,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      elevation: 0,
                    ),
                  );
                },
              ),
            ),
          ] else ...[
                Text(
                  'How was your 60-minute training session with ${_currentBooking.displayTrainerName}? Share your feedback to help your trainer and keep training standards high.',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (11.5 * sf).clamp(10.5, 12.5),
                    color: const Color(0xFF4B5563),
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      ClientReviewModal.show(
                        context,
                        booking: _currentBooking,
                      );
                    },
                    icon: const Icon(Icons.star_outline_rounded, size: 16, color: kDark),
                    label: const Text(
                      'Rate & Review Session',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: kDark,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kLime,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: 0,
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildInfoRow({
    required IconData icon,
    required String label,
    String? value,
    Widget? valueWidget,
    required double sf,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Icon(icon, size: 15, color: const Color(0xFF6B7280)),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: (11.5 * sf).clamp(10.5, 12.5),
                color: const Color(0xFF6B7280),
              ),
            ),
          ],
        ),
        if (valueWidget != null)
          valueWidget
        else if (value != null)
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (12.5 * sf).clamp(11.5, 13.5),
              fontWeight: FontWeight.w700,
              color: kDark,
            ),
          ),
      ],
    );
  }

  Widget _buildBookingStatusChip(BookingModel booking) {
    Color bg;
    Color fg;

    switch (booking.status) {
      case BookingStatus.confirmed:
        bg = const Color(0xFFDCFCE7);
        fg = const Color(0xFF16A34A);
        break;
      case BookingStatus.pending:
      case BookingStatus.reserved:
        bg = const Color(0xFFFEF3C7);
        fg = const Color(0xFFD97706);
        break;
      case BookingStatus.completed:
        bg = const Color(0xFFDBEAFE);
        fg = const Color(0xFF2563EB);
        break;
      case BookingStatus.rescheduled:
        bg = const Color(0xFFE0E7FF);
        fg = const Color(0xFF4F46E5);
        break;
      case BookingStatus.cancelled:
      case BookingStatus.cancelledClientEarly:
      case BookingStatus.cancelledTrainer:
      case BookingStatus.cancelledAdmin:
        bg = const Color(0xFFF3F4F6);
        fg = const Color(0xFF4B5563);
        break;
      case BookingStatus.cancelledClientLate:
      case BookingStatus.rejected:
      case BookingStatus.expired:
        bg = const Color(0xFFFEE2E2);
        fg = const Color(0xFFDC2626);
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        booking.displayStatus,
        style: TextStyle(
          fontFamily: 'Outfit',
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }

  Widget _buildPaymentStatusChip(BookingModel booking) {
    final isPaid = booking.paymentStatus == PaymentStatus.completed ||
        booking.paymentStatus == PaymentStatus.success;
    final isPayLater = booking.paymentStatus == PaymentStatus.payAfterSession;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: isPaid || isPayLater
            ? const Color(0xFFDCFCE7)
            : const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        isPaid
            ? 'Paid & Verified'
            : (isPayLater ? 'Pay After Session' : 'Pending Confirmation'),
        style: TextStyle(
          fontFamily: 'Outfit',
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: isPaid || isPayLater
              ? const Color(0xFF16A34A)
              : const Color(0xFFD97706),
        ),
      ),
    );
  }

  Widget? _buildBottomActions(double sf, double hPad) {
    if (_currentBooking.isAwaitingPayment) {
      return ResponsiveBottomBar(
        backgroundColor: Colors.white,
        topBorderColor: const Color(0xFFF3F4F6),
        topPadding: 12,
        bottomMinPadding: 10,
        showShadow: false,
        child: SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: () {
              HapticFeedback.mediumImpact();
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      ClientBookingConfirmationScreen(booking: _currentBooking),
                ),
              );
            },
            icon: Icon(
              AuthConfig.onlinePaymentsEnabled
                  ? Iconsax.card_tick
                  : Iconsax.tick_circle,
              size: 18,
              color: kDark,
            ),
            label: Text(
              AuthConfig.onlinePaymentsEnabled
                  ? 'Complete Payment (₹${_currentBooking.packagePrice ?? 10799})'
                  : 'Confirm Booking (Pay After Session)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Outfit',
                fontWeight: FontWeight.w700,
                fontSize: (14.0 * sf).clamp(12.5, 16.0),
                color: kDark,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: kLime,
              foregroundColor: kDark,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              elevation: 0,
            ),
          ),
        ),
      );
    }

    final canModify = _currentBooking.status == BookingStatus.confirmed ||
        _currentBooking.status == BookingStatus.pending;

    return ResponsiveBottomBar(
      backgroundColor: Colors.white,
      topBorderColor: const Color(0xFFF3F4F6),
      topPadding: 12,
      bottomMinPadding: 10,
      showShadow: false,
      child: Row(
        children: [
          if (canModify) ...[
            // Cancel button
            Expanded(
              child: OutlinedButton(
                onPressed: _isCancelling ? null : _handleCancelBooking,
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFFDC2626)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _isCancelling
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFFDC2626),
                        ),
                      )
                    : const Text(
                        'Cancel Session',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: Color(0xFFDC2626),
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            // Reschedule button
            Expanded(
              child: ElevatedButton(
                onPressed: _handleReschedule,
                style: ElevatedButton.styleFrom(
                  backgroundColor: kDark,
                  foregroundColor: kLime,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
                child: const Text(
                  'Reschedule',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                    color: kLime,
                  ),
                ),
              ),
            ),
          ] else if (_currentBooking.isCompleted) ...[
            // View Receipt button
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _handleViewReceipt,
                icon: const Icon(Iconsax.receipt, size: 15, color: kDark),
                label: const Text(
                  'Receipt',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontWeight: FontWeight.w500,
                    fontSize: 12.5,
                    color: kDark,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFFE5E7EB)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            // Review button
            Expanded(
              flex: 2,
              child: StreamBuilder<ReviewModel?>(
                stream: ReviewService.instance
                    .streamReviewForBooking(_currentBooking.id),
                builder: (context, reviewSnap) {
                  final review = reviewSnap.data;
                  return ElevatedButton.icon(
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      ClientReviewModal.show(
                        context,
                        booking: _currentBooking,
                        existingReview: review,
                      );
                    },
                    icon: Icon(
                      review != null
                          ? Icons.edit_outlined
                          : Icons.star_outline_rounded,
                      size: 16,
                      color: kDark,
                    ),
                    label: Text(
                      review != null
                          ? 'Edit Review (${review.ratingText} ★)'
                          : 'Rate & Review',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontWeight: FontWeight.w500,
                        fontSize: 13,
                        color: kDark,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kLime,
                      foregroundColor: kDark,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 0,
                    ),
                  );
                },
              ),
            ),
          ] else ...[
            // View Receipt button
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _handleViewReceipt,
                icon: const Icon(Iconsax.receipt, size: 16, color: kDark),
                label: const Text(
                  'View Payment Receipt',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontWeight: FontWeight.w500,
                    fontSize: 13,
                    color: kDark,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: kLime,
                  foregroundColor: kDark,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _formatFullDate(DateTime dt) {
    const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${days[dt.weekday - 1]}, ${dt.day} ${months[dt.month - 1]} ${dt.year}';
  }

  String _formatShortDate(DateTime? dt) {
    if (dt == null) return 'previous date';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${dt.day} ${months[dt.month - 1]}';
  }
}
