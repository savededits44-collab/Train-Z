import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../routing/auth_entry.dart';
import '../../services/auth_service.dart';
import '../../services/trainer_account_service.dart';
import '../../shared/models/account_deletion_model.dart';
import '../../widgets/apple_motion.dart';

const Color _kDark = Color(0xFF111111);
const Color _kBg = Color(0xFFF9FAFB);
const Color _kCardBg = Colors.white;
const Color _kGrey = Color(0xFF6B7280);
const Color _kBorder = Color(0xFFE5E7EB);
const Color _kDanger = Color(0xFFEF4444);

/// Screen for Trainers to request account deletion.
/// Enforces business checks: blocks deletion if active bookings or pending payouts exist.
/// Preserves required financial and transaction records.
class TrainerAccountDeletionScreen extends StatefulWidget {
  final String? trainerId;

  const TrainerAccountDeletionScreen({super.key, this.trainerId});

  @override
  State<TrainerAccountDeletionScreen> createState() =>
      _TrainerAccountDeletionScreenState();
}

class _TrainerAccountDeletionScreenState
    extends State<TrainerAccountDeletionScreen> {
  final _formKey = GlobalKey<FormState>();
  final TrainerAccountService _accountService = TrainerAccountService.instance;

  late final String _trainerId;
  final TextEditingController _reasonCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  final TextEditingController _confirmDeleteCtrl = TextEditingController();

  bool _isCheckingEligibility = true;
  bool _isSubmitting = false;
  bool _confirmedRisk = false;
  bool _obscurePassword = true;
  TrainerDeletionEligibilityResult? _eligibility;

  bool get _isPhraseValid =>
      _confirmDeleteCtrl.text.trim().toUpperCase() == 'DELETE';

  @override
  void initState() {
    super.initState();
    _trainerId = widget.trainerId ??
        AuthService().currentUser?.uid ??
        '';
    _checkEligibility();
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmDeleteCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkEligibility() async {
    setState(() => _isCheckingEligibility = true);
    final result = await _accountService.checkDeletionEligibility(_trainerId);
    if (!mounted) return;
    setState(() {
      _eligibility = result;
      _isCheckingEligibility = false;
    });
  }

  Future<void> _requestDeletion() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_confirmedRisk) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please confirm that you understand your coach account will be closed.'),
          backgroundColor: _kDanger,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final confirmFinal = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          'Final Confirmation',
          style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700, color: _kDanger),
        ),
        content: const Text(
          'This permanently hides your coach profile, clears your public bio & photo, and deletes your login. Completed ledger records remain archived for compliance.',
          style: TextStyle(fontFamily: 'Outfit', fontSize: 13, color: _kGrey, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep Account', style: TextStyle(fontFamily: 'Outfit', color: _kGrey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _kDanger, foregroundColor: Colors.white),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Yes, Delete', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
    if (confirmFinal != true) return;

    setState(() => _isSubmitting = true);
    HapticFeedback.heavyImpact();

    try {
      await _accountService.requestAccountDeletion(
        trainerId: _trainerId,
        reason: _reasonCtrl.text.trim(),
        password: _passwordCtrl.text.trim().isNotEmpty ? _passwordCtrl.text.trim() : null,
      );

      if (!mounted) return;
      setState(() => _isSubmitting = false);

      // Show completion dialog and exit to auth entry cleanly
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: _kBorder),
          ),
          title: const Row(
            children: [
              Icon(Iconsax.tick_circle, color: Color(0xFF15803D), size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Account Deleted',
                  style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700, color: _kDark),
                ),
              ),
            ],
          ),
          content: const Text(
            'Your coaching profile is now closed and your account access has been deleted.\n\nCompleted booking and payout records remain archived for tax and audit compliance.',
            style: TextStyle(fontFamily: 'Outfit', fontSize: 13, color: _kGrey, height: 1.4),
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: _kDark,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Navigator.of(ctx).pop();
                Navigator.of(context).pushAndRemoveUntil(
                  appleRoute(authEntryScreen()),
                  (route) => false,
                );
              },
              child: const Text('Continue', style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w500)),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.toString().replaceFirst('AuthException: ', '').replaceFirst('Bad state: ', ''),
            style: const TextStyle(fontFamily: 'Outfit', color: Colors.white),
          ),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService().currentUser;
    final hasGoogleProvider = user?.providerData.any((p) => p.providerId == 'google.com') ?? false;
    final hasPasswordProvider = user?.providerData.any((p) => p.providerId == 'password') ?? false;
    final requiresPassword = hasPasswordProvider && !hasGoogleProvider;

    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: _kDark, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Delete Account',
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: _kDark,
          ),
        ),
      ),
      body: _isCheckingEligibility
          ? const Center(child: CircularProgressIndicator(color: _kDark))
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // ── Danger Banner ─────────────────────────────────
                  AppleEntrance(
                    index: 0,
                    child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFFCA5A5)),
                    ),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Iconsax.warning_2, color: _kDanger, size: 22),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Permanent Account Deletion',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: _kDanger,
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Deleting your account permanently closes your coach profile, removes you from client search, and deletes your login access.',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 12.5,
                            color: Color(0xFF991B1B),
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ),

                  const SizedBox(height: 20),

                  // ── Active Blockers Check ─────────────────────────
                  if (_eligibility != null && !_eligibility!.canDelete) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: _kCardBg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: _kDanger),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.block, color: _kDanger, size: 20),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Account Deletion Restricted',
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: _kDanger,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _eligibility!.blockerReason ?? 'Account cannot be deleted at this time.',
                            style: const TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 12.5,
                              color: Color(0xFF991B1B),
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (_eligibility!.hasActiveBookings)
                            const Text(
                              '• Complete or resolve all upcoming and held client sessions first.\n• Let booked clients know before closing your profile.',
                              style: TextStyle(fontFamily: 'Outfit', fontSize: 11.5, color: _kGrey, height: 1.4),
                            ),
                          if (_eligibility!.hasPendingPayouts)
                            const Text(
                              '• Wait for pending settlements to finish before closing your account.',
                              style: TextStyle(fontFamily: 'Outfit', fontSize: 11.5, color: _kGrey, height: 1.4),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],

                  // ── Data Retention Notice ─────────────────────────
                  AppleEntrance(
                    index: 1,
                    child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: _kCardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: _kBorder),
                    ),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Iconsax.receipt_2, color: _kDark, size: 20),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Financial & Audit Record Retention',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: _kDark,
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Completed session references and payout statements remain archived for financial compliance, while your personal bio, photo, and phone number are cleared.',
                          style: TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 12,
                            color: _kGrey,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ),

                  const SizedBox(height: 20),

                  // ── Deletion Reason ───────────────────────────────
                  const Text(
                    'Reason for leaving (Optional)',
                    style: TextStyle(fontFamily: 'Outfit', fontSize: 13, fontWeight: FontWeight.w700, color: _kDark),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _reasonCtrl,
                    maxLines: 3,
                    style: const TextStyle(fontFamily: 'Outfit', color: _kDark, fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'Please share your feedback or reason for closing your account...',
                      hintStyle: const TextStyle(color: _kGrey, fontFamily: 'Outfit', fontSize: 12),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: _kBorder),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: _kBorder),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: _kDark),
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // ── Identity Reauthentication ─────
                  if (requiresPassword) ...[
                    const Text(
                      'Confirm Current Password *',
                      style: TextStyle(fontFamily: 'Outfit', fontSize: 13, fontWeight: FontWeight.w700, color: _kDark),
                    ),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: _passwordCtrl,
                      obscureText: _obscurePassword,
                      style: const TextStyle(fontFamily: 'Outfit', color: _kDark),
                      decoration: InputDecoration(
                        hintText: 'Enter your current password to confirm',
                        hintStyle: const TextStyle(color: _kGrey, fontFamily: 'Outfit', fontSize: 12),
                        filled: true,
                        fillColor: Colors.white,
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscurePassword ? Iconsax.eye_slash : Iconsax.eye,
                            color: _kGrey,
                            size: 18,
                          ),
                          onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: _kBorder),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: _kBorder),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: _kDanger),
                        ),
                      ),
                      validator: (v) {
                        if (v == null || v.isEmpty) {
                          return 'Please enter your password to confirm identity';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                  ] else if (hasGoogleProvider) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _kBorder),
                      ),
                      child: Row(
                        children: [
                          const Icon(Iconsax.shield_tick, color: Color(0xFF15803D), size: 18),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              user?.email != null && user!.email!.isNotEmpty
                                  ? 'Verified via Google (${user.email}). You may confirm once with Google when deleting.'
                                  : 'Verified via Google. You may confirm once with Google when deleting.',
                              style: const TextStyle(fontFamily: 'Outfit', fontSize: 12, color: _kGrey, height: 1.35),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],

                  // ── Type DELETE Safeguard ─────────────────────────
                  const Text(
                    'Type "DELETE" to Confirm *',
                    style: TextStyle(fontFamily: 'Outfit', fontSize: 13, fontWeight: FontWeight.w700, color: _kDark),
                  ),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _confirmDeleteCtrl,
                    onChanged: (_) => setState(() {}),
                    textCapitalization: TextCapitalization.characters,
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: _kDanger,
                      letterSpacing: 1.2,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Type DELETE here',
                      hintStyle: const TextStyle(color: _kGrey, fontFamily: 'Outfit', fontSize: 12, letterSpacing: 0),
                      filled: true,
                      fillColor: Colors.white,
                      prefixIcon: const Icon(Iconsax.danger, size: 18, color: _kDark),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: _kBorder),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: _kBorder),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: _kDanger, width: 1.4),
                      ),
                    ),
                    validator: (v) {
                      if (v == null || v.trim().toUpperCase() != 'DELETE') {
                        return 'Please enter "DELETE" to confirm.';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),

                  // ── Risk Confirmation Checkbox ────────────────────
                  CheckboxListTile(
                    value: _confirmedRisk,
                    onChanged: (_eligibility != null && !_eligibility!.canDelete)
                        ? null
                        : (val) => setState(() => _confirmedRisk = val ?? false),
                    contentPadding: EdgeInsets.zero,
                    activeColor: _kDanger,
                    title: const Text(
                      'I understand my coach profile will be closed permanently and my login deleted.',
                      style: TextStyle(fontFamily: 'Outfit', fontSize: 12, color: _kDark),
                    ),
                    controlAffinity: ListTileControlAffinity.leading,
                  ),

                  const SizedBox(height: 24),

                  // ── Submit Deletion Button ────────────────────────
                  AppleEntrance(
                    index: 2,
                    child: ApplePressScale(
                      enabled: !(_isSubmitting ||
                          !_isPhraseValid ||
                          (_eligibility != null && !_eligibility!.canDelete)),
                      child: SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _kDanger,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor: const Color(0xFFE5E7EB),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          onPressed: (_isSubmitting ||
                                  !_isPhraseValid ||
                                  (_eligibility != null && !_eligibility!.canDelete))
                              ? null
                              : _requestDeletion,
                          child: _isSubmitting
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                )
                              : const Text(
                                  'Permanently Delete Account',
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                ],
              ),
            ),
    );
  }
}
