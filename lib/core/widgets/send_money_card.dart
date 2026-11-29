import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/core/constants/app_constants.dart';

/// "Send EGP X to 01283567813" with a copy button — shown wherever a player
/// pays by InstaPay or mobile wallet.
class SendMoneyCard extends StatelessWidget {
  final double amount;
  final String method; // AppConstants.paymentInstaPay / paymentVodafone

  const SendMoneyCard({super.key, required this.amount, required this.method});

  @override
  Widget build(BuildContext context) {
    const number = AppConstants.paymentReceiverNumber;
    final via = method == AppConstants.paymentInstaPay
        ? 'InstaPay'
        : 'your mobile wallet (Vodafone Cash, Orange, Etisalat, WE Pay)';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: AppColors.navyGradient,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Send EGP ${amount.toStringAsFixed(0)} to',
            style: const TextStyle(color: AppColors.textBlueGrey, fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    number,
                    style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: 1.5),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: () {
                  Clipboard.setData(const ClipboardData(text: number));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Number copied'), duration: Duration(seconds: 2)),
                  );
                },
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppColors.navy,
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'using $via, then upload a screenshot of the transfer below.',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12.5, height: 1.35),
          ),
        ],
      ),
    );
  }
}
