import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../services/booking_service.dart';
import '../../../../services/firestore_service.dart';
import '../../../../shared/models/booking_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/session_progress_card.dart';

/// Dedicated real-time Progress Tracker tab shown right beside My Bookings.
/// Reuses [SessionProgressCard] (`+ Mark Session Completed` with confirmation)
/// so clients can track every active and completed fixed-plan booking in one place.
class ClientProgressTrackerScreen extends StatefulWidget {
  final String clientId;
  final VoidCallback? onBookNew;

  const ClientProgressTrackerScreen({
    super.key,
    required this.clientId,
    this.onBookNew,
  });

  @override
  State<ClientProgressTrackerScreen> createState() =>
      _ClientProgressTrackerScreenState();
}

class _ClientProgressTrackerScreenState
    extends State<ClientProgressTrackerScreen> {
  Stream<List<BookingModel>>? _bookingsStream;
  final Set<String> _updatingIds = {};
  final Map<String, int> _optimisticCompleted = {};

  @override
  void initState() {
    super.initState();
    _bookingsStream = FirestoreService().streamClientBookings(widget.clientId);
  }

  @override
  void didUpdateWidget(covariant ClientProgressTrackerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clientId != widget.clientId) {
      _bookingsStream = FirestoreService().streamClientBookings(widget.clientId);
      _optimisticCompleted.clear();
      _updatingIds.clear();
    }
  }

  Future<void> _markCompleted(BookingModel booking, int current, int total) async {
    if (current >= total || _updatingIds.contains(booking.id)) return;
    final next = current + 1;
    setState(() {
      _updatingIds.add(booking.id);
      _optimisticCompleted[booking.id] = next;
    });
    try {
      await BookingService.instance.updateSessionsCompleted(
        bookingId: booking.id,
        sessionsCompleted: next,
        totalSessions: total,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              next >= total
                  ? 'All $total sessions completed! Great job!'
                  : 'Session $next of $total marked completed.',
              style: const TextStyle(fontFamily: 'Outfit'),
            ),
            backgroundColor: const Color(0xFF15803D),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _optimisticCompleted.remove(booking.id));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not update progress. Please try again.',
              style: TextStyle(fontFamily: 'Outfit'),
            ),
            backgroundColor: Color(0xFFDC2626),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _updatingIds.remove(booking.id));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final w = MediaQuery.of(context).size.width;
    final hPad = (w * 0.055).clamp(16.0, 26.0);

    return StreamBuilder<List<BookingModel>>(
      stream: _bookingsStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(color: kDark, strokeWidth: 2.5),
          );
        }

        final allBookings = (snapshot.data ?? const <BookingModel>[])
            .where((b) =>
                b.status == BookingStatus.confirmed ||
                b.status == BookingStatus.completed)
            .toList();

        int totalCompleted = 0;
        int totalSessions = 0;
        final active = <BookingModel>[];
        final completedPlans = <BookingModel>[];

        for (final b in allBookings) {
          final total = b.resolvedTotalSessions;
          final rawDone = _optimisticCompleted[b.id] ?? b.resolvedSessionsCompleted;
          final done = rawDone.clamp(0, total);
          totalCompleted += done;
          totalSessions += total;
          if (done >= total || b.status == BookingStatus.completed) {
            completedPlans.add(b);
          } else {
            active.add(b);
          }
        }

        final pct = totalSessions > 0
            ? ((totalCompleted / totalSessions) * 100).round().clamp(0, 100)
            : 0;

        return SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Progress Tracker',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: (22.0 * sf).clamp(19.0, 25.0),
                  fontWeight: FontWeight.w700,
                  color: kDark,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                'Track your completed sessions across every fixed plan.',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: (12.5 * sf).clamp(11.0, 13.5),
                  color: const Color(0xFF71717A),
                ),
              ),
              const SizedBox(height: 16),

              // Obsidian luxury summary hero card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF0D0F14), Color(0xFF1A1E28)],
                  ),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: kLime.withValues(alpha: 0.45),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.2),
                      blurRadius: 22,
                      offset: const Offset(0, 10),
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
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: kLime.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: kLime.withValues(alpha: 0.35),
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Iconsax.verify, size: 11, color: kLime),
                              SizedBox(width: 4),
                              Text(
                                'LIVE COACH-SYNCED',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  color: kLime,
                                  letterSpacing: 0.7,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '$pct% done',
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        _StatTile(
                          value: '$totalCompleted',
                          label: 'Completed',
                          accent: kLime,
                        ),
                        _StatTile(
                          value: '${active.length}',
                          label: 'Active Plans',
                          accent: Colors.white,
                        ),
                        _StatTile(
                          value: '${completedPlans.length}',
                          label: 'Finished',
                          accent: const Color(0xFF86EFAC),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: totalSessions > 0
                            ? (totalCompleted / totalSessions).clamp(0.0, 1.0)
                            : 0.0,
                        minHeight: 7,
                        backgroundColor: Colors.white.withValues(alpha: 0.12),
                        valueColor: const AlwaysStoppedAnimation<Color>(kLime),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Every completed session is saved instantly and shared with your trainer.',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 10.5,
                        color: Colors.white60,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FDF4),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFBBF7D0)),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Iconsax.shield_tick, size: 14, color: Color(0xFF047857)),
                    SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Consistency builds results • Tap + after each session',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF065F46),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              if (allBookings.isEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(26),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: 54,
                        height: 54,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Icon(
                          Iconsax.chart_2,
                          size: 26,
                          color: kDark,
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'No sessions to track yet',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: kDark,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Book a fixed plan and once a trainer accepts, your live session progress will appear here.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 12.5,
                          color: kGrey,
                          height: 1.4,
                        ),
                      ),
                      if (widget.onBookNew != null) ...[
                        const SizedBox(height: 18),
                        ElevatedButton(
                          onPressed: widget.onBookNew,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: kDark,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 22,
                              vertical: 12,
                            ),
                          ),
                          child: const Text(
                            'View Fixed Plans',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontWeight: FontWeight.w600,
                              color: kLime,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ] else ...[
                if (active.isNotEmpty) ...[
                  const Text(
                    'ACTIVE PLANS',
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: kGrey,
                      letterSpacing: 0.9,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...active.map((booking) {
                    final total = booking.resolvedTotalSessions;
                    final done = (_optimisticCompleted[booking.id] ??
                            booking.resolvedSessionsCompleted)
                        .clamp(0, total);
                    final isUpdating = _updatingIds.contains(booking.id);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: const Color(0xFFE5E7EB)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    (booking.packageName ?? '').isNotEmpty
                                        ? booking.packageName!
                                        : 'Fixed Plan',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: kDark,
                                    ),
                                  ),
                                ),
                                if ((booking.trainerName ?? '').isNotEmpty)
                                  Text(
                                    booking.trainerName ?? '',
                                    style: const TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: kGrey,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            SessionProgressCard(
                              completed: done,
                              total: total,
                              isUpdating: isUpdating,
                              onIncrement: () =>
                                  _markCompleted(booking, done, total),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],

                if (completedPlans.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'COMPLETED PLANS',
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: kGrey,
                      letterSpacing: 0.9,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...completedPlans.map((booking) {
                    final total = booking.resolvedTotalSessions;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0FDF4),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFBBF7D0)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Iconsax.tick_circle,
                              color: Color(0xFF16A34A),
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    (booking.packageName ?? '').isNotEmpty
                                        ? booking.packageName!
                                        : 'Fixed Plan',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF14532D),
                                    ),
                                  ),
                                  Text(
                                    '$total/$total sessions completed',
                                    style: const TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 12,
                                      color: Color(0xFF166534),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ],

              const SizedBox(height: 24),
            ],
          ),
        );
      },
    );
  }
}

class _StatTile extends StatelessWidget {
  final String value;
  final String label;
  final Color accent;

  const _StatTile({
    required this.value,
    required this.label,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: accent,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Outfit',
              fontSize: 11,
              color: Colors.white60,
            ),
          ),
        ],
      ),
    );
  }
}
