import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import '../../../../services/client_address_service.dart';
import '../../../../services/instant_booking_service.dart';
import '../../../../services/location_service.dart';
import '../../../../shared/models/client_address_model.dart';
import '../../../../shared/models/instant_booking_models.dart';
import '../../../../theme/app_theme.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';
import 'client_instant_booking_status_screen.dart';
import 'saved_locations_screen.dart';
import 'workout_location_screen.dart';

/// Classic, iOS-inspired Client Instant Booking screen.
/// Features grouped inset cards, hairline dividers, smooth spring animations,
/// flat platform pricing (upfront Razorpay checkout), area/city privacy, and
/// automatic refund if no trainer accepts within 2 minutes.
class ClientInstantBookingScreen extends StatefulWidget {
  final String? initialGoal;

  const ClientInstantBookingScreen({super.key, this.initialGoal});

  @override
  State<ClientInstantBookingScreen> createState() =>
      _ClientInstantBookingScreenState();
}

class _ClientInstantBookingScreenState
    extends State<ClientInstantBookingScreen> {
  final _service = InstantBookingService.instance;
  final _notesController = TextEditingController();
  late final Razorpay _razorpay;

  InstantBookingConfig _config = const InstantBookingConfig();
  String _selectedGoal = kInstantBookingGoals.first;
  ClientAddressModel? _selectedAddress;
  InstantBookingOrder? _activeOrder;

  bool _isLoadingInit = true;
  bool _isProcessing = false;
  String? _errorMessage;

  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';

  @override
  void initState() {
    super.initState();
    if (widget.initialGoal != null && widget.initialGoal!.trim().isNotEmpty) {
      _selectedGoal = widget.initialGoal!.trim();
    }
    _razorpay = Razorpay();
    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _onPaymentSuccess);
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _onPaymentError);
    _razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, _onExternalWallet);
    _loadInitialData();
  }

  @override
  void dispose() {
    _razorpay.clear();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    setState(() {
      _isLoadingInit = true;
      _errorMessage = null;
    });
    try {
      final results = await Future.wait([
        _service.fetchConfig(),
        _uid.isNotEmpty
            ? ClientAddressService.instance.getDefaultAddress(_uid)
            : Future.value(null),
      ]);
      if (!mounted) return;
      setState(() {
        _config = results[0] as InstantBookingConfig;
        _selectedAddress = results[1] as ClientAddressModel?;
        _isLoadingInit = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingInit = false;
        _errorMessage = 'Could not load Instant Booking details. Please retry.';
      });
    }
  }

  Future<void> _changeLocation() async {
    HapticFeedback.selectionClick();
    final picked = await Navigator.of(context).push<ClientAddressModel>(
      appleRoute(
        SavedLocationsScreen(
          clientId: _uid,
          selectMode: true,
          selectedAddressId: _selectedAddress?.id,
        ),
      ),
    );
    if (!mounted) return;
    if (picked != null) {
      setState(() {
        _selectedAddress = picked;
        _errorMessage = null;
      });
    } else if (_uid.isNotEmpty) {
      final refreshed = await ClientAddressService.instance
          .getDefaultAddress(_uid)
          .catchError((_) => _selectedAddress);
      if (mounted) setState(() => _selectedAddress = refreshed);
    }
  }

  Future<void> _addLocation() async {
    HapticFeedback.selectionClick();
    final saved = await Navigator.of(context).push<ClientAddressModel>(
      appleRoute(const WorkoutLocationScreen(popWithAddress: true)),
    );
    if (!mounted || saved == null) return;
    setState(() {
      _selectedAddress = saved;
      _errorMessage = null;
    });
  }

  Future<void> _startInstantBooking() async {
    if (_isProcessing) return;
    FocusScope.of(context).unfocus();

    final address = _selectedAddress;
    if (address == null) {
      HapticFeedback.heavyImpact();
      setState(() {
        _errorMessage =
            'Please add or select a Workout Location before booking instantly.';
      });
      return;
    }

    if (!ClientAddressModel.isCityInServiceArea(
      address.city,
      LocationService.instance.activeCities,
    )) {
      HapticFeedback.heavyImpact();
      setState(() => _errorMessage = ClientAddressModel.outOfServiceAreaMessage);
      return;
    }

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });
    HapticFeedback.mediumImpact();

    try {
      if (InstantBookingService.useDirectFirestoreMode) {
        final bookingId = await _service.startDirectInstantBooking(
          address: address,
          goal: _selectedGoal,
          notes: _notesController.text.trim(),
        );
        if (!mounted) return;
        HapticFeedback.heavyImpact();
        Navigator.of(context).pushReplacement(
          appleRoute(
            ClientInstantBookingStatusScreen(bookingId: bookingId),
          ),
        );
        return;
      }

      final order = await _service.createOrder(
        addressId: address.id,
        goal: _selectedGoal,
        notes: _notesController.text.trim(),
      );
      _activeOrder = order;
      if (!mounted) return;

      final user = FirebaseAuth.instance.currentUser;
      _razorpay.open({
        'key': order.keyId,
        'amount': order.amountPaise,
        'currency': order.currency,
        'order_id': order.orderId,
        'name': 'TRAIN Z',
        'description': 'Instant Session • $_selectedGoal (${order.area})',
        'prefill': {
          'name': user?.displayName ?? 'TRAIN Z Athlete',
          'email': user?.email ?? '',
          'contact': user?.phoneNumber ?? '',
        },
        'theme': {'color': '#111111'},
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isProcessing = false;
        _errorMessage = InstantBookingService.useDirectFirestoreMode
            ? 'Unable to start Instant Booking: $e'
            : 'Unable to start Instant Booking payment: $e';
      });
    }
  }

  Future<void> _onPaymentSuccess(PaymentSuccessResponse response) async {
    final order = _activeOrder;
    if (order == null) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _errorMessage =
              'Payment received but order context was lost. Contact support.';
        });
      }
      return;
    }

    try {
      final bookingId = await _service.verifyAndBroadcast(
        paymentDocId: order.paymentDocId,
        razorpayOrderId: response.orderId ?? order.orderId,
        razorpayPaymentId: response.paymentId ?? '',
        razorpaySignature: response.signature ?? '',
      );
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      Navigator.of(context).pushReplacement(
        appleRoute(
          ClientInstantBookingStatusScreen(bookingId: bookingId),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isProcessing = false;
        _errorMessage = 'Payment verification failed: $e';
      });
    }
  }

  void _onPaymentError(PaymentFailureResponse response) {
    if (!mounted) return;
    setState(() {
      _isProcessing = false;
      _errorMessage = response.message?.isNotEmpty == true
          ? response.message!
          : 'Payment was cancelled. You were not charged.';
    });
  }

  void _onExternalWallet(ExternalWalletResponse response) {
    if (!mounted) return;
    setState(() => _isProcessing = false);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF000000) : const Color(0xFFF2F2F7);
    final cardColor = isDark ? const Color(0xFF141419) : Colors.white;
    final hairline = isDark ? const Color(0xFF26262E) : const Color(0xFFE5E5EA);
    final primaryText = isDark ? const Color(0xFFF9FAFB) : kDark;
    final mutedText = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);
    final addr = _selectedAddress;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark ? AppTheme.darkOverlayStyle : AppTheme.lightOverlayStyle,
      child: GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: bgColor,
        resizeToAvoidBottomInset: true,
        appBar: AppBar(
          backgroundColor: cardColor,
          foregroundColor: primaryText,
          systemOverlayStyle:
              isDark ? AppTheme.darkOverlayStyle : AppTheme.lightOverlayStyle,
          elevation: 0,
          scrolledUnderElevation: 0.5,
          surfaceTintColor: Colors.transparent,
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(0.6),
            child: Container(height: 0.6, color: hairline),
          ),
          leading: IconButton(
            icon: Icon(Icons.arrow_back_ios_new_rounded,
                size: 18, color: primaryText),
            onPressed: _isProcessing ? null : () => Navigator.of(context).pop(),
          ),
          title: Text(
            'Instant Booking',
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: 17,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
              color: primaryText,
            ),
          ),
          centerTitle: true,
        ),
        body: AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          switchInCurve: kAppleCurve,
          child: _isLoadingInit
              ? const Center(child: CupertinoActivityIndicator(radius: 13))
              : SingleChildScrollView(
                  key: const ValueKey('instant_form'),
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 128),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ── Classic Header Summary Card ──
                      AppleEntrance(
                        index: 0,
                        offsetY: 0.04,
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: cardColor,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: hairline, width: 0.8),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black
                                    .withValues(alpha: isDark ? 0.25 : 0.04),
                                blurRadius: 20,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? AppTheme.accentLime
                                          : kDark,
                                      borderRadius: BorderRadius.circular(13),
                                    ),
                                    child: Icon(
                                      Iconsax.flash_1,
                                      size: 21,
                                      color: isDark
                                          ? kDark
                                          : AppTheme.accentLime,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'On-Demand Coach',
                                          style: TextStyle(
                                            fontFamily: 'Outfit',
                                            fontSize: 17,
                                            fontWeight: FontWeight.w600,
                                            letterSpacing: -0.2,
                                            color: primaryText,
                                          ),
                                        ),
                                        Text(
                                          'Live siren dispatch to nearby coaches',
                                          style: TextStyle(
                                            fontFamily: 'Outfit',
                                            fontSize: 12,
                                            color: mutedText,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    _config.formattedPrice,
                                    style: TextStyle(
                                      fontFamily: 'Outfit',
                                      fontSize: 22,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.4,
                                      color: primaryText,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              Divider(height: 0.7, thickness: 0.7, color: hairline),
                              const SizedBox(height: 12),
                              _SummaryMetaRow(
                                label: 'Start window',
                                value: 'Within ~60 min',
                                primaryText: primaryText,
                                mutedText: mutedText,
                              ),
                              const SizedBox(height: 8),
                              _SummaryMetaRow(
                                label: 'Session duration',
                                value: '${_config.sessionDurationMinutes} min • 1-on-1',
                                primaryText: primaryText,
                                mutedText: mutedText,
                              ),
                              const SizedBox(height: 8),
                              _SummaryMetaRow(
                                label: 'Refund guarantee',
                                value: 'Auto-refund in 2 min if unmatched',
                                valueColor: const Color(0xFF16A34A),
                                primaryText: primaryText,
                                mutedText: mutedText,
                              ),
                              if (InstantBookingService.useDirectFirestoreMode) ...[
                                const SizedBox(height: 8),
                                _SummaryMetaRow(
                                  label: 'Payment mode',
                                  value: 'Direct real-time (no gateway)',
                                  valueColor: const Color(0xFF2563EB),
                                  primaryText: primaryText,
                                  mutedText: mutedText,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 22),

                      // ── Section: Focus / Goal ──
                      AppleEntrance(
                        index: 1,
                        offsetY: 0.04,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _GroupLabel(text: 'SESSION FOCUS', color: mutedText),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: kInstantBookingGoals.map((goal) {
                                final selected = _selectedGoal == goal;
                                return ApplePressScale(
                                  scaleDown: 0.95,
                                  child: GestureDetector(
                                    onTap: _isProcessing
                                        ? null
                                        : () {
                                            HapticFeedback.selectionClick();
                                            setState(() => _selectedGoal = goal);
                                          },
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 220),
                                      curve: kAppleCurve,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? (isDark
                                                ? AppTheme.accentLime
                                                : kDark)
                                            : cardColor,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: selected
                                              ? (isDark
                                                  ? AppTheme.accentLime
                                                  : kDark)
                                              : hairline,
                                          width: 0.9,
                                        ),
                                      ),
                                      child: Text(
                                        goal,
                                        style: TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: 13,
                                          fontWeight: selected
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                          color: selected
                                              ? (isDark ? kDark : Colors.white)
                                              : primaryText,
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 22),

                      // ── Section: Workout Location ──
                      AppleEntrance(
                        index: 2,
                        offsetY: 0.04,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _GroupLabel(
                                text: 'WORKOUT LOCATION', color: mutedText),
                            const SizedBox(height: 8),
                            ApplePressScale(
                              scaleDown: 0.985,
                              child: Material(
                                color: cardColor,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                  side: BorderSide(color: hairline, width: 0.8),
                                ),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(18),
                                  onTap: _isProcessing
                                      ? null
                                      : (addr != null
                                          ? _changeLocation
                                          : _addLocation),
                                  child: Padding(
                                    padding: const EdgeInsets.all(15),
                                    child: addr == null
                                        ? Row(
                                            children: [
                                              Container(
                                                width: 40,
                                                height: 40,
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFFFFBEB),
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                ),
                                                child: const Icon(
                                                  Iconsax.location_add,
                                                  size: 19,
                                                  color: Color(0xFFB45309),
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      'Add workout location',
                                                      style: TextStyle(
                                                        fontFamily: 'Outfit',
                                                        fontSize: 14.5,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: primaryText,
                                                      ),
                                                    ),
                                                    Text(
                                                      'Required before sending alert',
                                                      style: TextStyle(
                                                        fontFamily: 'Outfit',
                                                        fontSize: 11.5,
                                                        color: mutedText,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const Icon(
                                                Icons.chevron_right_rounded,
                                                size: 20,
                                                color: Color(0xFF9CA3AF),
                                              ),
                                            ],
                                          )
                                        : Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Container(
                                                    width: 40,
                                                    height: 40,
                                                    decoration: BoxDecoration(
                                                      color: isDark
                                                          ? const Color(
                                                              0xFF1F1F27)
                                                          : const Color(
                                                              0xFFF3F4F6),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              12),
                                                    ),
                                                    child: Icon(
                                                      addr.isHomeLabel
                                                          ? Iconsax.home_2
                                                          : Iconsax.location,
                                                      size: 19,
                                                      color: primaryText,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 12),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          addr.label,
                                                          style: TextStyle(
                                                            fontFamily: 'Outfit',
                                                            fontSize: 14.5,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                            color: primaryText,
                                                          ),
                                                        ),
                                                        Text(
                                                          addr.publicAreaCity,
                                                          style: TextStyle(
                                                            fontFamily: 'Outfit',
                                                            fontSize: 12.5,
                                                            color: mutedText,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  Text(
                                                    'Change',
                                                    style: TextStyle(
                                                      fontFamily: 'Outfit',
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: isDark
                                                          ? AppTheme.accentLime
                                                          : kDark,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 2),
                                                  const Icon(
                                                    Icons.chevron_right_rounded,
                                                    size: 18,
                                                    color: Color(0xFF9CA3AF),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 11),
                                              Divider(
                                                height: 0.7,
                                                thickness: 0.7,
                                                color: hairline,
                                              ),
                                              const SizedBox(height: 9),
                                              Row(
                                                children: [
                                                  const Icon(
                                                    Icons.lock_outline_rounded,
                                                    size: 13.5,
                                                    color: Color(0xFF16A34A),
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Expanded(
                                                    child: Text(
                                                      'Coaches see only ${addr.publicAreaCity} until one accepts.',
                                                      style: TextStyle(
                                                        fontFamily: 'Outfit',
                                                        fontSize: 11,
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
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 22),

                      // ── Section: Note ──
                      AppleEntrance(
                        index: 3,
                        offsetY: 0.04,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _GroupLabel(
                                text: 'NOTE FOR COACH (OPTIONAL)',
                                color: mutedText),
                            const SizedBox(height: 8),
                            Container(
                              decoration: BoxDecoration(
                                color: cardColor,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: hairline, width: 0.8),
                              ),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 6),
                              child: TextField(
                                controller: _notesController,
                                maxLines: 2,
                                maxLength: 200,
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 13.5,
                                  color: primaryText,
                                ),
                                decoration: InputDecoration(
                                  hintText:
                                      'Equipment available, focus area, injury note...',
                                  hintStyle: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 13,
                                    color: mutedText,
                                  ),
                                  counterStyle: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 10.5,
                                    color: mutedText,
                                  ),
                                  border: InputBorder.none,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      AnimatedSize(
                        duration: const Duration(milliseconds: 220),
                        curve: kAppleCurve,
                        child: _errorMessage == null
                            ? const SizedBox.shrink()
                            : Padding(
                                padding: const EdgeInsets.only(top: 14),
                                child: Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? const Color(0xFF2B1113)
                                        : const Color(0xFFFEF2F2),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: isDark
                                          ? const Color(0xFF7F1D1D)
                                          : const Color(0xFFFCA5A5),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.error_outline_rounded,
                                        color: Color(0xFFDC2626),
                                        size: 18,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          _errorMessage!,
                                          style: TextStyle(
                                            fontFamily: 'Outfit',
                                            fontSize: 12.5,
                                            color: isDark
                                                ? const Color(0xFFFCA5A5)
                                                : const Color(0xFFB91C1C),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
        ),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            color: cardColor,
            border: Border(top: BorderSide(color: hairline, width: 0.7)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: ApplePressScale(
              scaleDown: 0.975,
              enabled: !_isProcessing,
              child: SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton(
                  onPressed: _isProcessing ? null : _startInstantBooking,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isDark ? AppTheme.accentLime : kDark,
                    foregroundColor: isDark ? kDark : Colors.white,
                    disabledBackgroundColor:
                        isDark ? const Color(0xFF26262E) : const Color(0xFFE5E7EB),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    elevation: 0,
                  ),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: _isProcessing
                        ? Row(
                            key: const ValueKey('loading'),
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              CupertinoActivityIndicator(
                                radius: 9,
                                color: isDark ? kDark : Colors.white,
                              ),
                              const SizedBox(width: 10),
                              const Text(
                                'Preparing Instant Request...',
                                style: TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          )
                        : Row(
                            key: const ValueKey('ready'),
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Iconsax.flash_1,
                                size: 17,
                                color: isDark ? kDark : AppTheme.accentLime,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                InstantBookingService.useDirectFirestoreMode
                                    ? 'Book Now • ${_config.formattedPrice}'
                                    : 'Pay ${_config.formattedPrice} & Find Coach',
                                style: const TextStyle(
                                  fontFamily: 'Outfit',
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.1,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  final String text;
  final Color color;
  const _GroupLabel({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'Outfit',
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.7,
          color: color,
        ),
      ),
    );
  }
}

class _SummaryMetaRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final Color primaryText;
  final Color mutedText;

  const _SummaryMetaRow({
    required this.label,
    required this.value,
    this.valueColor,
    required this.primaryText,
    required this.mutedText,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: 12.5,
            color: mutedText,
          ),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontFamily: 'Outfit',
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: valueColor ?? primaryText,
            ),
          ),
        ),
      ],
    );
  }
}
