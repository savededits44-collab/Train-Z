import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../services/auth_service.dart';
import '../../../../services/chat_service.dart';
import '../../../../services/client_address_service.dart';
import '../../../../services/firestore_service.dart';
import '../../../../services/location_service.dart';
import '../../../../services/notification_service.dart';
import '../../../../shared/models/booking_model.dart';
import '../../../../shared/models/client_address_model.dart';
import '../../../../shared/models/client_profile_model.dart';
import '../../../../shared/models/conversation_model.dart';
import '../../../../shared/models/training_plan_model.dart';
import '../../../../shared/models/user_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';
import '../../../../widgets/design_system.dart';
import '../../../../widgets/logout_dialog.dart';
import '../widgets/client_bottom_nav.dart';
import '../widgets/client_upcoming_session_card.dart';
import 'client_booking_confirmation_screen.dart';
import 'client_booking_detail_screen.dart';
import 'client_chat_screen.dart';
import 'client_help_support_screen.dart';
import 'client_my_bookings_screen.dart';
import 'client_progress_tracker_screen.dart';
import 'client_notifications_screen.dart';
import 'client_plan_booking_flow_screen.dart';
import 'client_profile_setup_screen.dart';
import 'client_settings_screen.dart';
import 'saved_locations_screen.dart';

/// Comprehensive Client Home Dashboard for TRAIN Z.
/// Features 5 main navigation tabs: Home, Find Trainer, Bookings, Messages, Profile.
class ClientHomeScreen extends StatefulWidget {
  final int initialTab;
  const ClientHomeScreen({super.key, this.initialTab = 0});

  @override
  State<ClientHomeScreen> createState() => _ClientHomeScreenState();
}

class _ClientHomeScreenState extends State<ClientHomeScreen>
    with SingleTickerProviderStateMixin {
  late int _currentTab;
  late final Set<int> _visitedTabs;
  late final AnimationController _tabAnimController;
  late final Animation<double> _tabFade;
  late final Animation<Offset> _tabSlide;
  final ScrollController _homeScrollController = ScrollController();

  int _selectedHomePlanIndex = 3; // Kept for compatibility with booking state
  DateTime? _lastBackPressedAt;

  // Cached streams so setState (search, tabs, filters) never recreates Firestore listeners
  Stream<UserModel?>? _userProfileStream;

  String? _cachedUid;
  Stream<ClientProfileModel?>? _clientProfileStream;
  Stream<List<ClientAddressModel>>? _addressesStream;
  Stream<List<BookingModel>>? _clientBookingsStream;
  Stream<int>? _unreadCountStream;
  Stream<List<ConversationModel>>? _conversationsStream;

  Stream<List<TrainingPlanModel>>? _plansStream;

  void _ensureUidStreams(String uid) {
    final uidChanged = _cachedUid != uid;
    _plansStream ??= FirestoreService().streamPlatformTrainingPlans();
    if (!uidChanged && _clientProfileStream != null && _addressesStream != null) {
      return;
    }
    _cachedUid = uid;
    if (uidChanged) {
      _clientProfileStream = FirestoreService().streamClientProfile(uid);
      _addressesStream = ClientAddressService.instance.streamAddresses(uid);
      _clientBookingsStream = FirestoreService().streamClientBookings(uid);
      _unreadCountStream = ChatService.instance.streamClientTotalUnreadCount(uid);
      _conversationsStream = ChatService.instance.streamClientConversations(uid);
    } else {
      _clientProfileStream ??= FirestoreService().streamClientProfile(uid);
      _addressesStream ??= ClientAddressService.instance.streamAddresses(uid);
    }
  }

  @override
  void initState() {
    super.initState();
    _currentTab = widget.initialTab.clamp(0, 4);
    _visitedTabs = {_currentTab};
    _tabAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      value: 1.0,
    );
    final tabCurve = CurvedAnimation(
      parent: _tabAnimController,
      curve: kAppleCurve,
    );
    _tabFade = Tween<double>(begin: 0.72, end: 1.0).animate(tabCurve);
    _tabSlide = Tween<Offset>(
      begin: const Offset(0, 0.012),
      end: Offset.zero,
    ).animate(tabCurve);
    _userProfileStream = AuthService().currentUserProfileStream;
  }

  @override
  void dispose() {
    _tabAnimController.dispose();
    _homeScrollController.dispose();
    super.dispose();
  }

  void _switchTab(int tabIndex) {
    final changed = _currentTab != tabIndex;
    setState(() {
      _currentTab = tabIndex;
      _visitedTabs.add(tabIndex);
    });
    if (changed) {
      _tabAnimController.forward(from: 0.0);
    }
  }

  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    User? user;
    try {
      user = AuthService().currentUser;
    } catch (_) {
      user = null;
    }
    final uid = user?.uid ?? '';
    _ensureUidStreams(uid);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_currentTab != 0) {
          setState(() => _currentTab = 0);
          return;
        }
        final now = DateTime.now();
        if (_lastBackPressedAt == null ||
            now.difference(_lastBackPressedAt!) > const Duration(seconds: 2)) {
          _lastBackPressedAt = now;
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text(
                  'Press back again to exit',
                  style: TextStyle(fontFamily: 'Outfit'),
                ),
                duration: Duration(seconds: 2),
              ),
            );
          return;
        }
        SystemNavigator.pop();
      },
      child: StreamBuilder<UserModel?>(
      stream: _userProfileStream,
      builder: (context, userSnap) {
        final clientUser = userSnap.data;
        final clientGender = clientUser?.gender ?? Gender.male;
        final displayName = clientUser?.displayName ?? user?.displayName ?? 'Athlete';

        final loc = LocationService.instance;
        return ListenableBuilder(
          listenable: loc,
          builder: (context, _) {
            final selectedCityId = loc.currentCityId;
            final cityName = loc.currentCityName;

            return StreamBuilder<ClientProfileModel?>(
              stream: _clientProfileStream,
              builder: (context, profileSnap) {
                final clientProfile = profileSnap.data;
                final preferredVenue = clientProfile?.preferredTrainingLocation ?? loc.currentVenue;

                return Scaffold(
                  backgroundColor: AppPalette.card(context),
                  appBar: AppBar(
                    backgroundColor: AppPalette.card(context),
                    elevation: 0,
                    scrolledUnderElevation: 0,
                    title: const AppLogo(fontSize: 16),
                    actions: [
                      // Saved Workout Address Pill (Area, City) — opens SavedLocationsScreen
                      StreamBuilder<List<ClientAddressModel>>(
                        stream: _addressesStream,
                        builder: (context, addrSnap) {
                          final addresses = addrSnap.data ?? const <ClientAddressModel>[];
                          final defaultAddr = addresses.isNotEmpty
                              ? addresses.firstWhere(
                                  (a) => a.isDefault,
                                  orElse: () => addresses.first,
                                )
                              : null;
                          final fallbackProfileAddr =
                              (clientProfile?.gymAddress ?? '').trim().isNotEmpty
                                  ? clientProfile!.gymAddress!.trim()
                                  : (clientProfile?.privateAddress ?? '').trim().isNotEmpty
                                      ? clientProfile!.privateAddress!.trim()
                                      : (clientProfile?.preferredCityId ?? '').trim();
                          final label = (defaultAddr != null &&
                                  defaultAddr.publicAreaCity.trim().isNotEmpty)
                              ? defaultAddr.publicAreaCity
                              : (fallbackProfileAddr.isNotEmpty
                                  ? fallbackProfileAddr
                                  : 'Add Location');

                          return InkWell(
                            onTap: () {
                              HapticFeedback.lightImpact();
                              Navigator.push(
                                context,
                                appleRoute(
                                  SavedLocationsScreen(clientId: uid),
                                ),
                              );
                            },
                            borderRadius: BorderRadius.circular(20),
                            child: Container(
                              margin: const EdgeInsets.symmetric(vertical: 12),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              constraints: const BoxConstraints(maxWidth: 165),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF7F7F7),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: const Color(0xFFE5E5E5)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.location_on, size: 13, color: kDark),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: (11.5 * sf).clamp(10.5, 13.0),
                                        fontWeight: FontWeight.w700,
                                        color: kDark,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 4),
                      // Notification Centre Button with Unread Badge
                      ListenableBuilder(
                        listenable: NotificationService.instance,
                        builder: (context, _) {
                          final unreadCount = NotificationService.instance.unreadCount;
                          return Stack(
                            alignment: Alignment.center,
                            children: [
                              IconButton(
                                icon: const Icon(Iconsax.notification, color: kDark, size: 20),
                                tooltip: 'Notifications',
                                onPressed: () {
                                  HapticFeedback.lightImpact();
                                  Navigator.push(
                                    context,
                                    appleRoute(
                                      const ClientNotificationsScreen(),
                                    ),
                                  );
                                },
                              ),
                              if (unreadCount > 0)
                                Positioned(
                                  top: 8,
                                  right: 8,
                                  child: Container(
                                    padding: const EdgeInsets.all(3.5),
                                    decoration: const BoxDecoration(
                                      color: Color(0xFFDC2626),
                                      shape: BoxShape.circle,
                                    ),
                                    constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                                    child: Center(
                                      child: Text(
                                        unreadCount > 9 ? '9+' : '$unreadCount',
                                        style: const TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: 9,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white,
                                          height: 1,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(width: 8),
                    ],
                  ),
              body: FadeTransition(
                opacity: _tabFade,
                child: SlideTransition(
                  position: _tabSlide,
                  child: IndexedStack(
                index: _currentTab,
                children: [
                  // TAB 0: Home Dashboard
                  if (_visitedTabs.contains(0))
                    RepaintBoundary(
                      child: _buildHomeTab(
                        context: context,
                        sf: sf,
                        uid: uid,
                        clientUser: clientUser,
                        clientProfile: clientProfile,
                        displayName: displayName,
                        clientGender: clientGender,
                        selectedCityId: selectedCityId,
                        cityName: cityName,
                        preferredVenue: preferredVenue,
                      ),
                    )
                  else
                    const SizedBox.shrink(),

                  // TAB 1: Bookings (Full My Bookings section)
                  if (_visitedTabs.contains(1))
                    RepaintBoundary(
                      child: ClientMyBookingsScreen(
                        clientId: uid,
                        isEmbedded: true,
                        onBookNew: () => _switchTab(0),
                      ),
                    )
                  else
                    const SizedBox.shrink(),

                  // TAB 2: Progress Tracker (right beside Bookings)
                  if (_visitedTabs.contains(2))
                    RepaintBoundary(
                      child: ClientProgressTrackerScreen(
                        clientId: uid,
                        onBookNew: () => _switchTab(0),
                      ),
                    )
                  else
                    const SizedBox.shrink(),

                  // TAB 3: Messages
                  if (_visitedTabs.contains(3))
                    RepaintBoundary(
                      child: _buildMessagesTab(
                        context: context,
                        sf: sf,
                        uid: uid,
                        displayName: displayName,
                        clientGender: clientGender,
                      ),
                    )
                  else
                    const SizedBox.shrink(),

                  // TAB 4: Profile
                  if (_visitedTabs.contains(4))
                    RepaintBoundary(
                      child: _buildProfileTab(
                        context: context,
                        sf: sf,
                        uid: uid,
                        clientUser: clientUser,
                        clientProfile: clientProfile,
                        displayName: displayName,
                        clientGender: clientGender,
                        cityName: cityName,
                        preferredVenue: preferredVenue,
                      ),
                    )
                  else
                    const SizedBox.shrink(),
                ],
              ),
                ),
              ),
              bottomNavigationBar: StreamBuilder<int>(
                stream: _unreadCountStream,
                builder: (context, unreadSnap) {
                  return ClientBottomNav(
                    currentIndex: _currentTab,
                    unreadMessageCount: unreadSnap.data ?? 0,
                    onTap: _switchTab,
                  );
                },
              ),
            );
          },
        );
      },
    );
  },
),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 0: HOME DASHBOARD
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildHomeTab({
    required BuildContext context,
    required double sf,
    required String uid,
    required UserModel? clientUser,
    required ClientProfileModel? clientProfile,
    required String displayName,
    required Gender clientGender,
    required String selectedCityId,
    required String cityName,
    required String preferredVenue,
  }) {
    final w = MediaQuery.of(context).size.width;
    final hPad = (w * 0.065).clamp(18.0, 28.0);

    return SingleChildScrollView(
      controller: _homeScrollController,
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 14),
      physics: const BouncingScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── 1. Welcome & Greeting Section ──
          Row(
            children: [
              GestureDetector(
                onTap: () => _switchTab(4),
                child: Stack(
                  children: [
                    AppCachedAvatar(
                      imageUrl: clientUser?.photoUrl,
                      fallbackText: displayName,
                      radius: (26.0 * sf).clamp(22.0, 30.0),
                    ),
                    Positioned(
                      bottom: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.all(2.5),
                        decoration: const BoxDecoration(
                          color: kDark,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.circle, size: 7, color: kLime),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_getGreeting()},',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (11.5 * sf).clamp(10.5, 13.0),
                        color: const Color(0xFF71717A),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            displayName,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (20.0 * sf).clamp(17.0, 24.0),
                              fontWeight: FontWeight.w700,
                              color: kDark,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(Icons.verified_rounded, size: 16, color: Color(0xFF15803D)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // ── 2. Active Booking vs Discovery Home ──
          StreamBuilder<List<BookingModel>>(
            stream: _clientBookingsStream,
            builder: (context, bookingSnap) {
              final now = DateTime.now();
              final todayStart = DateTime(now.year, now.month, now.day);

              final activeBookings = (bookingSnap.data ?? [])
                  .where((b) {
                    if (b.sessionDate.isBefore(todayStart)) return false;
                    // Once all sessions are completed, return Home to normal booking view
                    if (b.resolvedSessionsCompleted >= b.resolvedTotalSessions) {
                      return false;
                    }
                    if (b.status == BookingStatus.confirmed ||
                        b.status == BookingStatus.rescheduled ||
                        b.status == BookingStatus.pending) {
                      return true;
                    }
                    if (b.status == BookingStatus.reserved &&
                        !b.isReservationExpired) {
                      return true;
                    }
                    return false;
                  })
                  .toList();

              final hasConfirmed = activeBookings.any(
                (b) =>
                    b.status == BookingStatus.confirmed ||
                    b.status == BookingStatus.rescheduled,
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (hasConfirmed) ...[
                    // Clear luxury confirmation banner
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 18),
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111318),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0xFF22C55E).withValues(alpha: 0.45),
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF22C55E).withValues(alpha: 0.08),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: const Color(0xFF22C55E).withValues(alpha: 0.16),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Iconsax.tick_circle,
                              color: Color(0xFF4ADE80),
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 14),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Your booking is confirmed',
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                                SizedBox(height: 3),
                                Text(
                                  'Your coach has accepted and is assigned for your sessions.',
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 12,
                                    color: Colors.white70,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  if (activeBookings.isNotEmpty) ...[
                    _SectionHeader(
                      title: hasConfirmed ? 'YOUR CONFIRMED BOOKING' : 'YOUR BOOKINGS',
                      actionLabel: 'View All',
                      sf: sf,
                      onAction: () => _switchTab(1),
                    ),
                    const SizedBox(height: 12),
                    ...(hasConfirmed ? activeBookings : activeBookings.take(2))
                        .map((booking) {
                      final isPendingOrHold =
                          booking.status == BookingStatus.pending ||
                          booking.status == BookingStatus.reserved;
                      return ClientUpcomingSessionCard(
                        booking: booking,
                        clientId: uid,
                        onCancelled: () => setState(() {}),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => isPendingOrHold
                                  ? ClientBookingConfirmationScreen(
                                      booking: booking,
                                    )
                                  : ClientBookingDetailScreen(
                                      booking: booking,
                                    ),
                            ),
                          );
                        },
                      );
                    }),
                    const SizedBox(height: 22),
                  ],

                  // When the client has a confirmed booking, hide Plans & Choose Specific Trainer
                  if (!hasConfirmed) ...[
                    // ── 2a. Editorial Luxury Hero Card ──
          AppleEntrance(
            index: 0,
            offsetY: 0.03,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF121318), Color(0xFF1B1D24)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.08),
                  width: 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.14),
                    blurRadius: 22,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: kLime,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        '1-ON-1 PRIVATE COACHING',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: Colors.white.withValues(alpha: 0.72),
                          letterSpacing: 1.2,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Personal coaching,\non your schedule.',
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: (23.0 * sf).clamp(20.0, 27.0),
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      height: 1.15,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    'Pick a fixed plan at your preferred time and get matched with a verified trainer nearby.',
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: (12.0 * sf).clamp(11.0, 13.5),
                      color: Colors.white.withValues(alpha: 0.68),
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Subtle 3-Step Flow Strip
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                    ),
                    child: Row(
                      children: [
                        _buildHeroStepPill('1', 'Choose Plan'),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 3),
                          child: Icon(Icons.chevron_right_rounded, size: 14, color: Colors.white30),
                        ),
                        _buildHeroStepPill('2', 'Set Schedule'),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 3),
                          child: Icon(Icons.chevron_right_rounded, size: 14, color: Colors.white30),
                        ),
                        _buildHeroStepPill('3', 'Match Coach'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 24),

          // ── 2b. Book by Plan: Interactive Fixed Plans Spotlight ──
          _SectionHeader(
            title: 'BOOK BY PLAN',
            actionLabel: 'Compare all',
            sf: sf,
            onAction: () {
              HapticFeedback.lightImpact();
              Navigator.push(
                context,
                appleRoute(
                  ClientPlanBookingFlowScreen(
                    clientGender: clientGender,
                    clientId: uid,
                    clientProfile: clientProfile,
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          StreamBuilder<List<TrainingPlanModel>>(
            stream: _plansStream,
            initialData: TrainingPlanModel.platformPackages,
            builder: (context, planSnap) {
              final plans = (planSnap.data != null && planSnap.data!.isNotEmpty)
                  ? planSnap.data!
                  : TrainingPlanModel.platformPackages;
              final safeIdx = _selectedHomePlanIndex.clamp(0, plans.length - 1);
              final baseSingleSessionRate = plans
                  .map((p) => p.pricePerSession)
                  .reduce((a, b) => a > b ? a : b);

              String planOutcomeHeadline(TrainingPlanModel p) {
                if (p.validityDays <= 1) return 'TRY ZERO-COMMITMENT';
                if (p.validityDays <= 3) return 'EXPERIENCE THE METHOD';
                if (p.validityDays <= 7) return 'BUILD YOUR FIRST HABIT';
                if (p.validityDays <= 30) return 'MOST CHOSEN • BEST VALUE';
                if (p.validityDays <= 90) return 'VISIBLE TRANSFORMATION';
                return 'PEAK LIFESTYLE COMMITMENT';
              }

              String planAudienceHint(TrainingPlanModel p) {
                if (p.validityDays <= 1) {
                  return 'One guided 1-on-1 session to test your coach & comfort first.';
                }
                if (p.validityDays <= 3) {
                  return 'Feel your form, energy & coaching rhythm before going longer.';
                }
                if (p.validityDays <= 7) {
                  return 'A focused 7-day reset to lock in consistency effortlessly.';
                }
                if (p.validityDays <= 30) {
                  return 'The sweet spot for real strength, stamina & visible results.';
                }
                if (p.validityDays <= 90) {
                  return 'Structured progression for lasting body recomposition.';
                }
                return 'Full personal coaching partnership for total transformation.';
              }

              IconData planTierIcon(TrainingPlanModel p) {
                if (p.validityDays <= 1) return Iconsax.flash_1;
                if (p.validityDays <= 3) return Iconsax.timer_1;
                if (p.validityDays <= 7) return Iconsax.calendar_tick;
                if (p.validityDays <= 30) return Iconsax.crown_1;
                if (p.validityDays <= 90) return Iconsax.award;
                return Iconsax.cup;
              }

              Widget promiseItem(IconData icon, String title, String subtitle) {
                return Expanded(
                  child: Column(
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFD1FAE5)),
                        ),
                        child: Icon(icon, size: 15, color: const Color(0xFF047857)),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF064E3B),
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 9.5,
                          color: Color(0xFF047857),
                        ),
                      ),
                    ],
                  ),
                );
              }

              Widget stepItem(String num, String title, String desc) {
                return Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        num,
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF15803D),
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: kDark,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        desc,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 10,
                          color: Color(0xFF6B7280),
                          height: 1.25,
                        ),
                      ),
                    ],
                  ),
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Risk-Reversal Promise Card (Loss Aversion / Zero-Friction) ──
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFF0FDF4), Color(0xFFECFDF5)],
                      ),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        promiseItem(Iconsax.wallet_check, '₹0 Upfront', 'Pay after session'),
                        const SizedBox(width: 6),
                        promiseItem(Iconsax.shield_tick, 'ID-Verified', 'Screened coaches'),
                        const SizedBox(width: 6),
                        promiseItem(Iconsax.lock_1, 'Fixed Price', 'No hidden fees'),
                      ],
                    ),
                  ),

                  ...List.generate(plans.length, (idx) {
                    final plan = plans[idx];
                    final isPopular = plan.popular;
                    final isSelected = idx == safeIdx;
                    final perSession = plan.pricePerSession.round();
                    final anchorTotal = (baseSingleSessionRate * plan.sessionsCount).round();
                    final rupeeSavings =
                        anchorTotal > plan.price ? (anchorTotal - plan.price).round() : 0;
                    final primaryText = isPopular ? Colors.white : kDark;
                    final secondaryText = isPopular
                        ? Colors.white.withValues(alpha: 0.76)
                        : const Color(0xFF4B5563);
                    final mutedText = isPopular
                        ? Colors.white.withValues(alpha: 0.56)
                        : const Color(0xFF71717A);

                    Widget metaChip(IconData icon, String text) {
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: isPopular
                              ? Colors.white.withValues(alpha: 0.08)
                              : const Color(0xFFF8F9FA),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isPopular
                                ? Colors.white.withValues(alpha: 0.14)
                                : const Color(0xFFE5E7EB),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              icon,
                              size: 12.5,
                              color: isPopular ? kLime : const Color(0xFF374151),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              text,
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: isPopular ? Colors.white : const Color(0xFF1F2937),
                              ),
                            ),
                          ],
                        ),
                      );
                    }

                    return Padding(
                      padding: EdgeInsets.only(bottom: idx == plans.length - 1 ? 0 : 14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(22),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedHomePlanIndex = idx);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          width: double.infinity,
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            gradient: isPopular
                                ? const LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [Color(0xFF0D0F14), Color(0xFF1A1E28)],
                                  )
                                : null,
                            color: isPopular ? null : Colors.white,
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(
                              color: isPopular
                                  ? kLime.withValues(alpha: 0.6)
                                  : (isSelected ? kDark : const Color(0xFFE5E7EB)),
                              width: isPopular ? 1.5 : (isSelected ? 1.3 : 1),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: isPopular
                                    ? Colors.black.withValues(alpha: 0.24)
                                    : Colors.black.withValues(alpha: 0.045),
                                blurRadius: isPopular ? 26 : 16,
                                offset: Offset(0, isPopular ? 11 : 5),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Outcome Eyebrow (Goal-Framing)
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isPopular
                                          ? kLime.withValues(alpha: 0.14)
                                          : const Color(0xFFF3F4F6),
                                      borderRadius: BorderRadius.circular(999),
                                      border: isPopular
                                          ? Border.all(
                                              color: kLime.withValues(alpha: 0.35),
                                            )
                                          : null,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (isPopular) ...[
                                          const Icon(
                                            Iconsax.crown_1,
                                            size: 11,
                                            color: kLime,
                                          ),
                                          const SizedBox(width: 4),
                                        ],
                                        Text(
                                          planOutcomeHeadline(plan),
                                          style: TextStyle(
                                            fontFamily: 'Outfit',
                                            fontSize: 9.2,
                                            fontWeight: FontWeight.w700,
                                            color: isPopular
                                                ? kLime
                                                : const Color(0xFF4B5563),
                                            letterSpacing: 0.7,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (rupeeSavings > 0) ...[
                                    const Spacer(),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isPopular
                                            ? const Color(0xFF14532D).withValues(alpha: 0.65)
                                            : const Color(0xFFECFDF5),
                                        borderRadius: BorderRadius.circular(999),
                                        border: Border.all(
                                          color: isPopular
                                              ? const Color(0xFF4ADE80).withValues(alpha: 0.4)
                                              : const Color(0xFFA7F3D0),
                                        ),
                                      ),
                                      child: Text(
                                        'SAVE ₹$rupeeSavings',
                                        style: TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w700,
                                          color: isPopular
                                              ? const Color(0xFF86EFAC)
                                              : const Color(0xFF047857),
                                          letterSpacing: 0.4,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 14),

                              // Title + Price Anchor
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: isPopular
                                          ? kLime.withValues(alpha: 0.14)
                                          : const Color(0xFFF3F4F6),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: isPopular
                                            ? kLime.withValues(alpha: 0.25)
                                            : const Color(0xFFE5E7EB),
                                      ),
                                    ),
                                    child: Icon(
                                      planTierIcon(plan),
                                      size: 20,
                                      color: isPopular ? kLime : kDark,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          plan.title,
                                          style: TextStyle(
                                            fontFamily: 'Outfit',
                                            fontSize: (19.0 * sf).clamp(17.0, 21.5),
                                            fontWeight: FontWeight.w700,
                                            color: primaryText,
                                            letterSpacing: -0.4,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          planAudienceHint(plan),
                                          style: TextStyle(
                                            fontFamily: 'Outfit',
                                            fontSize: 12,
                                            color: secondaryText,
                                            height: 1.35,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      if (rupeeSavings > 0)
                                        Text(
                                          '₹$anchorTotal',
                                          style: TextStyle(
                                            fontFamily: 'Outfit',
                                            fontSize: 11,
                                            color: mutedText,
                                            decoration: TextDecoration.lineThrough,
                                            decorationColor: mutedText,
                                          ),
                                        ),
                                      Text(
                                        plan.formattedPrice,
                                        style: TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: (22.0 * sf).clamp(19.0, 25.0),
                                          fontWeight: FontWeight.w700,
                                          color: primaryText,
                                          letterSpacing: -0.6,
                                          height: 1.05,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '₹$perSession / session',
                                        style: TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: 10.5,
                                          color: isPopular ? kLime : const Color(0xFF047857),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),

                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                child: Divider(
                                  height: 1,
                                  thickness: 1,
                                  color: isPopular
                                      ? Colors.white.withValues(alpha: 0.1)
                                      : const Color(0xFFF1F3F5),
                                ),
                              ),

                              Wrap(
                                spacing: 7,
                                runSpacing: 7,
                                children: [
                                  metaChip(
                                    Iconsax.activity,
                                    '${plan.sessionsCount} session${plan.sessionsCount > 1 ? 's' : ''}',
                                  ),
                                  metaChip(
                                    Iconsax.calendar_1,
                                    '${plan.validityDays} day${plan.validityDays > 1 ? 's' : ''}',
                                  ),
                                  metaChip(
                                    Iconsax.clock,
                                    '${plan.sessionDurationMinutes} min each',
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),

                              // Low-Friction Action Button
                              SizedBox(
                                width: double.infinity,
                                height: 48,
                                child: ElevatedButton.icon(
                                  onPressed: () {
                                    HapticFeedback.lightImpact();
                                    setState(() => _selectedHomePlanIndex = idx);
                                    Navigator.push(
                                      context,
                                      appleRoute(
                                        ClientPlanBookingFlowScreen(
                                          clientGender: clientGender,
                                          clientId: uid,
                                          clientProfile: clientProfile,
                                          initialPlan: plan,
                                          initialStep: 1,
                                        ),
                                      ),
                                    );
                                  },
                                  iconAlignment: IconAlignment.end,
                                  icon: Icon(
                                    Icons.arrow_forward_rounded,
                                    size: 17,
                                    color: isPopular ? kDark : kLime,
                                  ),
                                  label: Text(
                                    'Start ${plan.title}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: isPopular ? kDark : Colors.white,
                                      letterSpacing: 0.1,
                                    ),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: isPopular ? kLime : kDark,
                                    foregroundColor: isPopular ? kDark : Colors.white,
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 9),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Iconsax.verify,
                                    size: 12.5,
                                    color: isPopular ? kLime : const Color(0xFF059669),
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      isPopular
                                          ? '₹0 due today • Pay only after your session'
                                          : 'Verified coach assigned • ₹0 upfront',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w500,
                                        color: mutedText,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),

                  // ── Calm 3-Step Transparency Strip (Certainty & Clarity) ──
                  const SizedBox(height: 18),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF9FAFB),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFE5E7EB)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'HOW IT WORKS',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF6B7280),
                            letterSpacing: 0.9,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            stepItem('01', 'Pick a Plan', 'Choose duration & time slot'),
                            const SizedBox(width: 10),
                            stepItem('02', 'Coach Accepts', 'ID-verified trainer assigned'),
                            const SizedBox(width: 10),
                            stepItem('03', 'Train & Pay', 'Zero risk, pay after session'),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),

                  ],
                  const SizedBox(height: 28),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildHeroStepPill(String num, String label) {
    return Expanded(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 17,
            height: 17,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.12),
              shape: BoxShape.circle,
              border: Border.all(color: kLime.withValues(alpha: 0.55), width: 0.9),
            ),
            alignment: Alignment.center,
            child: Text(
              num,
              style: const TextStyle(
                fontFamily: 'Outfit',
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                color: kLime,
              ),
            ),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 10.5,
                fontWeight: FontWeight.w500,
                color: Colors.white.withValues(alpha: 0.88),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 3: MESSAGES
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildMessagesTab({
    required BuildContext context,
    required double sf,
    required String uid,
    required String displayName,
    required Gender clientGender,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Messages',
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (22.0 * sf).clamp(18.0, 26.0),
              fontWeight: FontWeight.w600,
              color: kDark,
            ),
          ),

          const SizedBox(height: 14),

          // Message Thread Previews
          Expanded(
            child: StreamBuilder<List<ConversationModel>>(
              stream: _conversationsStream,
              builder: (context, snap) {
                final conversations = snap.data ?? [];

                if (conversations.isEmpty) {
                  // Check if client has any booked trainers to start conversations with
                  return StreamBuilder<List<BookingModel>>(
                    stream: _clientBookingsStream,
                    builder: (context, bookingSnap) {
                      final bookings = bookingSnap.data ?? [];
                      final uniqueBookedTrainers = <String, BookingModel>{};
                      for (final b in bookings) {
                        if (!uniqueBookedTrainers.containsKey(b.trainerId)) {
                          uniqueBookedTrainers[b.trainerId] = b;
                        }
                      }

                      if (uniqueBookedTrainers.isEmpty) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24.0),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Iconsax.message_notif, size: 48, color: Color(0xFFB0B0B0)),
                                const SizedBox(height: 14),
                                Text(
                                  'Messages',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: (18.0 * sf).clamp(16.0, 20.0),
                                    fontWeight: FontWeight.w600,
                                    color: kDark,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Your conversations with trainers will appear here.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: (12.0 * sf).clamp(11.0, 13.5),
                                    color: kGrey,
                                  ),
                                ),
                                const SizedBox(height: 20),
                                ElevatedButton(
                                  onPressed: () => _switchTab(0),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: kDark,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                                  ),
                                  child: const Text(
                                    'View Fixed Plans',
                                    style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w500, color: kLime),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }

                      // If client has booked trainers but no active message thread yet:
                      return ListView(
                        physics: const BouncingScrollPhysics(),
                        children: [
                          Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Column(
                                children: [
                                  const Icon(Iconsax.message_notif, size: 40, color: Color(0xFFB0B0B0)),
                                  const SizedBox(height: 10),
                                  Text(
                                    'Messages',
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: (16.0 * sf).clamp(14.0, 18.0),
                                      fontWeight: FontWeight.w600,
                                      color: kDark,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Your conversations with trainers will appear here.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: (11.5 * sf).clamp(10.5, 12.5),
                                      color: kGrey,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Your Booked Trainers',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (14.0 * sf).clamp(13.0, 16.0),
                              fontWeight: FontWeight.w700,
                              color: kDark,
                            ),
                          ),
                          const SizedBox(height: 10),
                          ...uniqueBookedTrainers.values.map((booking) {
                            return _buildBookedTrainerStartCard(booking, uid, displayName, sf);
                          }),
                        ],
                      );
                    },
                  );
                }

                return ListView.separated(
                  physics: const BouncingScrollPhysics(),
                  itemCount: conversations.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final conv = conversations[index];
                    return _buildConversationListItem(conv, sf);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConversationListItem(ConversationModel conv, double sf) {
    final timeStr = conv.lastMessageAt != null ? _formatMessageTime(conv.lastMessageAt!) : '';

    return InkWell(
      onTap: () {
        HapticFeedback.lightImpact();
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ClientChatScreen(conversation: conv),
          ),
        );
      },
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: conv.clientUnreadCount > 0 ? kDark.withValues(alpha: 0.18) : const Color(0xFFEEEEEE),
            width: conv.clientUnreadCount > 0 ? 1.5 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.02),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Row(
          children: [
            Stack(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: kDark,
                  backgroundImage: resolveAppImageProvider(conv.trainerPhotoUrl),
                  child: (conv.trainerPhotoUrl == null || conv.trainerPhotoUrl!.isEmpty)
                      ? Text(
                          conv.trainerName.isNotEmpty ? conv.trainerName[0].toUpperCase() : 'T',
                          style: const TextStyle(fontFamily: 'Outfit', color: kLime, fontWeight: FontWeight.w600),
                        )
                      : null,
                ),
                Positioned(
                  bottom: 0,
                  right: 0,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: const Color(0xFF16A34A),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          conv.trainerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: (13.5 * sf).clamp(12.5, 15.0),
                            fontWeight: conv.clientUnreadCount > 0 ? FontWeight.w600 : FontWeight.w700,
                            color: kDark,
                          ),
                        ),
                      ),
                      Text(
                        timeStr,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: (10.0 * sf).clamp(9.0, 11.0),
                          color: conv.clientUnreadCount > 0 ? kDark : const Color(0xFF9CA3AF),
                          fontWeight: conv.clientUnreadCount > 0 ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          conv.lastMessage.isNotEmpty ? conv.lastMessage : 'Tap to start conversation',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: (11.0 * sf).clamp(10.0, 12.5),
                            color: conv.clientUnreadCount > 0 ? kDark : kGrey,
                            fontWeight: conv.clientUnreadCount > 0 ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                      ),
                      if (conv.clientUnreadCount > 0)
                        Container(
                          margin: const EdgeInsets.only(left: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: kDark,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${conv.clientUnreadCount}',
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
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBookedTrainerStartCard(BookingModel booking, String uid, String displayName, double sf) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEEEEEE)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: kDark,
            backgroundImage: resolveAppImageProvider(booking.trainerPhotoUrl),
            child: (booking.trainerPhotoUrl == null || booking.trainerPhotoUrl!.isEmpty)
                ? Text(
                    booking.displayTrainerName.isNotEmpty ? booking.displayTrainerName[0].toUpperCase() : 'T',
                    style: const TextStyle(fontFamily: 'Outfit', color: kLime, fontWeight: FontWeight.w600),
                  )
                : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  booking.displayTrainerName,
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (13.5 * sf).clamp(12.5, 15.0),
                    fontWeight: FontWeight.w700,
                    color: kDark,
                  ),
                ),
                Text(
                  'Booked Trainer • Ready to chat',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: (10.5 * sf).clamp(9.5, 11.5),
                    color: const Color(0xFF16A34A),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              HapticFeedback.lightImpact();
              final conv = await ChatService.instance.getOrCreateConversation(
                clientId: uid,
                trainerId: booking.trainerId,
                trainerName: booking.displayTrainerName,
                trainerPhotoUrl: booking.trainerPhotoUrl,
                clientName: displayName,
                bookingId: booking.id,
              );
              if (mounted) {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ClientChatScreen(conversation: conv),
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: kDark,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              elevation: 0,
            ),
            child: const Text(
              'Chat',
              style: TextStyle(fontFamily: 'Outfit', fontSize: 11, fontWeight: FontWeight.w500, color: kLime),
            ),
          ),
        ],
      ),
    );
  }

  String _formatMessageTime(DateTime dt) {
    final now = DateTime.now();
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    final min = dt.minute.toString().padLeft(2, '0');
    final timeStr = '$hour:$min $period';

    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return timeStr;
    } else if (dt.year == now.year && dt.month == now.month && dt.day == now.day - 1) {
      return 'Yesterday';
    } else {
      return '${dt.day}/${dt.month}';
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 4: PROFILE
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildProfileTab({
    required BuildContext context,
    required double sf,
    required String uid,
    required UserModel? clientUser,
    required ClientProfileModel? clientProfile,
    required String displayName,
    required Gender clientGender,
    required String cityName,
    required String preferredVenue,
  }) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      physics: const BouncingScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'My Profile',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: (22.0 * sf).clamp(19.0, 26.0),
                  fontWeight: FontWeight.w700,
                  color: kDark,
                  letterSpacing: -0.4,
                ),
              ),
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Iconsax.setting_2, size: 20, color: kDark),
                    tooltip: 'Settings',
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ClientSettingsScreen(
                            clientId: uid,
                            clientName: displayName,
                            clientEmail: clientUser?.email,
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 4),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ClientProfileSetupScreen(isEditMode: true),
                        ),
                      );
                    },
                    icon: const Icon(Iconsax.edit_2, size: 14, color: kDark),
                    label: const Text(
                      'Edit',
                      style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w500, color: kDark, fontSize: 12),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFFCCCCCC)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    ),
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 16),

          // User Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFF9FAFB),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFEEEEEE)),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: kDark,
                  backgroundImage: resolveAppImageProvider(clientUser?.photoUrl),
                  child: (clientUser?.photoUrl == null || clientUser!.photoUrl!.isEmpty)
                      ? Text(
                          displayName.isNotEmpty ? displayName[0].toUpperCase() : 'A',
                          style: const TextStyle(fontFamily: 'Outfit', fontSize: 22, color: kLime, fontWeight: FontWeight.w600),
                        )
                      : null,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        displayName,
                        style: const TextStyle(fontFamily: 'Outfit', fontSize: 16, fontWeight: FontWeight.w600, color: kDark),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        clientUser?.email ?? '',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontFamily: 'Outfit', fontSize: 11, color: kGrey),
                      ),
                      if (clientUser?.phoneNumber != null && clientUser!.phoneNumber!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          clientUser.phoneNumber!,
                          style: const TextStyle(fontFamily: 'Outfit', fontSize: 11, color: Color(0xFF666666)),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Clean, minimal menu (Saved Locations, Help & Support, Settings)
          Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Color(0xFFEEEEEE)),
            ),
            child: Column(
              children: [
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF9FAFB),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Iconsax.location, size: 19, color: kDark),
                  ),
                  title: const Text(
                    'Saved Locations',
                    style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600, fontSize: 13.5, color: kDark),
                  ),
                  subtitle: Text(
                    cityName.isNotEmpty ? cityName : 'Manage workout address',
                    style: const TextStyle(fontFamily: 'Outfit', fontSize: 11.5, color: Color(0xFF6B7280)),
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 13, color: Color(0xFF9CA3AF)),
                  onTap: () {
                    HapticFeedback.lightImpact();
                    Navigator.push(
                      context,
                      appleRoute(SavedLocationsScreen(clientId: uid)),
                    );
                  },
                ),
                const Divider(height: 1, indent: 56, endIndent: 16, color: Color(0xFFF3F4F6)),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF9FAFB),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Iconsax.info_circle, size: 19, color: kDark),
                  ),
                  title: const Text(
                    'Help & Support',
                    style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600, fontSize: 13.5, color: kDark),
                  ),
                  subtitle: const Text(
                    'FAQs and support requests',
                    style: TextStyle(fontFamily: 'Outfit', fontSize: 11.5, color: Color(0xFF6B7280)),
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 13, color: Color(0xFF9CA3AF)),
                  onTap: () {
                    HapticFeedback.lightImpact();
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ClientHelpSupportScreen(
                          clientId: uid,
                          clientName: displayName,
                          clientEmail: clientUser?.email,
                        ),
                      ),
                    );
                  },
                ),
                const Divider(height: 1, indent: 56, endIndent: 16, color: Color(0xFFF3F4F6)),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF9FAFB),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Iconsax.setting_2, size: 19, color: kDark),
                  ),
                  title: const Text(
                    'Settings',
                    style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600, fontSize: 13.5, color: kDark),
                  ),
                  subtitle: const Text(
                    'Notifications, security & privacy',
                    style: TextStyle(fontFamily: 'Outfit', fontSize: 11.5, color: Color(0xFF6B7280)),
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 13, color: Color(0xFF9CA3AF)),
                  onTap: () {
                    HapticFeedback.lightImpact();
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ClientSettingsScreen(
                          clientId: uid,
                          clientName: displayName,
                          clientEmail: clientUser?.email,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          // Sign Out Action
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => showLogoutDialog(context),
              icon: const Icon(Iconsax.logout, color: Color(0xFFDC2626), size: 16),
              label: const Text(
                'Sign Out',
                style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w500, color: Color(0xFFDC2626)),
              ),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xFFFECACA)),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),

          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// HELPER COMPONENTS
// ═════════════════════════════════════════════════════════════════════════════

class _SectionHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final double sf;

  const _SectionHeader({
    required this.title,
    this.actionLabel,
    this.onAction,
    required this.sf,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (11.5 * sf).clamp(10.5, 13.0),
              fontWeight: FontWeight.w600,
              color: const Color(0xFF888888),
              letterSpacing: 0.8,
            ),
          ),
        ),
        if (actionLabel != null)
          InkWell(
            onTap: onAction,
            child: Text(
              actionLabel!,
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: (11.0 * sf).clamp(10.0, 12.5),
                fontWeight: FontWeight.w700,
                color: kDark,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
      ],
    );
  }
}

