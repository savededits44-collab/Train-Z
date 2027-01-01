import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../core/config/auth_config.dart';
import '../../../../services/firestore_service.dart';
import '../../../../services/location_service.dart';
import '../../../../services/review_service.dart';
import '../../../../shared/models/booking_model.dart';
import '../../../../shared/models/notification_model.dart';
import '../../../../shared/models/review_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/design_system.dart';
import '../widgets/client_review_modal.dart';
import 'client_booking_confirmation_screen.dart';
import 'client_booking_detail_screen.dart';
import 'client_notifications_screen.dart';

/// Complete My Bookings section for clients to track, manage, reschedule,
/// and review their 60-minute training sessions.
class ClientMyBookingsScreen extends StatefulWidget {
  final String clientId;
  final VoidCallback? onBookNew;
  final bool isEmbedded;

  const ClientMyBookingsScreen({
    super.key,
    required this.clientId,
    this.onBookNew,
    this.isEmbedded = false,
  });

  @override
  State<ClientMyBookingsScreen> createState() => _ClientMyBookingsScreenState();
}

class _ClientMyBookingsScreenState extends State<ClientMyBookingsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _firestoreService = FirestoreService();
  late Stream<List<BookingModel>> _bookingsStream;
  bool _didAutoSelectInitialTab = false;
  bool _userChangedTab = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _bookingsStream = _firestoreService.streamClientBookings(widget.clientId);
  }

  @override
  void didUpdateWidget(covariant ClientMyBookingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.clientId != widget.clientId) {
      _didAutoSelectInitialTab = false;
      _bookingsStream = _firestoreService.streamClientBookings(widget.clientId);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Widget _buildNotificationBell() {
    return StreamBuilder<List<NotificationModel>>(
      stream: _firestoreService.streamUserNotifications(widget.clientId),
      builder: (context, snapshot) {
        final notifs = snapshot.data ?? [];
        final unreadCount = notifs.where((n) => !n.isRead).length;

        return Stack(
          alignment: Alignment.center,
          children: [
            IconButton(
              icon: const Icon(Iconsax.notification, color: kDark, size: 22),
              onPressed: () {
                HapticFeedback.lightImpact();
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const ClientNotificationsScreen(),
                  ),
                );
              },
            ),
            if (unreadCount > 0)
              Positioned(
                top: 10,
                right: 10,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: const BoxDecoration(
                    color: Color(0xFFDC2626),
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '$unreadCount',
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final w = MediaQuery.of(context).size.width;
    final hPad = (w * 0.05).clamp(16.0, 24.0);

    final content = Column(
      children: [
        if (widget.isEmbedded)
          Padding(
            padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'My Bookings',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (22.0 * sf).clamp(19.0, 25.0),
                        fontWeight: FontWeight.w700,
                        color: kDark,
                        letterSpacing: -0.4,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFBBF7D0)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Iconsax.shield_tick, size: 13.5, color: Color(0xFF047857)),
                      SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'ID-verified coach • Fixed price • Pay after session',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 10.8,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF065F46),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

        // ── REAL-TIME BOOKINGS STREAM & 4 TABS ──
        const SizedBox(height: 6),
        Expanded(
          child: StreamBuilder<List<BookingModel>>(
            stream: _bookingsStream,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const Center(child: CircularProgressIndicator(color: kDark));
              }

              final allBookings = snapshot.data ?? [];

              // Categorize bookings per platform specifications
              final upcoming = allBookings.where((b) => b.isUpcoming).toList();
              final pending = allBookings.where((b) => b.isPending).toList();
              final completed = allBookings.where((b) => b.isCompleted).toList();
              final cancelled = allBookings.where((b) => b.isCancelled).toList();

              if (!_didAutoSelectInitialTab && !_userChangedTab && allBookings.isNotEmpty) {
                _didAutoSelectInitialTab = true;
                if (upcoming.isEmpty && pending.isNotEmpty && _tabController.index == 0) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && !_userChangedTab && _tabController.index == 0) {
                      _tabController.animateTo(1);
                    }
                  });
                }
              }

              return Column(
                children: [
                  // Segmented TabBar
                  Container(
                    margin: EdgeInsets.symmetric(horizontal: hPad),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: TabBar(
                      controller: _tabController,
                      onTap: (_) => _userChangedTab = true,
                      indicator: BoxDecoration(
                        color: kDark,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      indicatorSize: TabBarIndicatorSize.tab,
                      labelColor: kLime,
                      unselectedLabelColor: const Color(0xFF6B7280),
                      labelStyle: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                      unselectedLabelStyle: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                      dividerColor: Colors.transparent,
                      padding: const EdgeInsets.all(3),
                      tabs: [
                        _buildTabItem('Upcoming', upcoming.length),
                        _buildTabItem('Pending', pending.length),
                        _buildTabItem('Done', completed.length),
                        _buildTabItem('Cancelled', cancelled.length),
                      ],
                    ),
                  ),

                  const SizedBox(height: 12),

                  // Tab Views
                  Expanded(
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        _buildBookingsList(
                          bookings: upcoming,
                          emptyTitle: 'No Active Bookings Yet',
                          emptySubtitle: 'Your confirmed fixed-plan sessions and assigned coach details will appear here.',
                          isUpcomingTab: true,
                          sf: sf,
                          hPad: hPad,
                          pendingCount: pending.length,
                        ),
                        _buildBookingsList(
                          bookings: pending,
                          emptyTitle: 'No Pending Requests',
                          emptySubtitle: 'Requests waiting for an ID-verified coach to accept appear here.',
                          isUpcomingTab: false,
                          sf: sf,
                          hPad: hPad,
                        ),
                        _buildBookingsList(
                          bookings: completed,
                          emptyTitle: 'No Completed Plans Yet',
                          emptySubtitle: 'Your finished plans and workout history will be saved right here.',
                          isUpcomingTab: false,
                          sf: sf,
                          hPad: hPad,
                        ),
                        _buildBookingsList(
                          bookings: cancelled,
                          emptyTitle: 'No Cancelled Bookings',
                          emptySubtitle: 'Any expired or cancelled requests will appear here for reference.',
                          isUpcomingTab: false,
                          sf: sf,
                          hPad: hPad,
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );

    if (widget.isEmbedded) {
      return Material(color: Colors.white, child: content);
    }

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          'My Bookings',
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: (18.0 * sf).clamp(16.0, 20.0),
            fontWeight: FontWeight.w600,
            color: kDark,
          ),
        ),
        actions: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: w * 0.42),
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 12),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFF3F4F6),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.location_on, size: 13, color: kDark),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      LocationService.instance.currentFormattedLocation,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: kDark,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          _buildNotificationBell(),
          const SizedBox(width: 8),
        ],
      ),
      body: content,
    );
  }

  Widget _buildTabItem(String label, int count) {
    return Tab(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(label),
            if (count > 0) ...[
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ── 2. BOOKINGS LIST PER TAB ──
  Widget _buildBookingsList({
    required List<BookingModel> bookings,
    required String emptyTitle,
    required String emptySubtitle,
    required bool isUpcomingTab,
    required double sf,
    required double hPad,
    int pendingCount = 0,
  }) {
    if (bookings.isEmpty) {
      return _buildEmptyState(
        emptyTitle,
        emptySubtitle,
        sf,
        pendingCount: isUpcomingTab ? pendingCount : 0,
      );
    }

    return ListView.separated(
      padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 24),
      itemCount: bookings.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final booking = bookings[index];
        return _buildBookingCard(booking, isUpcomingTab, sf);
      },
    );
  }

  final Map<String, Future<String?>> _trainerPhotoFutures = {};

  Future<String?> _fetchTrainerPhotoUrl(String trainerId) async {
    if (trainerId.trim().isEmpty) return null;
    try {
      final fs = FirebaseFirestore.instance;
      final profSnap = await fs.collection('trainer_profiles').doc(trainerId).get();
      final p = profSnap.data() ?? const <String, dynamic>{};
      final pPhoto = (p['photoUrl'] ??
              p['profilePhotoUrl'] ??
              p['avatarUrl'] ??
              p['selfieUrl'] ??
              '')
          .toString()
          .trim();
      if (pPhoto.isNotEmpty) return pPhoto;
      final userSnap = await fs.collection('users').doc(trainerId).get();
      final u = userSnap.data() ?? const <String, dynamic>{};
      final uPhoto = (u['photoUrl'] ?? '').toString().trim();
      if (uPhoto.isNotEmpty) return uPhoto;
    } catch (_) {}
    return null;
  }

  Widget _buildTrainerAvatar(BookingModel booking) {
    Widget fallbackInitial() => CircleAvatar(
          radius: 22,
          backgroundColor: kDark,
          child: Text(
            booking.displayTrainerName.isNotEmpty
                ? booking.displayTrainerName[0].toUpperCase()
                : 'C',
            style: const TextStyle(
              fontFamily: 'Outfit',
              color: kLime,
              fontWeight: FontWeight.w600,
            ),
          ),
        );

    final directUrl = booking.trainerPhotoUrl?.trim() ?? '';
    if (directUrl.isNotEmpty) {
      final provider = resolveAppImageProvider(directUrl);
      if (provider != null) {
        return CircleAvatar(
          radius: 22,
          backgroundColor: kDark,
          backgroundImage: provider,
          onBackgroundImageError: (_, _) {},
        );
      }
      return fallbackInitial();
    }

    final future = _trainerPhotoFutures.putIfAbsent(
      booking.trainerId,
      () => _fetchTrainerPhotoUrl(booking.trainerId),
    );
    return FutureBuilder<String?>(
      future: future,
      builder: (context, snap) {
        final resolved = snap.data?.trim() ?? '';
        final provider = resolved.isNotEmpty ? resolveAppImageProvider(resolved) : null;
        if (provider != null) {
          return CircleAvatar(
            radius: 22,
            backgroundColor: kDark,
            backgroundImage: provider,
            onBackgroundImageError: (_, _) {},
          );
        }
        return fallbackInitial();
      },
    );
  }

  Widget _buildBookingCard(BookingModel booking, bool isUpcoming, double sf) {
    return InkWell(
      onTap: () {
        HapticFeedback.lightImpact();
        final openConfirmation =
            booking.status == BookingStatus.pending ||
            (booking.status == BookingStatus.reserved && !booking.isReservationExpired);
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => openConfirmation
                ? ClientBookingConfirmationScreen(booking: booking)
                : ClientBookingDetailScreen(booking: booking),
          ),
        );
      },
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: booking.status == BookingStatus.confirmed
                ? const Color(0xFF86EFAC)
                : const Color(0xFFE5E7EB),
            width: booking.status == BookingStatus.confirmed ? 1.3 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Row: Trainer avatar, name, status chip
            Row(
              children: [
                if (booking.isAwaitingTrainerAssignment)
                  const CircleAvatar(
                    radius: 22,
                    backgroundColor: kDark,
                    child: Icon(Iconsax.flash_1, color: kLime, size: 18),
                  )
                else
                  _buildTrainerAvatar(booking),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              booking.displayTrainerName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: (14.0 * sf).clamp(13.0, 15.5),
                                fontWeight: FontWeight.w600,
                                color: kDark,
                              ),
                            ),
                          ),
                          if (!booking.isAwaitingTrainerAssignment) ...[
                            const SizedBox(width: 4),
                            const Icon(Icons.verified, size: 14, color: Color(0xFF2563EB)),
                          ],
                        ],
                      ),
                      Text(
                        booking.isAwaitingTrainerAssignment
                            ? booking.resolvedPackageName
                            : '${booking.displayTrainerGender} Coach · ${booking.resolvedPackageName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: (11.0 * sf).clamp(10.0, 12.0),
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _buildStatusChip(booking),
              ],
            ),

            const SizedBox(height: 12),
            const Divider(height: 1, color: Color(0xFFF3F4F6)),
            const SizedBox(height: 10),

            // Date, Time & 60-Min Structure
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Iconsax.calendar_1, size: 14, color: kDark),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              _formatDate(booking.sessionDate),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: (11.5 * sf).clamp(10.5, 12.5),
                                fontWeight: FontWeight.w600,
                                color: kDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Iconsax.clock, size: 14, color: kDark),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '${booking.startTime} - ${booking.endTime}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: (11.5 * sf).clamp(10.5, 12.5),
                                fontWeight: FontWeight.w600,
                                color: kDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    '60 Mins',
                    style: TextStyle(fontFamily: 'Outfit', fontSize: 10, fontWeight: FontWeight.w700, color: kDark),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 8),

            // Location Row
            Row(
              children: [
                const Icon(Iconsax.location, size: 14, color: kDark),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    booking.displayLocation,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: (11.5 * sf).clamp(10.5, 12.5),
                      fontWeight: FontWeight.w600,
                      color: kDark,
                    ),
                  ),
                ),
                if (booking.trainerTravelDistanceKm != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '${booking.trainerTravelDistanceKm!.toStringAsFixed(1)} km coach travel',
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF2563EB),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (booking.displayGymAddress.isNotEmpty && booking.displayGymAddress != booking.displayGymName) ...[
              const SizedBox(height: 3),
              Padding(
                padding: const EdgeInsets.only(left: 20),
                child: Text(
                  booking.displayGymAddress,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (10.0 * sf).clamp(9.0, 11.0),
                    color: const Color(0xFF6B7280),
                  ),
                ),
              ),
            ],

            if (booking.status == BookingStatus.reserved &&
                !booking.isReservationExpired &&
                AuthConfig.onlinePaymentsEnabled) ...[
              const SizedBox(height: 10),
              InkWell(
                onTap: () {
                  HapticFeedback.lightImpact();
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ClientBookingConfirmationScreen(booking: booking),
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            const Icon(Icons.timer_outlined, size: 15, color: Color(0xFFB45309)),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Coach Accepted • 15m Hold Active',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: (11.5 * sf).clamp(10.5, 12.5),
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF92400E),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: kDark,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          AuthConfig.onlinePaymentsEnabled
                              ? 'PAY NOW'
                              : 'CONFIRM',
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: kLime,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ] else if (booking.status == BookingStatus.pending) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF9FAFB),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.hourglass_top_rounded, size: 12, color: Color(0xFF6B7280)),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        booking.isAwaitingTrainerAssignment
                            ? 'Alerted ID-verified coaches nearby. You’ll hear a chime as soon as one accepts.'
                            : 'Request sent to coach. Waiting for confirmation.',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: (10.0 * sf).clamp(9.0, 11.0),
                          color: const Color(0xFF4B5563),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (booking.isCompleted) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Iconsax.ticket, size: 12, color: Color(0xFF2563EB)),
                    SizedBox(width: 4),
                    Text(
                      '1 Session Credit Consumed',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 10,
                        color: Color(0xFF1D4ED8),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              StreamBuilder<ReviewModel?>(
                stream: ReviewService.instance.streamReviewForBooking(booking.id),
                builder: (context, reviewSnap) {
                  final review = reviewSnap.data;
                  if (review != null) {
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.star_rounded, size: 16, color: Color(0xFFD97706)),
                              const SizedBox(width: 4),
                              Text(
                                'Reviewed ★ ${review.ratingText}',
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF92400E),
                                ),
                              ),
                            ],
                          ),
                          InkWell(
                            onTap: () {
                              HapticFeedback.lightImpact();
                              ClientReviewModal.show(
                                context,
                                booking: booking,
                                existingReview: review,
                              );
                            },
                            child: const Padding(
                              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                              child: Row(
                                children: [
                                  Icon(Icons.edit_outlined, size: 13, color: Color(0xFF92400E)),
                                  SizedBox(width: 3),
                                  Text(
                                    'Edit Review',
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF92400E),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  return SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        HapticFeedback.lightImpact();
                        ClientReviewModal.show(
                          context,
                          booking: booking,
                        );
                      },
                      icon: const Icon(Icons.star_outline_rounded, size: 15, color: kDark),
                      label: const Text(
                        'Rate & Review Session',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: kDark,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: kLime,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                    ),
                  );
                },
              ),
            ] else if (booking.isCreditReturned) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFF0FDF4),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Iconsax.ticket, size: 12, color: Color(0xFF16A34A)),
                    SizedBox(width: 4),
                    Text(
                      '1 Session Credit Returned to Balance',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 10,
                        color: Color(0xFF15803D),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ] else if (booking.isCreditForfeited) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Iconsax.ticket_expired, size: 12, color: Color(0xFFDC2626)),
                    SizedBox(width: 4),
                    Text(
                      '1 Session Credit Forfeited (<12h cancellation)',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 10,
                        color: Color(0xFFB91C1C),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (booking.isRescheduled) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Iconsax.refresh, size: 12, color: Color(0xFFD97706)),
                    const SizedBox(width: 4),
                    Text(
                      'Rescheduled session',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (10.0 * sf).clamp(9.0, 11.0),
                        color: const Color(0xFF92400E),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    booking.bookingReference,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF9CA3AF),
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  booking.status == BookingStatus.confirmed
                      ? 'Tap for details →'
                      : '60-Min Session',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 10.5,
                    fontWeight: booking.status == BookingStatus.confirmed
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: booking.status == BookingStatus.confirmed
                        ? const Color(0xFF047857)
                        : kGrey.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusChip(BookingModel booking) {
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
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        booking.isAwaitingTrainerAssignment
            ? 'Finding Coach'
            : booking.displayStatus,
        style: TextStyle(
          fontFamily: 'Outfit',
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }

  Widget _buildEmptyState(
    String title,
    String subtitle,
    double sf, {
    int pendingCount = 0,
  }) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: Color(0xFFF3F4F6),
              shape: BoxShape.circle,
            ),
            child: const Icon(Iconsax.calendar_2, size: 36, color: kDark),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (15.0 * sf).clamp(14.0, 17.0),
              fontWeight: FontWeight.w600,
              color: kDark,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (11.5 * sf).clamp(10.5, 12.5),
              color: kGrey,
              height: 1.4,
            ),
          ),
          if (pendingCount > 0) ...[
            const SizedBox(height: 18),
            ElevatedButton(
              onPressed: () {
                _userChangedTab = true;
                _tabController.animateTo(1);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: kLime,
                foregroundColor: kDark,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                elevation: 0,
              ),
              child: Text(
                'View Pending ($pendingCount)',
                style: const TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ),
            const SizedBox(height: 10),
          ] else
            const SizedBox(height: 20),
          ElevatedButton(
            onPressed: widget.onBookNew,
            style: ElevatedButton.styleFrom(
              backgroundColor: kDark,
              foregroundColor: kLime,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              elevation: 0,
            ),
            child: const Text(
              'View Fixed Plans',
              style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime dt) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
  }
}
