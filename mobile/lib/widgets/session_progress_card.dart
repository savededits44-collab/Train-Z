import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:iconsax_flutter/iconsax_flutter.dart';
import 'app_widgets.dart';

/// Shared, real-time session completion tracker displayed to both
/// clients and trainers on confirmed bookings.
///
/// Only exposes `+ Mark Session Completed`, which asks for confirmation
/// before adding +1 completed session.
class SessionProgressCard extends StatelessWidget {
  final int completed;
  final int total;
  final bool isUpdating;
  final VoidCallback? onIncrement;

  const SessionProgressCard({
    super.key,
    required this.completed,
    required this.total,
    this.isUpdating = false,
    this.onIncrement,
  });

  Future<void> _confirmAndIncrement(
    BuildContext context, {
    required int nextSessionNumber,
    required int safeTotal,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Iconsax.tick_circle, color: Color(0xFF16A34A), size: 22),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Complete Session?',
                style: TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: kDark,
                ),
              ),
            ),
          ],
        ),
        content: Text(
          'Mark session $nextSessionNumber of $safeTotal as completed? This will add 1 completed session to your progress.',
          style: const TextStyle(
            fontFamily: 'Outfit',
            fontSize: 13.5,
            color: Color(0xFF4B5563),
            height: 1.45,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(
                fontFamily: 'Outfit',
                color: Color(0xFF6B7280),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: kDark,
              foregroundColor: kLime,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
            ),
            child: const Text(
              'Confirm',
              style: TextStyle(
                fontFamily: 'Outfit',
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true && onIncrement != null) {
      HapticFeedback.mediumImpact();
      onIncrement!();
    }
  }

  @override
  Widget build(BuildContext context) {
    final safeTotal = total <= 0 ? 1 : total;
    final safeCompleted = completed.clamp(0, safeTotal);
    final remaining = (safeTotal - safeCompleted).clamp(0, safeTotal);
    final progress = safeCompleted / safeTotal;
    final allDone = safeCompleted >= safeTotal;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF111318),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: allDone
              ? const Color(0xFF22C55E).withValues(alpha: 0.45)
              : Colors.white.withValues(alpha: 0.10),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Iconsax.chart_21, size: 17, color: kLime),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'SESSION PROGRESS',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white60,
                    letterSpacing: 1.1,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: allDone
                      ? const Color(0xFF22C55E).withValues(alpha: 0.18)
                      : kLime.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  allDone ? 'Completed' : '$remaining left',
                  style: TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: allDone ? const Color(0xFF4ADE80) : kLime,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '$safeCompleted',
                style: const TextStyle(
                  fontFamily: 'Outfit',
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  '/ $safeTotal sessions completed',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: Colors.white70,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 7,
              backgroundColor: Colors.white.withValues(alpha: 0.10),
              valueColor: AlwaysStoppedAnimation<Color>(
                allDone ? const Color(0xFF22C55E) : kLime,
              ),
            ),
          ),
          if (onIncrement != null) ...[
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 42,
              child: ElevatedButton.icon(
                onPressed: isUpdating || allDone
                    ? null
                    : () => _confirmAndIncrement(
                          context,
                          nextSessionNumber: safeCompleted + 1,
                          safeTotal: safeTotal,
                        ),
                icon: isUpdating
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: kDark,
                        ),
                      )
                    : Icon(
                        allDone ? Iconsax.tick_circle : Icons.add,
                        size: 18,
                      ),
                label: Text(
                  allDone ? 'All Sessions Done' : 'Mark Session Completed',
                  style: const TextStyle(
                    fontFamily: 'Outfit',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: allDone ? const Color(0xFF22C55E) : kLime,
                  foregroundColor: kDark,
                  disabledBackgroundColor: Colors.white.withValues(alpha: 0.12),
                  disabledForegroundColor: Colors.white54,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
