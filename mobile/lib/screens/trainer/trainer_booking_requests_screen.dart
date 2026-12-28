import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../services/auth_service.dart';
import '../../services/flexible_booking_service.dart';
import '../../shared/models/flexible_booking_models.dart';
import '../../widgets/app_widgets.dart';
import '../../widgets/apple_motion.dart';

/// Trainer Request Inbox for the flexible multi-date booking flow.
/// Displays client goal, gym name/area/address, optional distance info,
/// exact requested dates + time slots, trainer net earnings, live 2-hour expiry
/// countdown, and transactional Accept / Decline actions.
class TrainerBookingRequestsScreen extends StatefulWidget {
  final String? trainerId;
  const TrainerBookingRequestsScreen({super.key, this.trainerId});

  @override
  State<TrainerBookingRequestsScreen> createState() =>
      _TrainerBookingRequestsScreenState();
}

class _TrainerBookingRequestsScreenState
    extends State<TrainerBookingRequestsScreen> {
  final _service = FlexibleBookingService.instance;
  Timer? _ticker;
  String? _processingRequestId;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String _countdown(DateTime? target) {
    if (target == null) return '';
    final diff = target.difference(DateTime.now());
    if (diff.isNegative) return 'Expired';
    final h = diff.inHours;
    final m = diff.inMinutes.remainder(60);
    return h > 0 ? '${h}h ${m}m left' : '${m}m ${diff.inSeconds.remainder(60)}s left';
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

  Future<void> _respond(BookingRequestModel req, String action) async {
    if (_processingRequestId != null) return;
    String? reason;
    if (action == 'DECLINE') {
      final ctrl = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text('Decline request?',
              style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600)),
          content: TextField(
            controller: ctrl,
            style: const TextStyle(fontFamily: 'Outfit', fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Optional reason for the client',
              filled: true,
              fillColor: kField,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel', style: TextStyle(fontFamily: 'Outfit', color: kGrey)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
              child: const Text('Decline', style: TextStyle(fontFamily: 'Outfit', color: Colors.white)),
            ),
          ],
        ),
      );
      reason = ctrl.text.trim();
      ctrl.dispose();
      if (ok != true) return;
    }

    setState(() => _processingRequestId = req.id);
    try {
      await _service.respondToRequest(
        requestId: req.id,
        action: action,
        reason: reason,
      );
      HapticFeedback.mediumImpact();
      _toast(action == 'ACCEPT'
          ? 'Accepted! Waiting for client payment (30 min hold).'
          : 'Request declined.');
    } catch (e) {
      _toast('Action failed: $e');
    } finally {
      if (mounted) setState(() => _processingRequestId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = widget.trainerId ?? AuthService().currentUser?.uid ?? '';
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
          'Booking Requests',
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: kDark,
          ),
        ),
        centerTitle: true,
      ),
      body: uid.isEmpty
          ? const Center(
              child: Text('Sign in to view requests.',
                  style: TextStyle(fontFamily: 'Outfit', color: kGrey)),
            )
          : StreamBuilder<List<BookingRequestModel>>(
              stream: _service.streamTrainerRequests(uid),
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Center(
                    child: CircularProgressIndicator(color: kDark, strokeWidth: 2),
                  );
                }
                if (snap.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Unable to load requests: ${snap.error}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontFamily: 'Outfit', color: kGrey),
                      ),
                    ),
                  );
                }

                final requests = snap.data ?? const [];
                if (requests.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.inbox_rounded, size: 42, color: kGrey),
                          SizedBox(height: 12),
                          Text(
                            'No booking requests yet',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: kDark,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'New client requests will appear here in real time.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 13,
                              color: kGrey,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(20),
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  itemCount: requests.length,
                  itemBuilder: (context, i) {
                    final r = requests[i];
                    final isPending = r.status == 'PENDING' && !r.isExpired;
                    final busy = _processingRequestId == r.id;

                    return AppleEntrance(
                      index: i,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: isPending ? kLime : kBorder,
                            width: isPending ? 1.5 : 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.03),
                              blurRadius: 12,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: r.bookingMode == 'QUICK_MATCH'
                                        ? kDark
                                        : kField,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    r.bookingMode == 'QUICK_MATCH'
                                        ? 'QUICK MATCH'
                                        : r.status,
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: r.bookingMode == 'QUICK_MATCH'
                                          ? kLime
                                          : kDark,
                                    ),
                                  ),
                                ),
                                const Spacer(),
                                if (isPending)
                                  Text(
                                    _countdown(r.expiresAt),
                                    style: const TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFFD97706),
                                    ),
                                  )
                                else
                                  Text(
                                    r.status.replaceAll('_', ' '),
                                    style: const TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: kGrey,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              r.status.toUpperCase() == 'ACCEPTED'
                                  ? '${r.clientName} · ${r.goal}'
                                  : 'New Request · ${r.goal}',
                              style: const TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                                color: kDark,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                const Icon(Iconsax.location, size: 13, color: kGrey),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    r.status.toUpperCase() == 'ACCEPTED'
                                        ? '${r.gymName}${r.gymAddress.isNotEmpty ? ' — ${r.gymAddress}' : ''}${r.distanceKm != null ? ' (${r.distanceKm} km)' : ''}'
                                        : '${r.gymArea?.isNotEmpty == true ? r.gymArea : 'Nearby Area'}${r.distanceKm != null ? ' (${r.distanceKm} km)' : ''} · Details locked until payment',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 12,
                                      color: kGrey,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: r.dates
                                  .map((d) => Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: kField,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          '${d.displayDate} · ${FlexibleDateSlot.format24hTo12h(d.startTime)}',
                                          style: const TextStyle(
                                            fontFamily: 'Outfit',
                                            fontSize: 11,
                                            fontWeight: FontWeight.w500,
                                            color: kDark,
                                          ),
                                        ),
                                      ))
                                  .toList(),
                            ),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: Divider(height: 1, color: Color(0xFFF3F4F6)),
                            ),
                            Row(
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Your earnings',
                                      style: TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: 11,
                                        color: kGrey,
                                      ),
                                    ),
                                    Text(
                                      '₹${r.trainerEarnings} (${r.sessionsCount} session${r.sessionsCount == 1 ? '' : 's'})',
                                      style: const TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                        color: kDark,
                                      ),
                                    ),
                                  ],
                                ),
                                const Spacer(),
                                if (isPending) ...[
                                  OutlinedButton(
                                    onPressed: busy
                                        ? null
                                        : () => _respond(r, 'DECLINE'),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: const Color(0xFFDC2626),
                                      side: const BorderSide(
                                          color: Color(0xFFFECACA)),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    child: const Text(
                                      'Decline',
                                      style: TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  ElevatedButton(
                                    onPressed: busy
                                        ? null
                                        : () => _respond(r, 'ACCEPT'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: kLime,
                                      foregroundColor: kDark,
                                      elevation: 0,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                    child: busy
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2, color: kDark),
                                          )
                                        : const Text(
                                            'Accept',
                                            style: TextStyle(
                                              fontFamily: 'Outfit',
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
    );
  }
}
