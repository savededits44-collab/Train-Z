import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import '../../../../services/flexible_booking_service.dart';
import '../../../../shared/models/flexible_booking_models.dart';
import '../../../../widgets/app_widgets.dart';
import '../../../../widgets/apple_motion.dart';
import 'client_flexible_booking_status_screen.dart';

/// Shows matching trainers free on ALL selected dates/slots, plus
/// a prominent "Match me quickly" option that notifies the top 3–5 trainers at once.
class ClientMatchingTrainersScreen extends StatefulWidget {
  final String goal;
  final String? gymId;
  final String gymName;
  final String? gymArea;
  final String gymAddress;
  final double? gymLat;
  final double? gymLng;
  final List<FlexibleDateSlot> dates;
  final int minBudget;
  final int maxBudget;
  final String? notes;

  const ClientMatchingTrainersScreen({
    super.key,
    required this.goal,
    this.gymId,
    required this.gymName,
    this.gymArea,
    required this.gymAddress,
    this.gymLat,
    this.gymLng,
    required this.dates,
    required this.minBudget,
    required this.maxBudget,
    this.notes,
  });

  @override
  State<ClientMatchingTrainersScreen> createState() =>
      _ClientMatchingTrainersScreenState();
}

class _ClientMatchingTrainersScreenState
    extends State<ClientMatchingTrainersScreen> {
  final _service = FlexibleBookingService.instance;
  List<MatchedTrainerModel> _trainers = const [];
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadMatches();
  }

  Future<void> _loadMatches() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await _service.searchMatchingTrainers(
        goal: widget.goal,
        dates: widget.dates,
        minBudget: widget.minBudget,
        maxBudget: widget.maxBudget,
        gymLat: widget.gymLat,
        gymLng: widget.gymLng,
      );
      if (!mounted) return;
      setState(() {
        _trainers = results;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load matching trainers. Please try again.';
        _loading = false;
      });
    }
  }

  Future<void> _sendRequest({
    required String mode,
    String? trainerId,
    List<String>? trainerIds,
  }) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      final res = await _service.createBookingRequest(
        mode: mode,
        trainerId: trainerId,
        trainerIds: trainerIds,
        goal: widget.goal,
        gymId: widget.gymId,
        gymName: widget.gymName,
        gymArea: widget.gymArea,
        gymAddress: widget.gymAddress,
        gymLat: widget.gymLat,
        gymLng: widget.gymLng,
        dates: widget.dates,
        minBudget: widget.minBudget,
        maxBudget: widget.maxBudget,
        notes: widget.notes,
      );
      if (!mounted) return;
      final bookingId = res['bookingId']?.toString() ?? '';
      HapticFeedback.mediumImpact();
      Navigator.pushReplacement(
        context,
        appleRoute(ClientFlexibleBookingStatusScreen(bookingId: bookingId)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.toString().replaceFirst('Exception: ', ''),
            style: const TextStyle(fontFamily: 'Outfit'),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _openDetailSheet(MatchedTrainerModel t) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: kBorder,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: kDark,
                      backgroundImage:
                          (t.photoUrl != null && t.photoUrl!.isNotEmpty)
                              ? NetworkImage(t.photoUrl!)
                              : null,
                      child: (t.photoUrl == null || t.photoUrl!.isEmpty)
                          ? Text(
                              t.displayName.isNotEmpty
                                  ? t.displayName[0].toUpperCase()
                                  : 'T',
                              style: const TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                                color: kLime,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.displayName,
                            style: const TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              color: kDark,
                            ),
                          ),
                          Text(
                            '${t.primarySpecialty} · ${t.experienceText}',
                            style: const TextStyle(
                              fontFamily: 'Outfit',
                              fontSize: 12.5,
                              color: kGrey,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Row(
                      children: [
                        const Icon(Icons.star_rounded,
                            size: 18, color: Color(0xFFF59E0B)),
                        const SizedBox(width: 3),
                        Text(
                          t.ratingAvg.toStringAsFixed(1),
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: kDark,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFBBF7D0)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.verified_rounded,
                          size: 18, color: Color(0xFF16A34A)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Available on all ${widget.dates.length} selected date(s) at ${widget.gymName}.',
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF15803D),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (t.bio != null && t.bio!.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    t.bio!,
                    style: const TextStyle(
                      fontFamily: 'Outfit',
                      fontSize: 13,
                      color: Color(0xFF555555),
                      height: 1.45,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '₹${t.pricePerSession} × ${t.sessionsCount} sessions',
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 13,
                        color: kGrey,
                      ),
                    ),
                    Text(
                      '₹${t.totalPrice}',
                      style: const TextStyle(
                        fontFamily: 'Outfit',
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: kDark,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                AppPrimaryButton(
                  label: 'Request ${t.displayName.split(' ').first}',
                  loading: _submitting,
                  onTap: () {
                    Navigator.pop(ctx);
                    _sendRequest(mode: 'DIRECT', trainerId: t.trainerId);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final quickCount = _trainers.length.clamp(0, 5);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Iconsax.arrow_left, color: kDark),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text(
          'Matching Trainers',
          style: TextStyle(
            fontFamily: 'Outfit',
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: kDark,
          ),
        ),
        centerTitle: true,
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: kDark, strokeWidth: 2),
            )
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.error_outline,
                            size: 40, color: Color(0xFFEF4444)),
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontFamily: 'Outfit', fontSize: 14, color: kDark),
                        ),
                        const SizedBox(height: 16),
                        AppPrimaryButton(label: 'Retry', onTap: _loadMatches),
                      ],
                    ),
                  ),
                )
              : _trainers.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Iconsax.user_search,
                                size: 42, color: kGrey),
                            const SizedBox(height: 14),
                            const Text(
                              'No trainers free on all selected dates',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: kDark,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Try adjusting your time slots, dates, or budget range.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'Outfit',
                                fontSize: 13,
                                color: kGrey,
                              ),
                            ),
                            const SizedBox(height: 18),
                            AppPrimaryButton(
                              label: 'Edit Search',
                              onTap: () => Navigator.of(context).maybePop(),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      children: [
                        // Quick-match hero card
                        ApplePressScale(
                          child: Container(
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: kDark,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: kLime.withValues(alpha: 0.2),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Text(
                                        'FASTEST',
                                        style: TextStyle(
                                          fontFamily: 'Outfit',
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: kLime,
                                          letterSpacing: 0.8,
                                        ),
                                      ),
                                    ),
                                    const Spacer(),
                                    Text(
                                      'Top $quickCount trainers',
                                      style: const TextStyle(
                                        fontFamily: 'Outfit',
                                        fontSize: 12,
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                const Text(
                                  'Match me quickly',
                                  style: TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 19,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Send your request to the top $quickCount available trainers at once. First to accept locks the booking.',
                                  style: const TextStyle(
                                    fontFamily: 'Outfit',
                                    fontSize: 12.5,
                                    color: Colors.white70,
                                    height: 1.4,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                SizedBox(
                                  width: double.infinity,
                                  height: 44,
                                  child: ElevatedButton(
                                    onPressed: _submitting
                                        ? null
                                        : () => _sendRequest(
                                              mode: 'QUICK_MATCH',
                                              trainerIds: _trainers
                                                  .take(5)
                                                  .map((e) => e.trainerId)
                                                  .toList(),
                                            ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: kLime,
                                      foregroundColor: kDark,
                                      elevation: 0,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    child: _submitting
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2, color: kDark),
                                          )
                                        : const Text(
                                            'Send Quick-Match Request',
                                            style: TextStyle(
                                              fontFamily: 'Outfit',
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              color: kDark,
                                            ),
                                          ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(height: 22),
                        Text(
                          '${_trainers.length} TRAINER${_trainers.length == 1 ? '' : 'S'} AVAILABLE AT ${widget.gymName.toUpperCase()}',
                          style: const TextStyle(
                            fontFamily: 'Outfit',
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.7,
                            color: kGrey,
                          ),
                        ),
                        const SizedBox(height: 12),

                        ...List.generate(_trainers.length, (i) {
                          final t = _trainers[i];
                          return AppleEntrance(
                            index: i,
                            child: ApplePressScale(
                              child: Container(
                                margin: const EdgeInsets.only(bottom: 12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(color: const Color(0xFFECECEC)),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.03),
                                      blurRadius: 12,
                                      offset: const Offset(0, 5),
                                    ),
                                  ],
                                ),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(18),
                                  onTap: () => _openDetailSheet(t),
                                  child: Padding(
                                    padding: const EdgeInsets.all(16),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            CircleAvatar(
                                              radius: 25,
                                              backgroundColor: kDark,
                                              backgroundImage: (t.photoUrl != null &&
                                                      t.photoUrl!.isNotEmpty)
                                                  ? NetworkImage(t.photoUrl!)
                                                  : null,
                                              child: (t.photoUrl == null ||
                                                      t.photoUrl!.isEmpty)
                                                  ? Text(
                                                      t.displayName.isNotEmpty
                                                          ? t.displayName[0]
                                                              .toUpperCase()
                                                          : 'T',
                                                      style: const TextStyle(
                                                        fontFamily: 'Outfit',
                                                        fontSize: 18,
                                                        fontWeight: FontWeight.w600,
                                                        color: kLime,
                                                      ),
                                                    )
                                                  : null,
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Expanded(
                                                        child: Text(
                                                          t.displayName,
                                                          maxLines: 1,
                                                          overflow:
                                                              TextOverflow.ellipsis,
                                                          style: const TextStyle(
                                                            fontFamily: 'Outfit',
                                                            fontSize: 15.5,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                            color: kDark,
                                                          ),
                                                        ),
                                                      ),
                                                      const Icon(
                                                        Icons.star_rounded,
                                                        size: 15,
                                                        color: Color(0xFFF59E0B),
                                                      ),
                                                      const SizedBox(width: 2),
                                                      Text(
                                                        t.ratingAvg
                                                            .toStringAsFixed(1),
                                                        style: const TextStyle(
                                                          fontFamily: 'Outfit',
                                                          fontSize: 12.5,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: kDark,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    '${t.primarySpecialty} · ${t.experienceText}${t.distanceKm != null ? ' · ${t.distanceKm} km away' : ''}',
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontFamily: 'Outfit',
                                                      fontSize: 12,
                                                      color: kGrey,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                        const Padding(
                                          padding: EdgeInsets.symmetric(vertical: 12),
                                          child: Divider(
                                            height: 1,
                                            color: Color(0xFFF3F4F6),
                                          ),
                                        ),
                                        Row(
                                          children: [
                                            Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  '₹${t.pricePerSession} / session',
                                                  style: const TextStyle(
                                                    fontFamily: 'Outfit',
                                                    fontSize: 11.5,
                                                    color: kGrey,
                                                  ),
                                                ),
                                                Text(
                                                  'Total ₹${t.totalPrice}',
                                                  style: const TextStyle(
                                                    fontFamily: 'Outfit',
                                                    fontSize: 15.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: kDark,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const Spacer(),
                                            SizedBox(
                                              height: 36,
                                              child: ElevatedButton(
                                                onPressed: _submitting
                                                    ? null
                                                    : () => _sendRequest(
                                                          mode: 'DIRECT',
                                                          trainerId: t.trainerId,
                                                        ),
                                                style: ElevatedButton.styleFrom(
                                                  backgroundColor: kLime,
                                                  foregroundColor: kDark,
                                                  elevation: 0,
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                          horizontal: 14),
                                                  shape: RoundedRectangleBorder(
                                                    borderRadius:
                                                        BorderRadius.circular(10),
                                                  ),
                                                ),
                                                child: const Text(
                                                  'Request trainer',
                                                  style: TextStyle(
                                                    fontFamily: 'Outfit',
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w700,
                                                    color: kDark,
                                                  ),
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
                          );
                        }),
                      ],
                    ),
    );
  }
}
