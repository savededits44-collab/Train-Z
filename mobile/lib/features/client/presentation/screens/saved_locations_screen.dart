import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../services/auth_service.dart';
import '../../../../services/client_address_service.dart';
import '../../../../shared/models/client_address_model.dart';
import '../../../../theme/app_theme.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';
import 'workout_location_screen.dart';

/// Client Saved Locations screen (Profile > Saved Locations and Booking picker).
/// Supports real-time list, add, edit, delete, and set default.
class SavedLocationsScreen extends StatefulWidget {
  final String? clientId;
  final bool selectMode;
  final String? selectedAddressId;

  const SavedLocationsScreen({
    super.key,
    this.clientId,
    this.selectMode = false,
    this.selectedAddressId,
  });

  @override
  State<SavedLocationsScreen> createState() => _SavedLocationsScreenState();
}

class _SavedLocationsScreenState extends State<SavedLocationsScreen> {
  final _addressService = ClientAddressService.instance;
  late final String _uid;
  Stream<List<ClientAddressModel>>? _addressesStream;
  String? _busyAddressId;

  @override
  void initState() {
    super.initState();
    _uid = (widget.clientId?.trim().isNotEmpty ?? false)
        ? widget.clientId!.trim()
        : (AuthService.instance.currentUser?.uid ?? '');
    _addressesStream = _addressService.streamAddresses(_uid);
  }

  Future<void> _openAddLocation() async {
    HapticFeedback.lightImpact();
    final saved = await Navigator.of(context).push<ClientAddressModel>(
      appleRoute(WorkoutLocationScreen(popWithAddress: widget.selectMode)),
    );
    if (!mounted) return;
    if (widget.selectMode && saved != null) {
      Navigator.of(context).pop<ClientAddressModel>(saved);
    }
  }

  Future<void> _openEditLocation(ClientAddressModel address) async {
    HapticFeedback.lightImpact();
    await Navigator.of(context).push<ClientAddressModel>(
      appleRoute(WorkoutLocationScreen(existingAddress: address)),
    );
  }

  Future<void> _handleSetDefault(ClientAddressModel address) async {
    if (_busyAddressId != null || address.isDefault) return;
    HapticFeedback.selectionClick();
    setState(() => _busyAddressId = address.id);
    try {
      await _addressService.setDefaultAddress(uid: _uid, addressId: address.id);
      if (!mounted) return;
      _showSnack('${address.label} set as default workout location.');
    } catch (_) {
      if (!mounted) return;
      _showSnack('Could not update default location. Please try again.');
    } finally {
      if (mounted) setState(() => _busyAddressId = null);
    }
  }

  Future<void> _handleDelete(ClientAddressModel address) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF141419) : Colors.white,
        title: Text(
          'Delete "${address.label}"?',
          style: TextStyle(
            fontFamily: 'Outfit',
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.white : kDark,
          ),
        ),
        content: Text(
          'This workout address will be removed from your saved locations.',
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: 13,
            color: isDark ? const Color(0xFFA1A1AA) : const Color(0xFF4B5563),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _busyAddressId = address.id);
    try {
      await _addressService.deleteAddress(uid: _uid, addressId: address.id);
      if (!mounted) return;
      _showSnack('Location deleted.');
    } catch (_) {
      if (!mounted) return;
      _showSnack('Failed to delete location. Please try again.');
    } finally {
      if (mounted) setState(() => _busyAddressId = null);
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF0B0B0F) : const Color(0xFFF9FAFB);
    final cardColor = isDark ? const Color(0xFF141419) : Colors.white;
    final borderColor = isDark ? const Color(0xFF2B2B35) : const Color(0xFFE5E7EB);
    final primaryText = isDark ? const Color(0xFFF9FAFB) : kDark;
    final mutedText = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF6B7280);
    final accentFill = isDark ? AppTheme.accentLime : kDark;
    final accentInk = isDark ? kDark : Colors.white;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: cardColor,
        foregroundColor: primaryText,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(Iconsax.arrow_left, color: primaryText),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        systemOverlayStyle:
            isDark ? AppTheme.darkOverlayStyle : AppTheme.lightOverlayStyle,
        title: Text(
          widget.selectMode ? 'Choose Workout Location' : 'Saved Locations',
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: primaryText,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        top: false,
        child: StreamBuilder<List<ClientAddressModel>>(
          stream: _addressesStream,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return Center(
                child: CircularProgressIndicator(color: primaryText, strokeWidth: 2),
              );
            }

            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Iconsax.warning_2, size: 38, color: Color(0xFFEF4444)),
                      const SizedBox(height: 12),
                      Text(
                        'Could not load saved locations. Check your connection and try again.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontFamily: 'Outfit', color: primaryText),
                      ),
                      const SizedBox(height: 14),
                      ElevatedButton(
                        onPressed: () => setState(() {
                          _addressesStream = _addressService.streamAddresses(_uid);
                        }),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accentFill,
                          foregroundColor: accentInk,
                        ),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              );
            }

            final addresses = snapshot.data ?? const [];

            if (addresses.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: cardColor,
                          shape: BoxShape.circle,
                          border: Border.all(color: borderColor),
                        ),
                        child: Icon(
                          Iconsax.location,
                          size: 36,
                          color: isDark ? AppTheme.accentLime : kDark,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'No saved workout locations yet',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: primaryText,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Add where your trainer should come for sessions. Your exact address is shared only after payment.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 13,
                          color: mutedText,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 22),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton.icon(
                          onPressed: _openAddLocation,
                          icon: const Icon(Iconsax.add, size: 18),
                          label: const Text(
                            'Add Workout Location',
                            style: TextStyle(fontFamily: 'Outfit', fontWeight: FontWeight.w700),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accentFill,
                            foregroundColor: accentInk,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }

            return Column(
              children: [
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                    itemCount: addresses.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final address = addresses[index];
                      final isBusy = _busyAddressId == address.id;
                      final isSelected =
                          widget.selectMode && widget.selectedAddressId == address.id;

                      return Material(
                        color: cardColor,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                            color: (isSelected || address.isDefault)
                                ? (isDark ? AppTheme.accentLime : kDark)
                                : borderColor,
                            width: (isSelected || address.isDefault) ? 1.5 : 1.0,
                          ),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: widget.selectMode
                              ? () => Navigator.of(context).pop<ClientAddressModel>(address)
                              : () => _openEditLocation(address),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? const Color(0xFF1C1C23)
                                            : const Color(0xFFF3F4F6),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Icon(
                                        address.isHomeLabel
                                            ? Iconsax.home_2
                                            : Iconsax.location,
                                        size: 18,
                                        color: isDark ? AppTheme.accentLime : kDark,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            address.label,
                                            style: TextStyle(
                                              fontFamily: 'Outfit',
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              color: primaryText,
                                            ),
                                          ),
                                          if (address.isDefault)
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: AppTheme.accentLime,
                                                borderRadius: BorderRadius.circular(6),
                                              ),
                                              child: const Text(
                                                'DEFAULT',
                                                style: TextStyle(
                                                  fontFamily: 'Outfit',
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: kDark,
                                                  letterSpacing: 0.6,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (isBusy)
                                      SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: primaryText,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  address.fullAddress,
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 12.5,
                                    color: mutedText,
                                    height: 1.4,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    if (!address.isDefault)
                                      TextButton.icon(
                                        onPressed: isBusy
                                            ? null
                                            : () => _handleSetDefault(address),
                                        icon: const Icon(Iconsax.tick_circle, size: 15),
                                        label: const Text('Set Default'),
                                        style: TextButton.styleFrom(
                                          foregroundColor: primaryText,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          minimumSize: Size.zero,
                                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                          textStyle: const TextStyle(
                                            fontFamily: 'Outfit',
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    TextButton.icon(
                                      onPressed: isBusy
                                          ? null
                                          : () => _openEditLocation(address),
                                      icon: const Icon(Iconsax.edit_2, size: 15),
                                      label: const Text('Edit'),
                                      style: TextButton.styleFrom(
                                        foregroundColor: mutedText,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        minimumSize: Size.zero,
                                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        textStyle: const TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    TextButton.icon(
                                      onPressed: isBusy
                                          ? null
                                          : () => _handleDelete(address),
                                      icon: const Icon(Iconsax.trash, size: 15),
                                      label: const Text('Delete'),
                                      style: TextButton.styleFrom(
                                        foregroundColor: const Color(0xFFDC2626),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        minimumSize: Size.zero,
                                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                        textStyle: const TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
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
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton.icon(
                      onPressed: _openAddLocation,
                      icon: const Icon(Iconsax.add, size: 18),
                      label: const Text(
                        'Add New Location',
                        style: TextStyle(
                          fontFamily: 'Outfit',
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accentFill,
                        foregroundColor: accentInk,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
