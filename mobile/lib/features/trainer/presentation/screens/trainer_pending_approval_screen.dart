import 'dart:async';
import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../core/config/auth_config.dart';
import '../../../../routing/auth_entry.dart';
import '../../../../services/trainer_profile_service.dart';
import '../../../../screens/trainer/trainer_dashboard.dart';
import '../../../../shared/models/trainer_profile_model.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';
import '../../controllers/trainer_auth_controller.dart';
import 'trainer_approved_screen.dart';
import 'trainer_login_screen.dart';
import 'trainer_rejected_screen.dart';

class TrainerPendingApprovalScreen extends StatefulWidget {
  const TrainerPendingApprovalScreen({super.key});

  @override
  State<TrainerPendingApprovalScreen> createState() =>
      _TrainerPendingApprovalScreenState();
}

class _TrainerPendingApprovalScreenState
    extends State<TrainerPendingApprovalScreen> {
  final _trainerAuthController = TrainerAuthController();
  StreamSubscription<TrainerProfileModel?>? _statusSub;
  bool _isRefreshing = false;
  bool _navigated = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _subscribeRealtimeStatus();
    _refreshStatus();
  }

  void _subscribeRealtimeStatus() {
    _statusSub = _trainerAuthController.streamTrainerStatus().listen(
      (profile) {
        if (!mounted || _navigated || profile == null) return;
        if (profile.verificationStatus == TrainerVerificationStatus.approved) {
          _navigated = true;
          Navigator.of(context).pushReplacement(
            appleRoute(TrainerApprovedScreen(profile: profile)),
          );
        } else if (profile.verificationStatus ==
            TrainerVerificationStatus.rejected) {
          _navigated = true;
          Navigator.of(context).pushReplacement(
            appleRoute(TrainerRejectedScreen(profile: profile)),
          );
        }
      },
      onError: (_) {
        // Non-fatal; manual refresh remains available
      },
    );
  }

  @override
  void dispose() {
    _statusSub?.cancel();
    _trainerAuthController.dispose();
    super.dispose();
  }

  Future<void> _refreshStatus() async {
    setState(() {
      _isRefreshing = true;
      _statusMessage = null;
    });

    final profile = await _trainerAuthController.refreshTrainerStatus();

    if (!mounted || _navigated) return;
    setState(() => _isRefreshing = false);

    if (profile != null) {
      if (profile.verificationStatus == TrainerVerificationStatus.approved) {
        _navigated = true;
        Navigator.of(context).pushReplacement(
          appleRoute(TrainerApprovedScreen(profile: profile)),
        );
      } else if (profile.verificationStatus == TrainerVerificationStatus.rejected) {
        _navigated = true;
        Navigator.of(context).pushReplacement(
          appleRoute(TrainerRejectedScreen(profile: profile)),
        );
      } else {
        setState(() {
          _statusMessage = 'Your application is currently under review — portal access unlocks automatically once approved.';
        });
      }
    }
  }

  Future<void> _handleSignOut() async {
    await _trainerAuthController.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      appleRoute(
        AuthConfig.unifiedGetInFlow
            ? authEntryScreen()
            : const TrainerLoginScreen(),
      ),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final w = MediaQuery.of(context).size.width;
    final h = MediaQuery.of(context).size.height;
    final hPad = (w * 0.065).clamp(18.0, 28.0);
    final profile = _trainerAuthController.currentTrainerProfile;
    final fallbackService = TrainerProfileService.instance;
    final categoryName = profile?.category.displayName ?? fallbackService.category.displayName;
    final preferredRate = profile?.hourlyRate ?? fallbackService.hourlyRate;
    final areaLabel = (profile?.serviceAreas.isNotEmpty ?? false)
        ? profile!.serviceAreas.first
        : (fallbackService.serviceAreas.isNotEmpty
            ? fallbackService.serviceAreas.first
            : 'Home Sessions');

    return Scaffold(
      backgroundColor: const Color(0xFFF9FAFB),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const AppLogo(fontSize: 16),
        centerTitle: true,
        actions: [
          TextButton.icon(
            onPressed: _handleSignOut,
            icon: const Icon(Iconsax.logout, size: 16, color: kGrey),
            label: const Text(
              'Sign Out',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontSize: 12,
                color: kGrey,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 16),
          physics: const BouncingScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Luxury Dark Status Hero Card
              AppleEntrance(
                index: 0,
                child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF121318), Color(0xFF1B1D24)],
                  ),
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: kLime.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Iconsax.clock, size: 12, color: kLime),
                          SizedBox(width: 6),
                          Text(
                            'UNDER ADMIN REVIEW',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: kLime,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Application received.\nReview in progress.',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (24.0 * sf).clamp(20.0, 28.0),
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        height: 1.15,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Our review team is verifying your selfie, coaching profile, working hours, and requested rate.',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (12.5 * sf).clamp(11.0, 14.0),
                        color: Colors.white.withValues(alpha: 0.72),
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.08),
                        ),
                      ),
                      child: const Row(
                        children: [
                          _ApprovalStagePill(label: '1. Applied', done: true),
                          SizedBox(width: 6),
                          _ApprovalStagePill(label: '2. Admin Review', active: true),
                          SizedBox(width: 6),
                          _ApprovalStagePill(label: '3. Go Live'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              ),

              const SizedBox(height: 16),

              // Hybrid Unlocks Card
              AppleEntrance(
                index: 1,
                child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFEAECEF)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'WHAT UNLOCKS AFTER APPROVAL',
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: kGrey,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _buildUnlockRow(
                      icon: Iconsax.flash_1,
                      title: 'Quick Nearby Bookings (Fixed Price)',
                      subtitle:
                          'Clients in $areaLabel book fixed plans. The first trainer to accept gets the session.',
                    ),
                  ],
                ),
              ),
              ),

              const SizedBox(height: 14),

              // Application Summary Card
              AppleEntrance(
                index: 2,
                child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFFEAECEF)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Text(
                            'APPLICATION SUMMARY',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: kGrey,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF7ED),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: const Color(0xFFFED7AA)),
                          ),
                          child: const Text(
                            'PENDING',
                            style: TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFC2410C),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 22, color: Color(0xFFF3F4F6)),
                    _buildDetailRow('Coach Tier', categoryName),
                    const Divider(height: 20, color: Color(0xFFF3F4F6)),
                    _buildDetailRow(
                      'Requested Direct Rate',
                      '₹$preferredRate / session',
                    ),
                    const Divider(height: 20, color: Color(0xFFF3F4F6)),
                    _buildDetailRow('Service Area', areaLabel),
                    const Divider(height: 20, color: Color(0xFFF3F4F6)),
                    _buildDetailRow('Portal Access', 'Unlocks on Approval'),
                  ],
                ),
              ),
              ),

              if (_statusMessage != null) ...[
                const SizedBox(height: 16),
                Center(
                  child: Text(
                    _statusMessage!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 12,
                      color: Color(0xFFC2410C),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],

              SizedBox(height: (h * 0.028 * sf).clamp(20.0, 32.0)),

              AppleEntrance(
                index: 3,
                child: ApplePressScale(
                  child: AppPrimaryButton(
                    label: 'Check Approval Status',
                    loading: _isRefreshing,
                    onTap: _refreshStatus,
                  ),
                ),
              ),

              const SizedBox(height: 10),

              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.of(context).pushReplacement(
                      appleRoute(const TrainerDashboard()),
                    );
                  },
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFFD1D5DB)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Explore App While Waiting',
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: kDark,
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 14),

              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Iconsax.info_circle, size: 14, color: kGrey),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Need help? Contact trainers@trainz.app',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: (11.5 * sf).clamp(10.5, 12.5),
                        color: kGrey,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUnlockRow({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: const Color(0xFFF5F6F8),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 16, color: kDark),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: kDark,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 11.5,
                  color: kGrey,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontFamily: 'Outfit',
            fontSize: 12,
            color: kGrey,
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Outfit',
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: kDark,
            ),
          ),
        ),
      ],
    );
  }
}

class _ApprovalStagePill extends StatelessWidget {
  final String label;
  final bool done;
  final bool active;

  const _ApprovalStagePill({
    required this.label,
    this.done = false,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final bgColor = active
        ? kLime
        : (done
            ? Colors.white.withValues(alpha: 0.16)
            : Colors.white.withValues(alpha: 0.05));
    final textColor = active
        ? kDark
        : (done ? Colors.white : Colors.white.withValues(alpha: 0.55));
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: 10.5,
            fontWeight: (active || done) ? FontWeight.w700 : FontWeight.w500,
            color: textColor,
          ),
        ),
      ),
    );
  }
}

