import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/core/constants/app_constants.dart';
import 'package:padel/features/booking/data/models/booking_model.dart';

final _dayFmt = DateFormat('EEE d MMM');
final _timeFmt = DateFormat('HH:mm');

String paymentMethodLabel(String method) {
  switch (method) {
    case AppConstants.paymentVodafone:
      return 'Mobile wallet';
    case AppConstants.paymentFawry:
      return 'Fawry';
    case AppConstants.paymentInstaPay:
      return 'InstaPay';
    case AppConstants.paymentWallet:
      return 'Wallet';
    case AppConstants.paymentCard:
      return 'Card';
    default:
      return method;
  }
}

/// "Game in 3 h" style label + whether it's urgent (game soon / passed).
(String, bool) gameUrgency(DateTime start, DateTime now) {
  final d = start.difference(now);
  if (d.isNegative) return ('Game already started', true);
  if (d.inMinutes < 60) return ('Game in ${d.inMinutes} min', true);
  if (d.inHours < 24) {
    final hours = (d.inMinutes / 60).round();
    return ('Game in $hours h', hours <= 6);
  }
  final days = (d.inHours / 24).round();
  return ('Game in $days day${days == 1 ? '' : 's'}', false);
}

/// One deposit waiting for review: who/where/when, how much, the transfer
/// screenshot, and Approve / Reject.
class PendingPaymentCard extends StatelessWidget {
  final BookingModel booking;
  final bool showVenue;
  final bool isActioning;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  const PendingPaymentCard({
    super.key,
    required this.booking,
    required this.isActioning,
    required this.onApprove,
    required this.onReject,
    this.showVenue = true,
  });

  @override
  Widget build(BuildContext context) {
    final (urgencyText, urgent) = gameUrgency(booking.startTime, DateTime.now());
    final hasProof = booking.paymentProofUrl != null && booking.paymentProofUrl!.isNotEmpty;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: urgent ? AppColors.primary.withValues(alpha: 0.5) : AppColors.border),
        boxShadow: [
          BoxShadow(color: AppColors.navy.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 3)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Urgency strip.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            color: urgent ? AppColors.primary.withValues(alpha: 0.1) : AppColors.cardElevated,
            child: Row(
              children: [
                Icon(Icons.schedule_rounded, size: 15, color: urgent ? AppColors.primary : AppColors.textSecondary),
                const SizedBox(width: 6),
                Text(
                  urgencyText,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: urgent ? AppColors.primary : AppColors.textSecondary,
                  ),
                ),
                const Spacer(),
                Text(
                  paymentMethodLabel(booking.paymentMethod),
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  showVenue ? '${booking.venueName} · ${booking.courtName}' : booking.courtName,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_dayFmt.format(booking.startTime)} · ${_timeFmt.format(booking.startTime)}–${_timeFmt.format(booking.endTime)}',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Should have received',
                              style: TextStyle(fontSize: 11.5, color: AppColors.textSecondary)),
                          Text(
                            'EGP ${booking.depositAmount.toStringAsFixed(0)}',
                            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.primary),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      'Cash at venue: EGP ${booking.cashDueAmount.toStringAsFixed(0)}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (hasProof)
                  GestureDetector(
                    onTap: () => _openProof(context, booking.paymentProofUrl!),
                    child: Stack(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.network(
                            booking.paymentProofUrl!,
                            height: 170,
                            width: double.infinity,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              height: 90,
                              alignment: Alignment.center,
                              color: AppColors.cardElevated,
                              child: const Text('Could not load the screenshot'),
                            ),
                          ),
                        ),
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.zoom_in_rounded, size: 14, color: Colors.white),
                                SizedBox(width: 4),
                                Text('Tap to zoom', style: TextStyle(fontSize: 11, color: Colors.white)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text('No screenshot was attached.', style: TextStyle(fontSize: 12.5)),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: isActioning ? null : () => _confirmReject(context),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.error,
                          side: const BorderSide(color: AppColors.error),
                          minimumSize: const Size(0, 46),
                        ),
                        icon: const Icon(Icons.close_rounded, size: 18),
                        label: const Text('Reject'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: isActioning ? null : onApprove,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.success,
                          minimumSize: const Size(0, 46),
                        ),
                        icon: isActioning
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.check_rounded, size: 18),
                        label: const Text('Approve'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmReject(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reject this payment?'),
        content: const Text(
          'The booking will be cancelled, the slot freed, and the player notified.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: const Text('Reject'),
          ),
        ],
      ),
    );
    if (ok == true) onReject();
  }

  void _openProof(BuildContext context, String url) {
    showDialog(
      context: context,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: InteractiveViewer(maxScale: 5, child: Image.network(url)),
      ),
    );
  }
}
