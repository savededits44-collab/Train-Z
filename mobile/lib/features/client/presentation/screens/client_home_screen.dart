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
import '../../../../services/support_service.dart';
import '../../../../shared/models/booking_model.dart';
import '../../../../shared/models/client_address_model.dart';
import '../../../../shared/models/client_profile_model.dart';
import '../../../../shared/models/conversation_model.dart';
import '../../../../shared/models/support_ticket_model.dart';
import '../../../../shared/models/trainer_profile_model.dart';
import '../../../../shared/models/training_plan_model.dart';
import '../../../../shared/models/user_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';
import '../../../../widgets/design_system.dart';
import '../../../../widgets/logout_dialog.dart';
import '../widgets/client_bottom_nav.dart';
import '../widgets/client_location_sheet.dart';
import '../widgets/client_trainer_card.dart';
import '../widgets/client_upcoming_session_card.dart';
import '../widgets/trainer_filter_sheet.dart';
import 'client_booking_confirmation_screen.dart';
import 'client_booking_detail_screen.dart';
import 'client_chat_screen.dart';
import 'client_help_support_screen.dart';
import 'client_my_bookings_screen.dart';
import 'client_notifications_screen.dart';
import 'client_plan_booking_flow_screen.dart';
import 'client_profile_setup_screen.dart';
import 'client_settings_screen.dart';
import 'client_support_tickets_screen.dart';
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
  final TextEditingController _findTrainerSearchController = TextEditingController();
  final ScrollController _homeScrollController = ScrollController();
  final ScrollController _findTrainerScrollController = ScrollController();

  String _searchFilter = '';
  String _selectedSpecialty = 'All';
  final String _sortBy = 'rating'; // 'rating', 'experience', 'relevance'
  int _selectedHomePlanIndex = 3; // Default to popular 1 Month plan
  int _trainerLimit = 10;
  DateTime? _lastLimitBumpAt;
  DateTime? _lastBackPressedAt;
  TrainerFilterState _filterState = const TrainerFilterState();

  // Cached streams so setState (search, tabs, filters) never recreates Firestore listeners
  Stream<UserModel?>? _userProfileStream;

  String? _cachedUid;
  Stream<ClientProfileModel?>? _clientProfileStream;
  Stream<List<ClientAddressModel>>? _addressesStream;
  Stream<List<BookingModel>>? _clientBookingsStream;
  Stream<int>? _unreadCountStream;
  Stream<List<ConversationModel>>? _conversationsStream;
  Stream<List<SupportTicketModel>>? _supportTicketsStream;

  Stream<List<TrainingPlanModel>>? _plansStream;

  Gender? _cachedDiscoverGender;
  String? _cachedDiscoverCityId;
  int? _cachedDiscoverLimit;
  Stream<List<TrainerDisplayModel>>? _discoverTrainersStream;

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
      _supportTicketsStream = SupportService.instance.streamClientTickets(uid);
    } else {
      _clientProfileStream ??= FirestoreService().streamClientProfile(uid);
      _addressesStream ??= ClientAddressService.instance.streamAddresses(uid);
    }
  }

  Stream<List<TrainerDisplayModel>> _getDiscoverTrainersStream(
    Gender gender,
    String cityId,
  ) {
    if (_discoverTrainersStream == null ||
        _cachedDiscoverGender != gender ||
        _cachedDiscoverCityId != cityId ||
        _cachedDiscoverLimit != _trainerLimit) {
      _cachedDiscoverGender = gender;
      _cachedDiscoverCityId = cityId;
      _cachedDiscoverLimit = _trainerLimit;
      _discoverTrainersStream = FirestoreService().streamApprovedTrainersDisplay(
        clientGender: gender,
        cityId: cityId,
        limit: _trainerLimit,
      );
    }
    return _discoverTrainersStream!;
  }

  @override
  void initState() {
    super.initState();
    _currentTab = widget.initialTab;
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
    _findTrainerScrollController.addListener(_onFindTrainerScroll);
  }

  void _onFindTrainerScroll() {
    if (_trainerLimit >= 100) return;
    if (_findTrainerScrollController.hasClients &&
        _findTrainerScrollController.position.pixels >=
            _findTrainerScrollController.position.maxScrollExtent - 200) {
      final now = DateTime.now();
      if (_lastLimitBumpAt != null &&
          now.difference(_lastLimitBumpAt!).inMilliseconds < 600) {
        return;
      }
      _lastLimitBumpAt = now;
      if (mounted) {
        setState(() {
          _trainerLimit += 10;
        });
      }
    }
  }

  @override
  void dispose() {
    _tabAnimController.dispose();
    _findTrainerSearchController.dispose();
    _homeScrollController.dispose();
    _findTrainerScrollController.dispose();
    super.dispose();
  }

  void _switchTab(int tabIndex, {String? searchQuery}) {
    final changed = _currentTab != tabIndex;
    setState(() {
      _currentTab = tabIndex;
      _visitedTabs.add(tabIndex);
      if (searchQuery != null) {
        _findTrainerSearchController.text = searchQuery;
        _searchFilter = searchQuery;
      }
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

                  // TAB 1: Find Trainer
                  if (_visitedTabs.contains(1))
                    RepaintBoundary(
                      child: _buildFindTrainerTab(
                        context: context,
                        sf: sf,
                        uid: uid,
                        clientGender: clientGender,
                        selectedCityId: selectedCityId,
                        cityName: cityName,
                      ),
                    )
                  else
                    const SizedBox.shrink(),

                  // TAB 2: Bookings (Full My Bookings section)
                  if (_visitedTabs.contains(2))
                    RepaintBoundary(
                      child: ClientMyBookingsScreen(
                        clientId: uid,
                        onBookNew: () => _switchTab(1),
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

          // ── 2. Active & Upcoming Bookings (Confirmed, Rescheduled, Pending, or Reserved) ──
          StreamBuilder<List<BookingModel>>(
            stream: _clientBookingsStream,
            builder: (context, bookingSnap) {
              if (!bookingSnap.hasData) return const SizedBox.shrink();

              final now = DateTime.now();
              final todayStart = DateTime(now.year, now.month, now.day);

              final activeBookings = (bookingSnap.data ?? [])
                  .where((b) {
                    if (b.sessionDate.isBefore(todayStart)) return false;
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

              if (activeBookings.isEmpty) return const SizedBox.shrink();

              final hasConfirmed = activeBookings.any(
                (b) =>
                    b.status == BookingStatus.confirmed ||
                    b.status == BookingStatus.rescheduled,
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SectionHeader(
                    title: hasConfirmed ? 'UPCOMING SESSIONS' : 'YOUR BOOKINGS',
                    actionLabel: 'View All',
                    sf: sf,
                    onAction: () => _switchTab(2),
                  ),
                  const SizedBox(height: 12),
                  ...activeBookings.take(2).map((booking) {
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
              );
            },
          ),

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
                    'Book a fixed plan at your preferred time, or choose your own specific trainer directly.',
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
              final selected = plans[safeIdx];
              final perSession = selected.pricePerSession.round();

              String planAudienceHint(TrainingPlanModel p) {
                if (p.validityDays <= 1) return 'Single 1-on-1 trial session';
                if (p.validityDays <= 3) return 'Short starter block for form & rhythm';
                if (p.validityDays <= 7) return '7-day guided consistency reset';
                if (p.validityDays <= 30) return 'Recommended for visible monthly progress';
                if (p.validityDays <= 90) return 'Structured strength & body recomposition';
                return 'Complete long-term personal transformation';
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Horizontal Duration Selector Pills
                  SizedBox(
                    height: 38,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      itemCount: plans.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, idx) {
                        final p = plans[idx];
                        final active = idx == safeIdx;
                        final shortName = p.title.contains('6-Month') ? '6 Months' : p.title;
                        return InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _selectedHomePlanIndex = idx);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
                            decoration: BoxDecoration(
                              color: active ? kDark : const Color(0xFFF5F6F8),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: active ? kDark : const Color(0xFFE8EAEE),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (p.popular) ...[
                                  Container(
                                    width: 5.5,
                                    height: 5.5,
                                    margin: const EdgeInsets.only(right: 6),
                                    decoration: BoxDecoration(
                                      color: active ? kLime : const Color(0xFF15803D),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ],
                                Text(
                                  shortName,
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 12,
                                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                                    color: active ? Colors.white : const Color(0xFF374151),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),

                  const SizedBox(height: 12),

                  // Clean Luxury Spotlight Plan Card
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: Container(
                      key: ValueKey(selected.id),
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFFEAECEF), width: 1),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.035),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            selected.title,
                                            style: TextStyle(
                                              fontFamily: 'Outfit',
                                              fontSize: (19.0 * sf).clamp(17.0, 22.0),
                                              fontWeight: FontWeight.w700,
                                              color: kDark,
                                              letterSpacing: -0.4,
                                            ),
                                          ),
                                        ),
                                        if (selected.popular) ...[
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: kDark,
                                              borderRadius: BorderRadius.circular(999),
                                            ),
                                            child: const Text(
                                              'POPULAR',
                                              style: TextStyle(
                                                fontFamily: 'Outfit',
                                                fontSize: 9,
                                                fontWeight: FontWeight.w700,
                                                color: kLime,
                                                letterSpacing: 0.6,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      planAudienceHint(selected),
                                      style: const TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                        color: Color(0xFF52525B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    selected.formattedPrice,
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: (21.0 * sf).clamp(18.0, 24.0),
                                      fontWeight: FontWeight.w700,
                                      color: kDark,
                                      letterSpacing: -0.5,
                                    ),
                                  ),
                                  Text(
                                    '₹$perSession per session',
                                    style: const TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 11,
                                      color: Color(0xFF71717A),
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            selected.description,
                            style: const TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 12.5,
                              color: Color(0xFF52525B),
                              height: 1.45,
                            ),
                          ),
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 14),
                            child: Divider(height: 1, thickness: 1, color: Color(0xFFF1F3F5)),
                          ),
                          Wrap(
                            spacing: 7,
                            runSpacing: 7,
                            children: [
                              _buildPlanFeatureBadge(
                                Iconsax.activity,
                                '${selected.sessionsCount} session${selected.sessionsCount > 1 ? 's' : ''}',
                              ),
                              _buildPlanFeatureBadge(
                                Iconsax.calendar_1,
                                '${selected.validityDays} day${selected.validityDays > 1 ? 's' : ''} validity',
                              ),
                              _buildPlanFeatureBadge(
                                Iconsax.clock,
                                '${selected.sessionDurationMinutes} min / session',
                              ),
                              if (selected.savingsPercent > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF2F8E8),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: const Color(0xFFDCECC4)),
                                  ),
                                  child: Text(
                                    'Save ${selected.savingsPercent}%',
                                    style: const TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF365314),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            height: 46,
                            child: ElevatedButton.icon(
                              onPressed: () {
                                HapticFeedback.lightImpact();
                                Navigator.push(
                                  context,
                                  appleRoute(
                                    ClientPlanBookingFlowScreen(
                                      clientGender: clientGender,
                                      clientId: uid,
                                      clientProfile: clientProfile,
                                      initialPlan: selected,
                                      initialStep: 1,
                                    ),
                                  ),
                                );
                              },
                              iconAlignment: IconAlignment.end,
                              icon: const Icon(
                                Icons.arrow_forward_rounded,
                                size: 17,
                                color: kDark,
                              ),
                              label: Text(
                                'Continue · Select Day & Time',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: kDark,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: kLime,
                                foregroundColor: kDark,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(13),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Center(
                            child: Text(
                              'Next: choose your start date & hour to view available coaches',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 11,
                                color: Color(0xFF71717A),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),

          const SizedBox(height: 24),

          // ── 3. Direct Coach Selection ──
          _SectionHeader(
            title: 'OR BOOK DIRECTLY',
            sf: sf,
          ),
          const SizedBox(height: 12),

          AppleEntrance(
            index: 2,
            offsetY: 0.035,
            child: _ChooseSpecificTrainerCard(
              sf: sf,
              onTap: () {
                HapticFeedback.lightImpact();
                _switchTab(1);
              },
            ),
          ),

          const SizedBox(height: 28),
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

  Widget _buildPlanFeatureBadge(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F6F8),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: const Color(0xFF52525B)),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Outfit',
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1F2937),
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 1: FIND TRAINER
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildFindTrainerTab({
    required BuildContext context,
    required double sf,
    required String uid,
    required Gender clientGender,
    required String selectedCityId,
    required String cityName,
  }) {
    final effectiveCityId = _filterState.cityId ?? selectedCityId;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Choose Specific Trainer',
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (21.0 * sf).clamp(18.0, 24.0),
              fontWeight: FontWeight.w700,
              color: kDark,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            'Compare verified coaches, review live schedules & specialties, then book.',
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (12.0 * sf).clamp(11.0, 13.5),
              color: const Color(0xFF71717A),
            ),
          ),
          const SizedBox(height: 12),

          // ── Classic Single Search Bar + Filter Button ──
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 48,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF7F7F7),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFEEEEEE)),
                  ),
                  child: TextField(
                    controller: _findTrainerSearchController,
                    onChanged: (val) => setState(() => _searchFilter = val.trim().toLowerCase()),
                    decoration: InputDecoration(
                      hintText: 'Search trainers...',
                      hintStyle: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (13.0 * sf).clamp(12.0, 14.5),
                        color: const Color(0xFFA0A0A0),
                      ),
                      prefixIcon: const Icon(Iconsax.search_normal_1, color: kDark, size: 18),
                      suffixIcon: _searchFilter.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close, size: 18, color: kGrey),
                              onPressed: () {
                                _findTrainerSearchController.clear();
                                setState(() => _searchFilter = '');
                              },
                            )
                          : null,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              InkWell(
                onTap: () {
                  HapticFeedback.lightImpact();
                  TrainerFilterSheet.show(
                    context,
                    initialFilter: _filterState,
                    onApply: (applied) {
                      setState(() {
                        _filterState = applied;
                        _selectedSpecialty = applied.specializations.isNotEmpty
                            ? applied.specializations.first
                            : 'All';
                      });
                    },
                  );
                },
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: _filterState.hasActiveFilters ? kDark : const Color(0xFFF7F7F7),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _filterState.hasActiveFilters ? kDark : const Color(0xFFEEEEEE),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Iconsax.setting_4,
                        size: 18,
                        color: _filterState.hasActiveFilters ? kLime : kDark,
                      ),
                      if (_filterState.activeFilterCount > 0) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: kLime,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${_filterState.activeFilterCount}',
                            style: const TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: kDark,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // ── Live Trainer Stream List ──
          Expanded(
            child: StreamBuilder<List<TrainerDisplayModel>>(
              stream: _getDiscoverTrainersStream(clientGender, effectiveCityId),
              builder: (context, trainerSnap) {
                if (trainerSnap.connectionState == ConnectionState.waiting) {
                  return const SingleChildScrollView(
                    physics: NeverScrollableScrollPhysics(),
                    child: TrainerListSkeleton(count: 4),
                  );
                }

                if (trainerSnap.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.error_outline, size: 40, color: Color(0xFFEF4444)),
                          const SizedBox(height: 12),
                          Text(
                            'Unable to load trainers',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (14.0 * sf).clamp(13.0, 16.0),
                              fontWeight: FontWeight.w700,
                              color: kDark,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${trainerSnap.error}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (11.0 * sf).clamp(10.0, 12.5),
                              color: kGrey,
                            ),
                          ),
                          const SizedBox(height: 12),
                          ElevatedButton(
                            onPressed: () => setState(() {}),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: kDark,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            child: const Text('Retry', style: TextStyle(fontFamily: 'Outfit', color: Colors.white)),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                var list = trainerSnap.data ?? [];

                // ── Search Query Filter ──
                if (_searchFilter.isNotEmpty) {
                  list = list.where((t) {
                    final q = _searchFilter;
                    final nameMatch = t.displayName.toLowerCase().contains(q);
                    final gymMatch = (t.gymName ?? '').toLowerCase().contains(q);
                    final areaMatch = (t.serviceArea ?? '').toLowerCase().contains(q);
                    final specMatch = t.specialties.any((s) => s.toLowerCase().contains(q));
                    final goalMatch = t.trainingGoals.any((g) => g.toLowerCase().contains(q));
                    final expMatch = t.experienceText.toLowerCase().contains(q) ||
                        '${t.experienceYears} years'.contains(q);
                    final certMatch = t.certifications.any((c) => c.toLowerCase().contains(q));
                    final bioMatch = (t.profile.bio ?? '').toLowerCase().contains(q);
                    return nameMatch ||
                        gymMatch ||
                        areaMatch ||
                        specMatch ||
                        goalMatch ||
                        expMatch ||
                        certMatch ||
                        bioMatch;
                  }).toList();
                }

                // ── Gender Filter ──
                if (_filterState.gender != 'All') {
                  final targetGender = _filterState.gender == 'Male' ? Gender.male : Gender.female;
                  list = list.where((t) => t.gender == targetGender).toList();
                }

                // ── Day & Time Filter (supports exact hour e.g. 7 PM – 8 PM) ──
                if (_filterState.dayOfWeek != null ||
                    _filterState.timeSlot != 'All' ||
                    _filterState.exactHour != null) {
                  list = list
                      .where(
                        (t) => t.isAvailableOn(
                          dayOfWeek: _filterState.dayOfWeek,
                          timePeriod: _filterState.timeSlot,
                          exactHour: _filterState.exactHour,
                        ),
                      )
                      .toList();
                }

                // ── Specialization Filter (friendly keyword match) ──
                if (_filterState.specializations.isNotEmpty) {
                  list = list.where((t) {
                    return _filterState.specializations.any((spec) => _matchesTrainerType(t, spec));
                  }).toList();
                } else if (_selectedSpecialty != 'All') {
                  list = list.where((t) => _matchesTrainerType(t, _selectedSpecialty)).toList();
                }

                // ── Experience Filter ──
                if (_filterState.experienceLevel != 'All') {
                  list = list.where((t) {
                    final exp = t.experienceYears;
                    if (_filterState.experienceLevel == '1-3 years') return exp >= 1 && exp <= 3;
                    if (_filterState.experienceLevel == '3-5 years') return exp >= 3 && exp <= 5;
                    if (_filterState.experienceLevel == '5+ years') return exp >= 5;
                    return true;
                  }).toList();
                }

                // ── Rating Filter ──
                if (_filterState.minRating > 0.0) {
                  list = list.where((t) => t.rating >= _filterState.minRating).toList();
                }

                // ── Available Slots Filter ──
                if (_filterState.availableSlotsOnly) {
                  list = list.where((t) => t.hasAvailableSlots).toList();
                }

                // ── Training Goals Filter ──
                if (_filterState.trainingGoals.isNotEmpty) {
                  list = list.where((t) {
                    return _filterState.trainingGoals.any(
                      (g) => t.trainingGoals.contains(g) || t.specialties.contains(g),
                    );
                  }).toList();
                }

                // ── Sorting ──
                final sortedList = List<TrainerDisplayModel>.from(list);
                switch (_sortBy) {
                  case 'experience':
                    sortedList.sort((a, b) {
                      final cmp = b.experienceYears.compareTo(a.experienceYears);
                      if (cmp != 0) return cmp;
                      return b.rating.compareTo(a.rating);
                    });
                    break;
                  case 'relevance':
                    if (_searchFilter.isNotEmpty) {
                      final q = _searchFilter;
                      sortedList.sort((a, b) {
                        final aName = a.displayName.toLowerCase().contains(q) ? 1 : 0;
                        final bName = b.displayName.toLowerCase().contains(q) ? 1 : 0;
                        if (aName != bName) return bName.compareTo(aName);
                        return b.rating.compareTo(a.rating);
                      });
                    } else {
                      sortedList.sort((a, b) {
                        if (a.hasAvailableSlots != b.hasAvailableSlots) {
                          return a.hasAvailableSlots ? -1 : 1;
                        }
                        return b.rating.compareTo(a.rating);
                      });
                    }
                    break;
                  case 'rating':
                  default:
                    sortedList.sort((a, b) {
                      if (a.hasAvailableSlots != b.hasAvailableSlots) {
                        return a.hasAvailableSlots ? -1 : 1;
                      }
                      final cmp = b.rating.compareTo(a.rating);
                      if (cmp != 0) return cmp;
                      return b.totalReviews.compareTo(a.totalReviews);
                    });
                    break;
                }

                // ── Empty State ──
                if (sortedList.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: const BoxDecoration(
                              color: Color(0xFFF7F7F7),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Iconsax.user_search, size: 36, color: Color(0xFF888888)),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'No trainers found',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (15.0 * sf).clamp(14.0, 17.0),
                              fontWeight: FontWeight.w500,
                              color: kDark,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'No verified trainers match your search or filters. Try expanding your criteria.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (11.0 * sf).clamp(10.0, 12.5),
                              color: kGrey,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            onPressed: () {
                              _findTrainerSearchController.clear();
                              setState(() {
                                _searchFilter = '';
                                _selectedSpecialty = 'All';
                                _filterState = const TrainerFilterState();
                              });
                            },
                            icon: const Icon(Icons.refresh, size: 16, color: kDark),
                            label: const Text(
                              'Reset All Filters',
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: kDark,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: kLime,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                final displayed = sortedList.take(_trainerLimit).toList();
                final hasMore = sortedList.length > _trainerLimit;

                return RefreshIndicator(
                  color: kDark,
                  onRefresh: () async {
                    setState(() {});
                    await Future.delayed(const Duration(milliseconds: 300));
                  },
                  child: ListView.builder(
                    controller: _findTrainerScrollController,
                    physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                    itemCount: displayed.length + (hasMore ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index < displayed.length) {
                        final trainer = displayed[index];
                        return ClientTrainerCard(
                          trainer: trainer,
                          clientGender: clientGender,
                          clientId: uid,
                          onBooked: () => setState(() {}),
                        );
                      } else {
                        // Pagination Load More Card / Button
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16.0),
                          child: Center(
                            child: OutlinedButton(
                              onPressed: () {
                                setState(() {
                                  _trainerLimit += 10;
                                });
                              },
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: Color(0xFFDDDDDD)),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              child: Text(
                                'Load More Coaches (${sortedList.length - _trainerLimit} remaining)',
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: kDark,
                                ),
                              ),
                            ),
                          ),
                        );
                      }
                    },
                  ),
                );
              },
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
                                  onPressed: () => _switchTab(1),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: kDark,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                                  ),
                                  child: const Text(
                                    'Choose Specific Trainer',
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
                  fontSize: (22.0 * sf).clamp(18.0, 26.0),
                  fontWeight: FontWeight.w600,
                  color: kDark,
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

          // Location & Preferences
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFEEEEEE)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Location & Workout Venue',
                      style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700, fontSize: 13, color: kDark),
                    ),
                    InkWell(
                      onTap: () {
                        ClientLocationSheet.show(
                          context,
                          clientId: uid,
                          currentCityId: LocationService.instance.currentCityId,
                          currentVenue: preferredVenue,
                        );
                      },
                      child: const Text(
                        'Change',
                        style: TextStyle(fontFamily: 'Outfit', fontSize: 11, fontWeight: FontWeight.w700, color: kDark, decoration: TextDecoration.underline),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text('City: $cityName', style: const TextStyle(fontFamily: 'Outfit', fontSize: 12, color: Color(0xFF444444))),
                const SizedBox(height: 4),
                Text('Preferred Venue: $preferredVenue', style: const TextStyle(fontFamily: 'Outfit', fontSize: 12, color: Color(0xFF444444))),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Fitness Targets
          if (clientProfile != null && clientProfile.fitnessGoals.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFEEEEEE)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Fitness Goals & Focus',
                    style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700, fontSize: 13, color: kDark),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: clientProfile.fitnessGoals.map((g) {
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF7F7F7),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(g, style: const TextStyle(fontFamily: 'Outfit', fontSize: 11, color: kDark)),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
          ],

          // ── Support & Help Center ──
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
                    child: const Icon(Iconsax.info_circle, size: 20, color: kDark),
                  ),
                  title: const Text(
                    'Help & Support Center',
                    style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700, fontSize: 13, color: kDark),
                  ),
                  subtitle: const Text(
                    'FAQs, booking guides, and policy information',
                    style: TextStyle(fontFamily: 'Outfit', fontSize: 11, color: Color(0xFF6B7280)),
                  ),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: Color(0xFF9CA3AF)),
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
                StreamBuilder<List<SupportTicketModel>>(
                  stream: _supportTicketsStream,
                  builder: (context, snap) {
                    final tickets = snap.data ?? [];
                    final activeCount = tickets.where((t) => t.isActive).length;

                    return ListTile(
                      leading: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9FAFB),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Iconsax.ticket, size: 20, color: kDark),
                      ),
                      title: const Text(
                        'Support Requests & Complaints',
                        style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700, fontSize: 13, color: kDark),
                      ),
                      subtitle: Text(
                        activeCount > 0 ? '$activeCount active request${activeCount == 1 ? '' : 's'}' : 'Track your tickets and complaints',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 11,
                          color: activeCount > 0 ? const Color(0xFF2563EB) : const Color(0xFF6B7280),
                          fontWeight: activeCount > 0 ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (activeCount > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              margin: const EdgeInsets.only(right: 6),
                              decoration: BoxDecoration(
                                color: const Color(0xFF2563EB),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '$activeCount',
                                style: const TextStyle(fontFamily: 'Outfit', fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white),
                              ),
                            ),
                          const Icon(Icons.arrow_forward_ios, size: 14, color: Color(0xFF9CA3AF)),
                        ],
                      ),
                      onTap: () {
                        HapticFeedback.lightImpact();
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ClientSupportTicketsScreen(
                              clientId: uid,
                              clientName: displayName,
                              clientEmail: clientUser?.email,
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ],
            ),
          ),

          // ── Saved Workout Locations ──
          Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Color(0xFFEEEEEE)),
            ),
            child: ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF9FAFB),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Iconsax.location, size: 20, color: kDark),
              ),
              title: const Text(
                'Saved Locations',
                style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700, fontSize: 13, color: kDark),
              ),
              subtitle: const Text(
                'Add, edit, or set default workout address',
                style: TextStyle(fontFamily: 'Outfit', fontSize: 11, color: Color(0xFF6B7280)),
              ),
              trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: Color(0xFF9CA3AF)),
              onTap: () {
                HapticFeedback.lightImpact();
                Navigator.push(
                  context,
                  appleRoute(SavedLocationsScreen(clientId: uid)),
                );
              },
            ),
          ),

          const SizedBox(height: 12),

          // ── Settings & Account Preferences ──
          Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Color(0xFFEEEEEE)),
            ),
            child: ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF9FAFB),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Iconsax.setting_2, size: 20, color: kDark),
              ),
              title: const Text(
                'Settings & Account Management',
                style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700, fontSize: 13, color: kDark),
              ),
              subtitle: const Text(
                'Security, notifications, privacy & account controls',
                style: TextStyle(fontFamily: 'Outfit', fontSize: 11, color: Color(0xFF6B7280)),
              ),
              trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: Color(0xFF9CA3AF)),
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

  bool _matchesTrainerType(TrainerDisplayModel t, String selected) {
    final haystack = [...t.specialties, ...t.trainingGoals].join(' ').toLowerCase();
    return switch (selected) {
      'Weight Loss' => haystack.contains('weight loss') || haystack.contains('fat loss'),
      'Muscle Gain' => haystack.contains('muscle') || haystack.contains('hypertrophy'),
      'Strength' => haystack.contains('strength') || haystack.contains('calisthenics'),
      'Yoga' => haystack.contains('yoga'),
      'Cardio & HIIT' => haystack.contains('cardio') || haystack.contains('hiit') || haystack.contains('conditioning'),
      _ => haystack.contains(selected.toLowerCase()),
    };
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

/// Refined white architectural card for direct coach selection.
/// Gives clear visual contrast from the Hero banner and highlights live
/// schedules, specialties, and ratings in a calm editorial palette.
class _ChooseSpecificTrainerCard extends StatelessWidget {
  final double sf;
  final VoidCallback onTap;

  const _ChooseSpecificTrainerCard({
    required this.sf,
    required this.onTap,
  });

  Widget _chip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFFF5F6F8),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: const Color(0xFF52525B)),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Outfit',
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1F2937),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ApplePressScale(
      scaleDown: 0.985,
      pressedOpacity: 0.92,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: const Color(0xFFEAECEF),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.035),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: kDark,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Iconsax.user_tick,
                          size: 20,
                          color: kLime,
                        ),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    'Choose Specific Trainer',
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: (16.5 * sf).clamp(15.0, 18.5),
                                      fontWeight: FontWeight.w700,
                                      color: kDark,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF3F4F6),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: const Text(
                                    'DIRECT',
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 9,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF52525B),
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              'Browse verified coaches, review their live working hours and specialties, then book your preferred trainer.',
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: (12.0 * sf).clamp(11.0, 13.0),
                                color: const Color(0xFF52525B),
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Divider(height: 1, thickness: 1, color: Color(0xFFF1F3F5)),
                  ),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      _chip(Iconsax.clock, 'Live hours'),
                      _chip(Iconsax.award, 'Verified specialties'),
                      _chip(Iconsax.star_1, 'Profiles & ratings'),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: kDark,
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: const Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Explore Specific Trainers',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        SizedBox(width: 8),
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 17,
                          color: kLime,
                        ),
                      ],
                    ),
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
