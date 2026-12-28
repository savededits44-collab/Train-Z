import 'package:flutter/material.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../features/client/presentation/screens/client_required_profile_screen.dart';
import '../../features/trainer/presentation/screens/trainer_register_screen.dart';
import '../../routing/auth_entry.dart';
import '../../services/auth_service.dart';
import '../../shared/models/user_model.dart';
import '../../widgets/app_widgets.dart';
import 'role_auth_choice_screen.dart';

class RoleSelectionScreen extends StatefulWidget {
  final bool isPostAuthRolePick;

  const RoleSelectionScreen({
    super.key,
    this.isPostAuthRolePick = false,
  });

  @override
  State<RoleSelectionScreen> createState() => _RoleSelectionScreenState();
}

class _RoleSelectionScreenState extends State<RoleSelectionScreen> {
  // 0 = Client/Athlete, 1 = Coach/Trainer
  int _selectedRole = 0;
  bool _submitting = false;

  Future<void> _handleSwitchAccount() async {
    await AuthService().signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => authEntryScreen()),
      (route) => false,
    );
  }

  Future<void> _handleContinue() async {
    if (_submitting) return;
    if (!widget.isPostAuthRolePick) {
      final role = _selectedRole == 1 ? UserRole.trainer : UserRole.client;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RoleAuthChoiceScreen(role: role),
        ),
      );
      return;
    }

    if (_selectedRole == 1) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const TrainerRegisterScreen(fromUnifiedGetIn: true),
        ),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final user = await AuthService().provisionClientForCurrentGoogleUser();
      if (!mounted) return;
      setState(() => _submitting = false);
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => ClientRequiredProfileScreen(initialUser: user),
        ),
        (route) => false,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not set up your account. Please try again.'),
          backgroundColor: Color(0xFF111111),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final sf = scaleFactor(context);
    final w = MediaQuery.of(context).size.width;
    final h = MediaQuery.of(context).size.height;
    final hPad = (w * 0.072).clamp(18.0, 32.0);
    final currentUser = widget.isPostAuthRolePick ? AuthService().currentUser : null;
    final rawName = (currentUser?.displayName ?? '').trim();
    final firstName = rawName.isNotEmpty ? rawName.split(' ').first : '';

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: hPad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(height: (h * 0.035 * sf).clamp(20.0, 44.0)),
              Row(
                children: [
                  const AppLogo(fontSize: 16),
                  const Spacer(),
                  if (widget.isPostAuthRolePick)
                    TextButton.icon(
                      onPressed: _submitting ? null : _handleSwitchAccount,
                      icon: const Icon(Iconsax.refresh, size: 14, color: kGrey),
                      label: const Text(
                        'Switch Google',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: kGrey,
                        ),
                      ),
                    ),
                ],
              ),
              if (widget.isPostAuthRolePick &&
                  (currentUser?.email ?? '').isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: kField,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: kBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const GoogleLogo(size: 14),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          currentUser!.email!,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: (11.0 * sf).clamp(10.0, 12.5),
                            fontWeight: FontWeight.w600,
                            color: kDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              SizedBox(height: (h * 0.03 * sf).clamp(16.0, 34.0)),
              Text(
                widget.isPostAuthRolePick && firstName.isNotEmpty
                    ? 'Welcome, $firstName.\nTell us who you are.'
                    : 'Tell us who\nyou are.',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: (30.0 * sf).clamp(24.0, 38.0),
                  fontWeight: FontWeight.w600,
                  color: kDark,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.isPostAuthRolePick
                    ? 'Looks like you are new here. Pick your role to complete quick setup.'
                    : 'Choose how you want to use TRAIN Z to tailor your experience.',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: (13.0 * sf).clamp(11.0, 14.0),
                  color: kGrey,
                ),
              ),
              SizedBox(height: (h * 0.04 * sf).clamp(24.0, 44.0)),

              // Card 1: Athlete / Client
              _RoleOptionCard(
                title: 'Athlete / Client',
                subtitle:
                    'Find top trainers, schedule sessions & track your personal fitness progress.',
                icon: Iconsax.user,
                selected: _selectedRole == 0,
                onTap: () => setState(() => _selectedRole = 0),
                sf: sf,
              ),

              SizedBox(height: (14.0 * sf).clamp(10.0, 18.0)),

              // Card 2: Personal Trainer
              _RoleOptionCard(
                title: 'Personal Trainer',
                subtitle:
                    'Train clients, manage bookings & grow your personal training career.',
                icon: Iconsax.teacher,
                selected: _selectedRole == 1,
                onTap: () => setState(() => _selectedRole = 1),
                sf: sf,
              ),

              SizedBox(height: (h * 0.06 * sf).clamp(32.0, 60.0)),

              AppPrimaryButton(
                label: 'Continue',
                loading: _submitting,
                onTap: _handleContinue,
              ),

              SizedBox(height: (h * 0.02 * sf).clamp(12.0, 24.0)),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleOptionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final double sf;

  const _RoleOptionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
    required this.sf,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: double.infinity,
        padding: EdgeInsets.all((16.0 * sf).clamp(12.0, 20.0)),
        decoration: BoxDecoration(
          color: selected ? kDark : kField,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? kDark : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: (42.0 * sf).clamp(34.0, 48.0),
              height: (42.0 * sf).clamp(34.0, 48.0),
              decoration: BoxDecoration(
                color: selected ? const Color(0xFF222222) : Colors.white,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: (20.0 * sf).clamp(16.0, 24.0),
                color: selected ? kLime : kDark,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: (14.5 * sf).clamp(12.5, 16.5),
                            fontWeight: FontWeight.w700,
                            color: selected ? Colors.white : kDark,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        selected ? Iconsax.tick_circle : Iconsax.record,
                        size: (18.0 * sf).clamp(15.0, 20.0),
                        color: selected ? kLime : const Color(0xFFCCCCCC),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: (11.5 * sf).clamp(9.5, 12.5),
                      color: selected
                          ? Colors.white.withValues(alpha: 0.65)
                          : kGrey,
                      height: 1.35,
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
