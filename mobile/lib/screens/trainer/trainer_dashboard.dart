import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../core/config/auth_config.dart';
import '../../features/trainer/presentation/screens/trainer_onboarding_status_screen.dart';
import '../../features/trainer/presentation/screens/trainer_pending_approval_screen.dart';
import '../../features/trainer/presentation/screens/trainer_rejected_screen.dart';
import '../../features/trainer/presentation/widgets/instant_booking_siren_overlay.dart';
import '../../services/auth_service.dart';
import '../../services/booking_service.dart';
import '../../services/chat_service.dart';
import '../../services/notification_service.dart';
import '../../services/trainer_duty_service.dart';
import '../../services/trainer_profile_service.dart';
import '../../shared/models/booking_model.dart';
import '../../shared/models/conversation_model.dart';
import '../../shared/models/notification_model.dart';
import '../../shared/models/trainer_profile_model.dart';
import '../../widgets/app_widgets.dart';
import '../../widgets/apple_motion.dart';
import '../../widgets/design_system.dart';
import '../../widgets/logout_dialog.dart';
import '../../widgets/trainer_animations.dart';
import 'trainer_availability_screen.dart';
import 'trainer_bookings_screen.dart';
import 'trainer_certificates_screen.dart';
import 'trainer_clients_screen.dart';
import 'trainer_earnings_screen.dart';
import 'trainer_help_support_screen.dart';
import 'trainer_messages_screen.dart';
import 'trainer_notifications_screen.dart';
import 'trainer_package_management_screen.dart';
import 'trainer_profile_setup_screen.dart';
import 'trainer_settings_screen.dart';

class TrainerDashboard extends StatefulWidget {
  final String? trainerId;
  const TrainerDashboard({super.key, this.trainerId});

  @override
  State<TrainerDashboard> createState() => _TrainerDashboardState();
}

class _TrainerDashboardState extends State<TrainerDashboard>
    with SingleTickerProviderStateMixin {
  int _tab = 0;
  final Set<int> _visitedTabs = {0};
  DateTime? _lastBackPressedAt;
  late final AnimationController _tabAnimController;
  late final Animation<double> _tabFade;
  late final Animation<Offset> _tabSlide;
  late String _uid;
  late Stream<List<ConversationModel>> _conversationsStream;

  void _selectTab(int i) {
    final changed = _tab != i;
    setState(() {
      _tab = i;
      _visitedTabs.add(i);
    });
    if (changed) {
      _tabAnimController.forward(from: 0.0);
    }
  }

  @override
  void initState() {
    super.initState();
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
    _uid = widget.trainerId ?? AuthService().currentUser?.uid ?? '';
    _conversationsStream = ChatService.instance.streamTrainerConversations(_uid);
    if (_uid.isNotEmpty) {
      TrainerProfileService.instance.loadProfile(_uid);
      TrainerDutyService.instance.ensureInitialized(_uid);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _maybeShowDutyPermissionPrompt();
      });
    }
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
        systemNavigationBarContrastEnforced: false,
      ),
    );
  }

  @override
  void dispose() {
    _tabAnimController.dispose();
    super.dispose();
  }

  void _onLogout() {
    showLogoutDialog(context, isTrainer: true);
  }

  Future<void> _maybeShowDutyPermissionPrompt() async {
    if (!mounted || _uid.isEmpty) return;
    final profileService = TrainerProfileService.instance;
    if (!profileService.isApproved || profileService.isSuspended) return;
    final shouldShow =
        await TrainerDutyService.instance.shouldShowStartupPermissionPrompt();
    if (!shouldShow || !mounted) return;
    await TrainerDutyService.instance.markStartupPermissionPromptShown();
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF111111),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Iconsax.notification_bing, color: Color(0xFFCCFF00), size: 22),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Enable Booking Alerts',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 17.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF111111),
                ),
              ),
            ),
          ],
        ),
        content: const Text(
          'Allow notifications and background alerts so you hear the booking siren immediately whenever a client books — even while you are outside the app.',
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: 13.5,
            color: Color(0xFF4B5563),
            height: 1.45,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(
              'Not Now',
              style: TextStyle(fontFamily: 'Outfit', color: Color(0xFF6B7280)),
            ),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              await TrainerDutyService.instance.requestBackgroundAlertPermissions();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF111111),
              foregroundColor: const Color(0xFFCCFF00),
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text(
              'Allow Alerts',
              style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        TrainerProfileService.instance,
        TrainerDutyService.instance,
      ]),
      builder: (context, _) {
        final profileService = TrainerProfileService.instance;
        final dutyService = TrainerDutyService.instance;
        final uid = widget.trainerId ??
            AuthService().currentUser?.uid ??
            '';

        // Security & Status Protection: Only APPROVED & active trainers unlock inbox, availability, and earnings.
        if (profileService.isSuspended ||
            profileService.verificationStatus == TrainerVerificationStatus.draft ||
            profileService.verificationStatus == TrainerVerificationStatus.changesRequested) {
          return TrainerOnboardingStatusScreen(trainerId: uid);
        }

        if (profileService.isRejected) {
          return TrainerRejectedScreen(
            profile: profileService.toModel(uid: uid),
          );
        }

        final sf = scaleFactor(context);
        return TrainerInstantAlertListener(
          trainerId: uid,
          isEligible: profileService.isApproved &&
              !profileService.isSuspended &&
              dutyService.isOnDuty,
          child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (_tab != 0) {
              _selectTab(0);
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
          child: Scaffold(
            backgroundColor: const Color(0xFFF9FAFB),
            body: FadeTransition(
              opacity: _tabFade,
              child: SlideTransition(
                position: _tabSlide,
                child: IndexedStack(
                  index: _tab,
                  children: [
                    if (_visitedTabs.contains(0))
                      RepaintBoundary(
                        child: _TrainerHomeTab(
                          sf: sf,
                          trainerId: uid,
                          onLogout: _onLogout,
                          onGoToBookings: () => _selectTab(1),
                          onGoToClients: () => _selectTab(2),
                          onGoToProfile: () => _selectTab(4),
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                    if (_visitedTabs.contains(1))
                      RepaintBoundary(
                        child: TrainerBookingsScreen(
                          trainerId: uid,
                          showAppBar: false,
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                    if (_visitedTabs.contains(2))
                      RepaintBoundary(
                        child: TrainerClientsScreen(
                          trainerId: uid,
                          showAppBar: false,
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                    if (_visitedTabs.contains(3))
                      RepaintBoundary(
                        child: TrainerMessagesScreen(
                          trainerId: uid,
                          showAppBar: false,
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                    if (_visitedTabs.contains(4))
                      RepaintBoundary(
                        child: _TrainerProfileTab(
                          sf: sf,
                          trainerId: uid,
                          onLogout: _onLogout,
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                  ],
                ),
              ),
            ),
            bottomNavigationBar: StreamBuilder<List<ConversationModel>>(
              stream: _conversationsStream,
              builder: (context, convSnap) {
                final unreadMessages = (convSnap.data ?? const <ConversationModel>[])
                    .fold<int>(0, (sum, c) => sum + c.trainerUnreadCount);
                return _TrainerBottomNav(
                  current: _tab,
                  onTap: _selectTab,
                  sf: sf,
                  unreadMessageCount: unreadMessages,
                );
              },
            ),
          ),
          ),
        );
      },
    );
  }
}

String _trainerGreeting() {
  final h = DateTime.now().hour;
  if (h < 12) return 'Good morning';
  if (h < 17) return 'Good afternoon';
  return 'Good evening';
}

Widget _buildCoachAvatar(
  TrainerProfileService profileService,
  String trainerName,
  double radius,
) {
  final photoUrl = profileService.photoUrl;
  final photoPath = profileService.photoPath;
  if ((photoUrl == null || photoUrl.trim().isEmpty) &&
      photoPath != null &&
      photoPath.isNotEmpty &&
      File(photoPath).existsSync()) {
    return ClipOval(
      child: Image.file(
        File(photoPath),
        width: radius * 2,
        height: radius * 2,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => AppCachedAvatar(
          imageUrl: null,
          fallbackText: trainerName,
          radius: radius,
        ),
      ),
    );
  }
  return AppCachedAvatar(
    imageUrl: photoUrl,
    fallbackText: trainerName,
    radius: radius,
  );
}

class _TrainerSectionHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final double sf;

  const _TrainerSectionHeader({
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
        Text(
          title,
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: (11.0 * sf).clamp(10.0, 12.5),
            fontWeight: FontWeight.w700,
            color: const Color(0xFF71717A),
            letterSpacing: 1.2,
          ),
        ),
        if (actionLabel != null && onAction != null)
          GestureDetector(
            onTap: onAction,
            child: Text(
              actionLabel!,
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: (12.0 * sf).clamp(11.0, 13.5),
                fontWeight: FontWeight.w600,
                color: kDark,
              ),
            ),
          ),
      ],
    );
  }
}

// ── Trainer Home Tab ──────────────────────────────────────────────────────────
class _TrainerHomeTab extends StatelessWidget {
  final double sf;
  final String? trainerId;
  final VoidCallback? onLogout;
  final VoidCallback onGoToBookings;
  final VoidCallback onGoToClients;
  final VoidCallback onGoToProfile;

  const _TrainerHomeTab({
    required this.sf,
    this.trainerId,
    this.onLogout,
    required this.onGoToBookings,
    required this.onGoToClients,
    required this.onGoToProfile,
  });

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    final hPad = (w * 0.065).clamp(18.0, 28.0);

    return SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: Listenable.merge([
          TrainerProfileService.instance,
          BookingService.instance,
          NotificationService.instance,
        ]),
        builder: (context, _) {
          final profileService = TrainerProfileService.instance;
          final bService = BookingService.instance;
          final nService = NotificationService.instance;

          final effectiveUid = trainerId ?? AuthService().currentUser?.uid ?? '';
          final isAdvanced = profileService.isAdvancedTrainer;
          final trainerName = (profileService.fullName?.trim().isNotEmpty == true)
              ? profileService.fullName!.trim()
              : 'Coach';

          final upcoming = effectiveUid.isNotEmpty
              ? bService.upcomingBookingsForTrainer(effectiveUid)
              : bService.confirmedBookings;
          final todaySessions = effectiveUid.isNotEmpty
              ? bService.todaySessionsForTrainer(effectiveUid)
              : bService.todayConfirmedBookings;
          final completed = effectiveUid.isNotEmpty
              ? bService.completedBookingsForTrainer(effectiveUid)
              : bService.historyBookings
                  .where((b) => b.status == BookingStatus.completed)
                  .toList();
          final activeClientsCount = effectiveUid.isNotEmpty
              ? bService.activeClientsCountForTrainer(effectiveUid)
              : bService.confirmedBookings.map((b) => b.displayClientName).toSet().length;
          final totalEarnings = effectiveUid.isNotEmpty
              ? bService.earningsForTrainer(effectiveUid)
              : bService.todaysIncome;
          final pendingBookings = effectiveUid.isNotEmpty
              ? bService.pendingBookingsForTrainer(effectiveUid)
              : bService.pendingBookings;

          return SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 14),
            physics: const BouncingScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── 1. Welcome & Greeting Header (Client Mirror) ──
                Row(
                  children: [
                    GestureDetector(
                      onTap: onGoToProfile,
                      child: Stack(
                        children: [
                          _buildCoachAvatar(
                            profileService,
                            trainerName,
                            (22.0 * sf).clamp(20.0, 26.0),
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
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${_trainerGreeting()},',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: (11.0 * sf).clamp(10.0, 12.5),
                              color: const Color(0xFF71717A),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  trainerName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: (18.0 * sf).clamp(15.5, 21.0),
                                    fontWeight: FontWeight.w700,
                                    color: kDark,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.verified_rounded,
                                size: 15,
                                color: Color(0xFF15803D),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (effectiveUid.isNotEmpty) ...[
                      ListenableBuilder(
                        listenable: TrainerDutyService.instance,
                        builder: (context, _) {
                          final duty = TrainerDutyService.instance;
                          final isPending =
                              TrainerProfileService.instance.isPendingApproval;
                          final onDuty = !isPending && duty.isOnDuty;
                          return Tooltip(
                            message: isPending
                                ? 'Unlocks after Admin approval'
                                : onDuty
                                    ? 'ON DUTY — tap to go off duty'
                                    : 'OFF DUTY — tap to go on duty',
                            child: InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: (isPending || duty.isToggling)
                                  ? () {
                                      if (isPending) {
                                        HapticFeedback.lightImpact();
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'Pending approval — ON DUTY Admin verification ke baad khulega, tension mat lo!',
                                              style: TextStyle(
                                                fontFamily: 'Outfit',
                                              ),
                                            ),
                                            backgroundColor: kDark,
                                            behavior: SnackBarBehavior.floating,
                                          ),
                                        );
                                      }
                                    }
                                  : () async {
                                      HapticFeedback.mediumImpact();
                                      await duty.setOnDuty(
                                        trainerId: effectiveUid,
                                        onDuty: !onDuty,
                                      );
                                    },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutCubic,
                                height: 34,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 13,
                                ),
                                decoration: BoxDecoration(
                                  color: onDuty ? kDark : Colors.white,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: onDuty
                                        ? kDark
                                        : const Color(0xFFE5E7EB),
                                    width: 1,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: onDuty ? 0.14 : 0.04,
                                      ),
                                      blurRadius: onDuty ? 10 : 6,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AnimatedContainer(
                                      duration: const Duration(milliseconds: 220),
                                      width: 7,
                                      height: 7,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: onDuty
                                            ? kLime
                                            : isPending
                                                ? const Color(0xFFF59E0B)
                                                : const Color(0xFF9CA3AF),
                                        boxShadow: onDuty
                                            ? [
                                                BoxShadow(
                                                  color: kLime.withValues(alpha: 0.6),
                                                  blurRadius: 6,
                                                  spreadRadius: 1,
                                                ),
                                              ]
                                            : null,
                                      ),
                                    ),
                                    const SizedBox(width: 7),
                                    Text(
                                      onDuty ? 'ON' : 'OFF',
                                      style: TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.9,
                                        color: onDuty
                                            ? Colors.white
                                            : const Color(0xFF374151),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 8),
                    ],
                    StreamBuilder<List<NotificationModel>>(
                      stream: nService.streamNotificationsForTrainer(effectiveUid),
                      builder: (context, notifSnap) {
                        final unreadCount = notifSnap.data != null
                            ? notifSnap.data!.where((n) => !n.isRead).length
                            : nService.unreadCount;
                        return TrainerPressScale(
                          onTap: () {
                            HapticFeedback.lightImpact();
                            Navigator.of(context).push(
                              appleRoute(
                                TrainerNotificationsScreen(
                                  trainerId: effectiveUid,
                                ),
                              ),
                            );
                          },
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: const Color(0xFFEAECEF),
                                  ),
                                ),
                                child: const Icon(
                                  Iconsax.notification,
                                  size: 19,
                                  color: kDark,
                                ),
                              ),
                              if (unreadCount > 0)
                                Positioned(
                                  top: -2,
                                  right: -2,
                                  child: Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: const BoxDecoration(
                                      color: Color(0xFFDC2626),
                                      shape: BoxShape.circle,
                                    ),
                                    constraints: const BoxConstraints(
                                      minWidth: 16,
                                      minHeight: 16,
                                    ),
                                    child: Center(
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
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),

                // ── 1a. Compact Pending Approval Notice (allows exploring without requests) ──
                if (TrainerProfileService.instance.isPendingApproval) ...[
                  const SizedBox(height: 14),
                  InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => Navigator.of(context).push(
                      appleRoute(const TrainerPendingApprovalScreen()),
                    ),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.hourglass_top_rounded,
                            size: 16,
                            color: Color(0xFFB45309),
                          ),
                          SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              'Thoda ruko boss — Pending Approval • Explore bindass, requests Admin approval ke baad aayenge.',
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF92400E),
                                height: 1.3,
                              ),
                            ),
                          ),
                          SizedBox(width: 6),
                          Text(
                            'Status →',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF92400E),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],

                // ── 2. Live Open Client Requests (approved trainers only) ──
                if (effectiveUid.isNotEmpty &&
                    TrainerProfileService.instance.isApproved)
                  StreamBuilder<List<BroadcastBookingRequestModel>>(
                    stream: bService.streamTrainerFixedBroadcastRequests(effectiveUid),
                    builder: (context, broadcastSnap) {
                      final broadcasts =
                          broadcastSnap.data ?? const <BroadcastBookingRequestModel>[];
                      if (broadcasts.isEmpty) return const SizedBox.shrink();
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 18),
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: const Color(0xFFEAECEF)),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.04),
                                  blurRadius: 18,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF121318),
                                          borderRadius: BorderRadius.circular(999),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                              Iconsax.flash_1,
                                              size: 11,
                                              color: kLime,
                                            ),
                                            const SizedBox(width: 4),
                                            Flexible(
                                              child: Text(
                                                'BHAARI SCENE (${broadcasts.length})',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontFamily: 'Outfit',
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: kLime,
                                                  letterSpacing: 0.6,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    GestureDetector(
                                      onTap: () => Navigator.of(context).push(
                                        appleRoute(
                                          TrainerBookingsScreen(
                                            trainerId: effectiveUid,
                                            initialTab: BookingFilterTab.pending,
                                          ),
                                        ),
                                      ),
                                      child: const Text(
                                        'View All',
                                        style: TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: kDark,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                ...broadcasts.take(2).map(
                                      (req) => _buildDashboardBroadcastTile(
                                        context,
                                        req,
                                        bService,
                                        effectiveUid,
                                      ),
                                    ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),

                // ── Direct Pending Session Requests ──
                if (pendingBookings.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFFEAECEF)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.035),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'PENDING REQUESTS (${pendingBookings.length})',
                              style: const TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF71717A),
                                letterSpacing: 1.0,
                              ),
                            ),
                            GestureDetector(
                              onTap: () => Navigator.of(context).push(
                                appleRoute(
                                  TrainerBookingsScreen(
                                    trainerId: effectiveUid,
                                    initialTab: BookingFilterTab.pending,
                                  ),
                                ),
                              ),
                              child: const Text(
                                'View All',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: kDark,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        ...pendingBookings.take(2).map(
                              (b) => _buildPendingRequestTile(
                                context,
                                b,
                                bService,
                                sf,
                              ),
                            ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 14),

                // ── Earnings & Essentials ──
                _TrainerSectionHeader(
                  title: 'OVERVIEW',
                  actionLabel: 'Earnings',
                  sf: sf,
                  onAction: () => _showEarningsDetailSheet(
                    context,
                    sf,
                    totalEarnings,
                    completed,
                    upcoming,
                  ),
                ),
                const SizedBox(height: 12),

                _TrainerTodaysIncomeCard(
                  sf: sf,
                  trainerId: effectiveUid,
                  onGoToSchedule: onGoToBookings,
                  onOpenEarnings: () => _showEarningsDetailSheet(
                    context,
                    sf,
                    totalEarnings,
                    completed,
                    upcoming,
                  ),
                ),

                const SizedBox(height: 14),

                // ── Compact 1-on-1 Stats Hero Card (Today / Upcoming / Clients) ──
                TrainerFadeSlide(
                  delayMs: 40,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0D0F14), Color(0xFF1A1E28)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: kLime.withValues(alpha: 0.35),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.14),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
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
                                fontWeight: FontWeight.w700,
                                color: Colors.white.withValues(alpha: 0.78),
                                letterSpacing: 1.1,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          child: Row(
                            children: [
                              _HeroStatPill(
                                value: '${todaySessions.length}',
                                label: 'Today',
                                onTap: onGoToBookings,
                              ),
                              Container(
                                width: 1,
                                height: 24,
                                color: Colors.white.withValues(alpha: 0.12),
                              ),
                              _HeroStatPill(
                                value: '${upcoming.length}',
                                label: 'Upcoming',
                                onTap: onGoToBookings,
                              ),
                              Container(
                                width: 1,
                                height: 24,
                                color: Colors.white.withValues(alpha: 0.12),
                              ),
                              _HeroStatPill(
                                value: '$activeClientsCount',
                                label: 'Clients',
                                onTap: onGoToClients,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 14),

                Row(
                  children: [
                    Expanded(
                      child: _LuxuryActionTile(
                        icon: Iconsax.calendar_edit,
                        title: 'Availability',
                        subtitle: 'Days & time slots',
                        sf: sf,
                        onTap: () => _showAvailabilitySheet(context, effectiveUid, sf),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _LuxuryActionTile(
                        icon: Iconsax.calendar_tick,
                        title: 'Bookings',
                        subtitle: 'Requests & sessions',
                        sf: sf,
                        onTap: onGoToBookings,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _LuxuryActionTile(
                        icon: Iconsax.box_1,
                        title: 'Packages',
                        subtitle: 'Fixed Plans',
                        sf: sf,
                        onTap: () {
                          Navigator.of(context).push(
                            appleRoute(
                              TrainerPackageManagementScreen(
                                trainerId: effectiveUid,
                                isAdvanced: isAdvanced,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _LuxuryActionTile(
                        icon: Iconsax.wallet_money,
                        title: 'Earnings',
                        subtitle: 'Session payouts',
                        sf: sf,
                        onTap: () {
                          Navigator.of(context).push(
                            appleRoute(
                              TrainerEarningsScreen(
                                trainerId: effectiveUid,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                // ── 5. Upcoming Sessions ──
                _TrainerSectionHeader(
                  title: 'UPCOMING SESSIONS',
                  actionLabel: upcoming.isNotEmpty ? 'View All' : null,
                  sf: sf,
                  onAction: upcoming.isNotEmpty ? onGoToBookings : null,
                ),
                const SizedBox(height: 12),
                if (upcoming.isNotEmpty) ...[
                  ...upcoming.take(3).map(
                        (b) => _UpcomingSessionCard(
                          booking: b,
                          sf: sf,
                          onTap: () => _showBookingDetailSheet(context, b, sf),
                        ),
                      ),
                ] else ...[
                  _EmptyStateCard(
                    icon: Iconsax.calendar_remove,
                    title: 'No upcoming sessions',
                    subtitle: 'Confirmed client sessions appear here automatically.',
                    sf: sf,
                  ),
                ],

                const SizedBox(height: 16),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _LuxuryActionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final double sf;
  final VoidCallback onTap;

  const _LuxuryActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.sf,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TrainerPressScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFEAECEF)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: kDark,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 17, color: kLime),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: (13.0 * sf).clamp(12.0, 14.5),
                      fontWeight: FontWeight.w700,
                      color: kDark,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 10.5,
                      height: 1.2,
                      color: Color(0xFF71717A),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Trainer Current Earnings Card (Real-Time Booking-Derived Ledger) ──────────
class _TrainerTodaysIncomeCard extends StatelessWidget {
  final double sf;
  final String? trainerId;
  final VoidCallback onGoToSchedule;
  final VoidCallback? onOpenEarnings;

  const _TrainerTodaysIncomeCard({
    required this.sf,
    this.trainerId,
    required this.onGoToSchedule,
    this.onOpenEarnings,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        BookingService.instance,
        TrainerProfileService.instance,
      ]),
      builder: (context, _) {
        final bService = BookingService.instance;
        final pService = TrainerProfileService.instance;
        final effectiveUid = trainerId ?? AuthService().currentUser?.uid ?? '';

        final income = effectiveUid.isNotEmpty
            ? bService.earningsForTrainer(effectiveUid)
            : bService.todaysIncome;
        final todayConfirmed = effectiveUid.isNotEmpty
            ? bService.todaySessionsForTrainer(effectiveUid)
            : bService.todayConfirmedBookings;
        final todayCount = todayConfirmed.length;
        final rate = pService.hourlyRate;

        return TrainerPressScale(
          onTap: onOpenEarnings ?? onGoToSchedule,
          child: Container(
              width: double.infinity,
              padding: EdgeInsets.all((18.0 * sf).clamp(14.0, 22.0)),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: const Color(0xFFEAECEF),
                  width: 1,
                ),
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
                  // Top Bar: Icon + Title + Real-Time Badge
                  Row(
                    children: [
                      Container(
                        width: (34.0 * sf).clamp(28.0, 40.0),
                        height: (34.0 * sf).clamp(28.0, 40.0),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular((10.0 * sf).clamp(8.0, 12.0)),
                        ),
                        child: Icon(
                          Iconsax.wallet_3,
                          size: (18.0 * sf).clamp(14.0, 22.0),
                          color: kDark,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              "CURRENT EARNINGS",
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: (11.0 * sf).clamp(9.5, 12.5),
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1.2,
                                color: const Color(0xFF6B7280),
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              'Confirmed & completed sessions',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: (11.0 * sf).clamp(9.5, 12.0),
                                color: const Color(0xFF9CA3AF),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0FDF4),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: const Color(0xFFBBF7D0),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: const [
                            TrainerLivePulseDot(
                              color: Color(0xFF15803D),
                              size: 6.5,
                            ),
                            SizedBox(width: 5),
                            Text(
                              'Live',
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF15803D),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  SizedBox(height: (16.0 * sf).clamp(12.0, 20.0)),

                  // Big Revenue Display + Rate Badge
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                '₹',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: (22.0 * sf).clamp(18.0, 26.0),
                                  fontWeight: FontWeight.w600,
                                  color: kDark,
                                ),
                              ),
                              const SizedBox(width: 3),
                              TrainerCountUp(
                                value: income,
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: (34.0 * sf).clamp(28.0, 40.0),
                                  fontWeight: FontWeight.w600,
                                  color: kDark,
                                  height: 1.0,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: const Color(0xFFE5E7EB),
                          ),
                        ),
                        child: Text(
                          '₹$rate / Session',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: (11.0 * sf).clamp(9.5, 12.5),
                            fontWeight: FontWeight.w700,
                            color: kDark,
                          ),
                        ),
                      ),
                    ],
                  ),

                  SizedBox(height: (14.0 * sf).clamp(10.0, 18.0)),

                  Container(
                    height: 1,
                    color: const Color(0xFFEEEEEE),
                  ),

                  SizedBox(height: (12.0 * sf).clamp(8.0, 14.0)),

                  Row(
                    children: [
                      Icon(
                        todayCount > 0 ? Iconsax.tick_circle : Iconsax.info_circle,
                        size: 14,
                        color: todayCount > 0 ? const Color(0xFF15803D) : const Color(0xFF6B7280),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          todayCount > 0
                              ? '$todayCount session${todayCount == 1 ? '' : 's'} scheduled for today'
                              : '0 sessions scheduled for today',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: (11.5 * sf).clamp(10.0, 12.5),
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF4B5563),
                          ),
                        ),
                      ),
                      TrainerPressScale(
                        onTap: onGoToSchedule,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Schedule',
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: (11.0 * sf).clamp(9.5, 12.0),
                                fontWeight: FontWeight.w700,
                                color: kDark,
                              ),
                            ),
                            const SizedBox(width: 3),
                            const Icon(
                              Icons.arrow_forward_ios_rounded,
                              size: 10,
                              color: kDark,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        );
      },
    );
  }
}

class _UpcomingSessionCard extends StatelessWidget {
  final BookingModel booking;
  final double sf;
  final VoidCallback onTap;

  const _UpcomingSessionCard({
    required this.booking,
    required this.sf,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final b = booking;

    return TrainerPressScale(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: EdgeInsets.all((14.0 * sf).clamp(12, 18)),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: kBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            AppCachedAvatar(
              imageUrl: b.clientPhotoUrl,
              fallbackText: b.displayClientName,
              radius: 22,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    b.displayClientName,
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: (13.5 * sf).clamp(12, 15),
                      fontWeight: FontWeight.w700,
                      color: kDark,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      const Icon(Iconsax.calendar_1, size: 12, color: kGrey),
                      const SizedBox(width: 4),
                      Text(
                        '${_formatSessionDate(b.sessionDate)} • ${b.startTime}',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: (11.0 * sf).clamp(9.5, 12),
                          color: kGrey,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: kField,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          '60m',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                            color: kDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      const Icon(Iconsax.location, size: 12, color: kGrey),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          b.meetingLocation ?? 'Home Training Area',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: (10.5 * sf).clamp(9, 11.5),
                            color: kGrey,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text(
                'CONFIRMED',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF2E7D32),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyStateCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final double sf;

  const _EmptyStateCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.sf,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: (16.0 * sf).clamp(14, 22),
        vertical: (20.0 * sf).clamp(16, 26),
      ),
      decoration: BoxDecoration(
        color: kField,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: kBorder),
      ),
      child: Column(
        children: [
          Icon(icon, size: (28.0 * sf).clamp(22, 36), color: kGrey),
          SizedBox(height: (8.0 * sf).clamp(6, 10)),
          Text(
            title,
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (13.0 * sf).clamp(11.5, 15),
              fontWeight: FontWeight.w700,
              color: kDark,
            ),
          ),
          SizedBox(height: (4.0 * sf).clamp(2, 6)),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: (11.0 * sf).clamp(9.5, 12),
              color: kGrey,
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailInfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _DetailInfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: kGrey),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 11,
                    color: kGrey,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: kDark,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Dashboard Helper Modal Bottom Sheets ─────────────────────────────────────
void _showBookingDetailSheet(BuildContext context, BookingModel booking, double sf) {
  showAppleBottomSheet(
    context: context,
    builder: (ctx) => Container(
      padding: const EdgeInsets.all(20),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFDDDDDD),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: const BoxDecoration(
                    color: kDark,
                    shape: BoxShape.circle,
                  ),
                  child: ClipOval(
                    child: booking.clientPhotoUrl != null && booking.clientPhotoUrl!.isNotEmpty
                        ? Image.network(
                            booking.clientPhotoUrl!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => _initialsWidget(booking.displayClientName),
                          )
                        : _initialsWidget(booking.displayClientName),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        booking.displayClientName,
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: kDark,
                        ),
                      ),
                      Text(
                        booking.workoutType ?? 'Personal Training',
                        style: const TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 12,
                          color: kGrey,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F5E9),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'CONFIRMED',
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF2E7D32),
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 28),
            _DetailInfoRow(
              icon: Iconsax.calendar_1,
              label: 'Session Date',
              value: _formatSessionDate(booking.sessionDate),
            ),
            _DetailInfoRow(
              icon: Iconsax.clock,
              label: 'Time & Duration',
              value: '${booking.startTime} - ${booking.endTime} (60 min)',
            ),
            _DetailInfoRow(
              icon: Iconsax.location,
              label: 'Training Location',
              value: booking.trainerVisibleLocation,
            ),
            _DetailInfoRow(
              icon: Iconsax.box,
              label: 'Package Plan',
              value: booking.resolvedPackageName,
            ),
            if (booking.notes != null && booking.notes!.isNotEmpty)
              _DetailInfoRow(
                icon: Iconsax.document_text,
                label: 'Client Goals / Notes',
                value: booking.notes!,
              ),
            const SizedBox(height: 20),
            if (booking.status == BookingStatus.confirmed) ...[
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    Navigator.of(context).push(
                      appleRoute(
                        TrainerBookingsScreen(
                          trainerId: booking.trainerId,
                          initialTab: BookingFilterTab.upcoming,
                        ),
                      ),
                    );
                  },
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: kDark),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Manage in Bookings', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w500, color: kDark)),
                ),
              ),
              const SizedBox(height: 10),
            ],
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: kDark,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text(
                  'Close',
                  style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w500, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}


void _showAvailabilitySheet(BuildContext context, String trainerId, double sf) {
  showAppleBottomSheet(
    context: context,
    builder: (ctx) => Container(
      padding: const EdgeInsets.all(22),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: const Color(0xFFDDDDDD), borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F5E9),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Iconsax.calendar_edit, color: Color(0xFF2E7D32)),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Weekly Availability',
                        style: TextStyle(fontFamily: 'Outfit', fontSize: 16, fontWeight: FontWeight.w600, color: kDark),
                      ),
                      Text(
                        'Working days & daily session hours',
                        style: TextStyle(fontFamily: 'Outfit', fontSize: 12, color: kGrey),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              'Choose the days and hours clients can book you. Changes sync immediately to your public profile and live booking filters.',
              style: TextStyle(fontFamily: 'Outfit', fontSize: 13, color: Color(0xFF555555), height: 1.45),
            ),
            const SizedBox(height: 22),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFFE5E7EB)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('Close', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w500, color: kDark)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      Navigator.of(context).push(
                        appleRoute(TrainerAvailabilityScreen(trainerId: trainerId)),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kDark,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: const Text('Edit Weekly Hours', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600, color: Colors.white)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

void _showEarningsDetailSheet(BuildContext context, double sf, int totalEarnings, List<BookingModel> completed, List<BookingModel> upcoming) {
  showAppleBottomSheet(
    context: context,
    builder: (ctx) => Container(
      padding: const EdgeInsets.all(22),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: const Color(0xFFDDDDDD), borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Earnings Overview',
              style: TextStyle(fontFamily: 'Outfit', fontSize: 17, fontWeight: FontWeight.w600, color: kDark),
            ),
            const SizedBox(height: 4),
            const Text(
              'Based on confirmed & completed sessions',
              style: TextStyle(fontFamily: 'Outfit', fontSize: 12, color: kGrey),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF9FAFB),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE5E7EB)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'TOTAL EARNINGS',
                    style: TextStyle(fontFamily: 'Outfit', fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF6B7280), letterSpacing: 1.1),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '₹$totalEarnings',
                    style: const TextStyle(fontFamily: 'Outfit', fontSize: 28, fontWeight: FontWeight.w600, color: kDark),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${completed.length} completed sessions • ${upcoming.length} upcoming scheduled',
                    style: const TextStyle(fontFamily: 'Outfit', fontSize: 11, color: Color(0xFF6B7280)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Track confirmed sessions and completed payouts across your coaching plans, settled in INR.',
              style: TextStyle(fontFamily: 'Outfit', fontSize: 11.5, color: kGrey, height: 1.4),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  final effectiveUid = completed.isNotEmpty
                      ? completed.first.trainerId
                      : (upcoming.isNotEmpty ? upcoming.first.trainerId : '');
                  Navigator.of(context).push(
                    appleRoute(TrainerEarningsScreen(trainerId: effectiveUid)),
                  );
                },
                icon: const Icon(Iconsax.wallet_3, size: 16, color: kDark),
                label: const Text(
                  'View Detailed Earnings & Payouts',
                  style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w500, color: kDark),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: kLime,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: kDark),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Close', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w500, color: kDark)),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _buildPendingRequestTile(BuildContext context, BookingModel b, BookingService bService, double sf) {
  return Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFF9FAFB),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFEAECEF)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              b.trainerVisibleClientName,
              style: const TextStyle(fontFamily: 'Outfit', fontSize: 13.5, fontWeight: FontWeight.w700, color: kDark),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: kDark,
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text(
                '15m Hold on Accept',
                style: TextStyle(fontFamily: 'Outfit', fontSize: 9.5, fontWeight: FontWeight.w600, color: kLime),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '${b.sessionDate.day}/${b.sessionDate.month} • ${b.startTime} - ${b.endTime}',
          style: const TextStyle(fontFamily: 'Outfit', fontSize: 11.5, color: kGrey),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            const Icon(Iconsax.location, size: 12, color: Color(0xFF15803D)),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                '${b.trainerVisibleLocation}${b.trainerTravelDistanceKm != null ? " (${b.trainerTravelDistanceKm!.toStringAsFixed(1)} km)" : ""}',
                style: const TextStyle(fontFamily: 'Outfit', fontSize: 11.5, fontWeight: FontWeight.w600, color: kDark),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  HapticFeedback.lightImpact();
                  await bService.rejectBooking(b.id, reason: 'Declined from dashboard');
                },
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFFFCA5A5)),
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                child: const Text('Decline', style: TextStyle(fontFamily: 'Outfit', fontSize: 11.5, color: Color(0xFFDC2626))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: ElevatedButton(
                onPressed: () async {
                  HapticFeedback.heavyImpact();
                  await bService.acceptBooking(b.id);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        backgroundColor: kDark,
                        content: Text(
                          AuthConfig.onlinePaymentsEnabled
                              ? 'Slot held for 15 minutes. Client notified to complete checkout.'
                              : 'Booking confirmed! Client notified.',
                          style: const TextStyle(fontFamily: 'Outfit', color: Colors.white),
                        ),
                      ),
                    );
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: kDark,
                  foregroundColor: kLime,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  elevation: 0,
                ),
                child: Text(
                  AuthConfig.onlinePaymentsEnabled ? 'Accept Request' : 'Accept & Confirm',
                  style: const TextStyle(fontFamily: 'Outfit', fontSize: 11.5, fontWeight: FontWeight.w600, color: kLime),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

Widget _buildDashboardBroadcastTile(
  BuildContext context,
  BroadcastBookingRequestModel req,
  BookingService bService,
  String trainerUid,
) {
  final dateStr = '${req.sessionDate.day}/${req.sessionDate.month}';
  return Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFF9FAFB),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFEAECEF)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${req.packageName} · ${req.sessionsCount} session${req.sessionsCount == 1 ? '' : 's'} · ${req.planDurationLabel}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Outfit',
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                  color: kDark,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: kDark,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '₹${req.packagePrice}',
                style: const TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: kLime,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            const Icon(Iconsax.user, size: 12.5, color: kDark),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                '${req.displayClientName} · ${req.displayClientGender}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: kDark,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          '$dateStr · ${req.startTime} - ${req.endTime}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontFamily: 'Outfit', fontSize: 11.5, color: kGrey),
        ),
        const SizedBox(height: 3),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1),
              child: Icon(Iconsax.location, size: 12.5, color: Color(0xFF15803D)),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                req.displayAddress,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontFamily: 'Outfit', fontSize: 11.5, color: kDark),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  HapticFeedback.lightImpact();
                  await bService.respondFixedPlanBroadcastBooking(
                    bookingId: req.bookingId,
                    action: 'DECLINE',
                    trainerId: trainerUid,
                  );
                },
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFFE5E7EB)),
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                child: const Text('Pass', style: TextStyle(fontFamily: 'Outfit', fontSize: 11.5, color: kGrey)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: ElevatedButton(
                onPressed: () async {
                  HapticFeedback.heavyImpact();
                  try {
                    await bService.respondFixedPlanBroadcastBooking(
                      bookingId: req.bookingId,
                      action: 'ACCEPT',
                      trainerId: trainerUid,
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: kDark,
                          content: Text(
                            AuthConfig.onlinePaymentsEnabled
                                ? 'Slot held for 15 minutes. Client notified to complete checkout.'
                                : 'Booking confirmed! Client notified.',
                            style: const TextStyle(fontFamily: 'Outfit', color: Colors.white),
                          ),
                        ),
                      );
                    }
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: const Color(0xFFDC2626),
                          content: Text(
                            e.toString().replaceFirst('AuthException: ', ''),
                            style: const TextStyle(fontFamily: 'Outfit', color: Colors.white),
                          ),
                        ),
                      );
                    }
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: kDark,
                  foregroundColor: kLime,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  elevation: 0,
                ),
                child: Text(
                  AuthConfig.onlinePaymentsEnabled ? 'Accept First' : 'Accept & Confirm',
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: kLime,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

String _formatSessionDate(DateTime dt) {
  final now = DateTime.now();
  if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
    return 'Today';
  }
  final tomorrow = now.add(const Duration(days: 1));
  if (dt.year == tomorrow.year && dt.month == tomorrow.month && dt.day == tomorrow.day) {
    return 'Tomorrow';
  }
  const months = [
    '', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];
  return '${months[dt.month]} ${dt.day}';
}

Widget _initialsWidget(String name) {
  final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : 'C';
  return Center(
    child: Text(
      initial,
      style: const TextStyle(
        fontFamily: 'Outfit',
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: Colors.white,
      ),
    ),
  );
}

class _TrainerProfileTab extends StatelessWidget {
  final double sf;
  final String? trainerId;
  final VoidCallback onLogout;

  const _TrainerProfileTab({
    required this.sf,
    this.trainerId,
    required this.onLogout,
  });

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    final hPad = (w * 0.065).clamp(18.0, 28.0);

    return SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: TrainerProfileService.instance,
        builder: (context, _) {
          final service = TrainerProfileService.instance;
          final effectiveUid = trainerId ?? AuthService().currentUser?.uid ?? '';
          final displayName = (service.fullName?.trim().isNotEmpty == true)
              ? service.fullName!.trim()
              : 'Coach Profile';

          return SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 14),
            physics: const BouncingScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Header Row (Client Profile Mirror)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'My Profile',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: (22.0 * sf).clamp(18.0, 26.0),
                          fontWeight: FontWeight.w600,
                          color: kDark,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Iconsax.setting_2, size: 20, color: kDark),
                          tooltip: 'Settings',
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            Navigator.of(context).push(
                              appleRoute(TrainerSettingsScreen(trainerId: effectiveUid)),
                            );
                          },
                        ),
                        const SizedBox(width: 4),
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.of(context).push(
                              appleRoute(const TrainerProfileSetupScreen()),
                            );
                          },
                          icon: const Icon(Iconsax.edit_2, size: 14, color: kDark),
                          label: const Text(
                            'Edit',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontWeight: FontWeight.w500,
                              color: kDark,
                              fontSize: 12,
                            ),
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

                // Coach Identity Card
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFFEAECEF)),
                  ),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () {
                          Navigator.of(context).push(
                            appleRoute(const TrainerProfileSetupScreen()),
                          );
                        },
                        child: _buildCoachAvatar(service, displayName, 30),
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
                                    displayName,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: kDark,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(Icons.verified_rounded, size: 15, color: Color(0xFF15803D)),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              service.isAdvancedTrainer
                                  ? 'Advanced Coach · ${service.experience}'
                                  : 'Verified Coach · ${service.experience}',
                              style: const TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 11.5,
                                color: kGrey,
                              ),
                            ),
                            if (service.mobileNumber != null &&
                                service.mobileNumber!.trim().isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                service.mobileNumber!,
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 11,
                                  color: Color(0xFF666666),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // Coaching Focus & Specialties Card (No Gym Clutter)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFFEAECEF)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Coaching Focus',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: kDark,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: service.specialties.map((spec) {
                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF5F6F8),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              spec,
                              style: const TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: kDark,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // Grouped Account & Coaching Tools (Client Profile Mirror)
                Material(
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: const BorderSide(color: Color(0xFFEAECEF)),
                  ),
                  child: Column(
                    children: [
                      _ProfileMenuTile(
                        icon: Iconsax.calendar_edit,
                        title: 'Availability & Hours',
                        subtitle: 'Working days & daily session slots',
                        onTap: () {
                          Navigator.of(context).push(
                            appleRoute(TrainerAvailabilityScreen(trainerId: effectiveUid)),
                          );
                        },
                      ),
                      const Divider(height: 1, indent: 56, endIndent: 16, color: Color(0xFFF3F4F6)),
                      _ProfileMenuTile(
                        icon: Iconsax.wallet_money,
                        title: 'Earnings & Payouts',
                        subtitle: 'Verified session ledger & bank payouts',
                        onTap: () {
                          Navigator.of(context).push(
                            appleRoute(TrainerEarningsScreen(trainerId: effectiveUid)),
                          );
                        },
                      ),
                      const Divider(height: 1, indent: 56, endIndent: 16, color: Color(0xFFF3F4F6)),
                      _ProfileMenuTile(
                        icon: Iconsax.box_1,
                        title: 'Training Packages',
                        subtitle: service.isAdvancedTrainer
                            ? 'Manage custom packages & rates'
                            : 'Platform fixed plans & earnings tiers',
                        onTap: () {
                          Navigator.of(context).push(
                            appleRoute(
                              TrainerPackageManagementScreen(
                                trainerId: effectiveUid,
                                isAdvanced: service.isAdvancedTrainer,
                              ),
                            ),
                          );
                        },
                      ),
                      const Divider(height: 1, indent: 56, endIndent: 16, color: Color(0xFFF3F4F6)),
                      _ProfileMenuTile(
                        icon: Iconsax.award,
                        title: 'Qualifications & Certificates',
                        subtitle: 'Credentials & verification status',
                        onTap: () {
                          Navigator.of(context).push(
                            appleRoute(
                              TrainerCertificatesScreen(
                                trainerId: effectiveUid,
                                category: service.category,
                              ),
                            ),
                          );
                        },
                      ),
                      const Divider(height: 1, indent: 56, endIndent: 16, color: Color(0xFFF3F4F6)),
                      _ProfileMenuTile(
                        icon: Iconsax.info_circle,
                        title: 'Help & Support Center',
                        subtitle: 'FAQs, payout cycle & cancellation policy',
                        onTap: () {
                          Navigator.of(context).push(
                            appleRoute(const TrainerHelpSupportScreen()),
                          );
                        },
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 24),

                // Clean Log Out Button
                SizedBox(
                  width: double.infinity,
                  height: (48.0 * sf).clamp(44.0, 54.0),
                  child: OutlinedButton.icon(
                    onPressed: onLogout,
                    icon: const Icon(Iconsax.logout, size: 18, color: Color(0xFFDC2626)),
                    label: const Text(
                      'Log Out',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFFFECACA)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ProfileMenuTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _ProfileMenuTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFFF9FAFB),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, size: 20, color: kDark),
      ),
      title: Text(
        title,
        style: const TextStyle(
          fontFamily: 'Outfit',
          fontWeight: FontWeight.w700,
          fontSize: 13,
          color: kDark,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(
          fontFamily: 'Outfit',
          fontSize: 11,
          color: Color(0xFF6B7280),
        ),
      ),
      trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: Color(0xFF9CA3AF)),
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
    );
  }
}

// ── Bottom Nav (Exact Client Pill Design) ────────────────────────────────────
class _TrainerBottomNav extends StatelessWidget {
  final int current;
  final ValueChanged<int> onTap;
  final double sf;
  final int unreadMessageCount;

  const _TrainerBottomNav({
    required this.current,
    required this.onTap,
    required this.sf,
    this.unreadMessageCount = 0,
  });

  static const _items = [
    (Iconsax.home, Iconsax.home_1, 'Home'),
    (Iconsax.calendar_1, Iconsax.calendar, 'Bookings'),
    (Iconsax.people, Iconsax.people, 'Clients'),
    (Iconsax.message, Iconsax.message_text, 'Messages'),
    (Iconsax.user, Iconsax.profile_circle, 'Profile'),
  ];

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final isCompact = screenW < 360;
    final hPad = (screenW * 0.025).clamp(6.0, 16.0);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(top: BorderSide(color: Color(0xFFEEEEEE), width: 0.9)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        left: true,
        right: true,
        minimum: const EdgeInsets.only(bottom: 4),
        child: Align(
          heightFactor: 1.0,
          alignment: Alignment.center,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 8),
              child: Row(
                children: List.generate(_items.length, (index) {
                  final item = _items[index];
                  final isSelected = current == index;

                  return Flexible(
                    flex: isSelected ? 2 : 1,
                    child: Center(
                      heightFactor: 1.0,
                      child: ApplePressScale(
                        scaleDown: 0.92,
                        pressedOpacity: 0.9,
                        child: InkWell(
                          onTap: () {
                            if (current != index) {
                              HapticFeedback.selectionClick();
                              onTap(index);
                            }
                          },
                          borderRadius: BorderRadius.circular(16),
                          child: AnimatedContainer(
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 240),
                            curve: kAppleCurve,
                            padding: EdgeInsets.symmetric(
                              horizontal: isSelected
                                  ? (isCompact ? 10 : 12)
                                  : (isCompact ? 6 : 8),
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected ? kDark : Colors.transparent,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Icon(
                                      isSelected ? item.$2 : item.$1,
                                      size: (20.0 * sf).clamp(17.0, 23.0),
                                      color: isSelected
                                          ? kLime
                                          : const Color(0xFF888888),
                                    ),
                                    if (index == 3 && unreadMessageCount > 0)
                                      Positioned(
                                        top: -4,
                                        right: -5,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                            vertical: 1,
                                          ),
                                          decoration: const BoxDecoration(
                                            color: Color(0xFFEF4444),
                                            shape: BoxShape.circle,
                                          ),
                                          constraints: const BoxConstraints(
                                            minWidth: 14,
                                            minHeight: 14,
                                          ),
                                          child: Center(
                                            child: Text(
                                              unreadMessageCount > 9
                                                  ? '9+'
                                                  : '$unreadMessageCount',
                                              style: const TextStyle(
                                                fontFamily: 'Outfit',
                                                fontSize: 8.5,
                                                fontWeight: FontWeight.w700,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                if (isSelected) ...[
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      item.$3,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      softWrap: false,
                                      style: TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: (11.5 * sf).clamp(10.0, 13.0),
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroStatPill extends StatelessWidget {
  final String value;
  final String label;
  final VoidCallback onTap;

  const _HeroStatPill({
    required this.value,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            children: [
              Text(
                value,
                style: const TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: kLime,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: Colors.white.withValues(alpha: 0.75),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
