import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/features/booking/data/models/booking_model.dart';
import 'package:padel/features/finance/data/models/payout_model.dart';
import 'package:padel/features/finance/domain/venue_ledger.dart';

final _money = NumberFormat('#,##0', 'en');
final _gameFmt = DateFormat('EEE d MMM · HH:mm');
final _dayFmt = DateFormat('d MMM yyyy');

String egp(double v) => 'EGP ${_money.format(v.round())}';

class FinanceSectionTitle extends StatelessWidget {
  final String title;
  final Widget? trailing;
  const FinanceSectionTitle(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 10),
      child: Row(
        children: [
          Expanded(child: Text(title, style: Theme.of(context).textTheme.headlineMedium)),
          ?trailing,
        ],
      ),
    );
  }
}

class PeriodChips extends StatelessWidget {
  final FinancePeriod selected;
  final ValueChanged<FinancePeriod> onChanged;
  const PeriodChips({super.key, required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: FinancePeriod.values.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final p = FinancePeriod.values[i];
          final on = p == selected;
          return GestureDetector(
            onTap: () => onChanged(p),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? AppColors.navy : AppColors.card,
                borderRadius: BorderRadius.circular(19),
                border: Border.all(color: on ? AppColors.navy : AppColors.divider),
              ),
              child: Text(
                p.label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                  color: on ? Colors.white : AppColors.textPrimary,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Big navy card with the one number that matters most.
class BalanceHeroCard extends StatelessWidget {
  final String label;
  final double amount;
  final List<String> details;
  final Widget? action;

  const BalanceHeroCard({
    super.key,
    required this.label,
    required this.amount,
    this.details = const [],
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.navyGradient,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(color: AppColors.navy.withValues(alpha: 0.25), blurRadius: 18, offset: const Offset(0, 8)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: AppColors.textBlueGrey, fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              egp(amount),
              style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w800),
            ),
          ),
          for (final d in details) ...[
            const SizedBox(height: 4),
            Text(d, style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 12.5)),
          ],
          if (action != null) ...[const SizedBox(height: 14), action!],
        ],
      ),
    );
  }
}

class StatTileData {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final String? hint;
  const StatTileData(this.label, this.value, this.icon, this.color, {this.hint});
}

/// Two-column grid of small stat cards.
class StatGrid extends StatelessWidget {
  final List<StatTileData> tiles;
  const StatGrid(this.tiles, {super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final w = (c.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [for (final t in tiles) SizedBox(width: w, child: _StatTile(t))],
        );
      },
    );
  }
}

class _StatTile extends StatelessWidget {
  final StatTileData d;
  const _StatTile(this.d);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(color: d.color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
                child: Icon(d.icon, size: 16, color: d.color),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  d.label,
                  maxLines: 2,
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(d.value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
          ),
          if (d.hint != null) ...[
            const SizedBox(height: 2),
            Text(d.hint!, style: const TextStyle(fontSize: 11, color: AppColors.textHint)),
          ],
        ],
      ),
    );
  }
}

class InfoNote extends StatelessWidget {
  final String text;
  const InfoNote(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.secondary.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded, size: 18, color: AppColors.secondary),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5, color: AppColors.textPrimary, height: 1.35))),
        ],
      ),
    );
  }
}

class PayoutTile extends StatelessWidget {
  final PayoutModel payout;
  final bool showVenue;
  const PayoutTile(this.payout, {super.key, this.showVenue = false});

  @override
  Widget build(BuildContext context) {
    final subtitle = [
      _dayFmt.format(payout.createdAt),
      payout.method,
      if (payout.note.isNotEmpty) payout.note,
    ].join(' · ');
    return _RowCard(
      icon: Icons.payments_rounded,
      iconColor: AppColors.success,
      title: showVenue ? payout.venueName : 'Payout',
      subtitle: subtitle,
      trailing: egp(payout.amount),
      trailingColor: AppColors.success,
    );
  }
}

class GameEarningTile extends StatelessWidget {
  final BookingModel booking;
  final DateTime now;
  final bool showFee;
  const GameEarningTile(this.booking, {super.key, required this.now, this.showFee = false});

  @override
  Widget build(BuildContext context) {
    final played = isPlayed(booking, now);
    return _RowCard(
      icon: played ? Icons.check_circle_rounded : Icons.schedule_rounded,
      iconColor: played ? AppColors.success : AppColors.secondary,
      title: '${booking.courtName} · ${_gameFmt.format(booking.startTime)}',
      subtitle: 'Online ${egp(booking.venueShare)} · Cash ${egp(booking.cashDueAmount)}'
          '${showFee ? ' · Fee ${egp(booking.appFee)}' : ''}',
      trailing: egp(booking.totalPrice),
      trailingColor: AppColors.textPrimary,
      badge: played ? null : 'Upcoming',
    );
  }
}

class _RowCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final String trailing;
  final Color trailingColor;
  final String? badge;

  const _RowCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.trailingColor,
    this.badge,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Icon(icon, color: iconColor, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                      ),
                    ),
                    if (badge != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: AppColors.secondary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(badge!, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.secondary)),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(trailing, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: trailingColor)),
        ],
      ),
    );
  }
}

/// Asks for payout details. Returns null if cancelled.
Future<({double amount, String method, String note})?> showRecordPayoutDialog(
  BuildContext context, {
  required String venueName,
  required double suggestedAmount,
}) {
  final amountCtrl = TextEditingController(
    text: suggestedAmount > 0 ? suggestedAmount.round().toString() : '',
  );
  final noteCtrl = TextEditingController();
  var method = PayoutModel.methods.first;
  final formKey = GlobalKey<FormState>();

  return showDialog<({double amount, String method, String note})>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text('Pay $venueName'),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Currently owed: ${egp(suggestedAmount)}',
                  style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: amountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Amount sent (EGP)'),
                  validator: (v) {
                    final a = double.tryParse((v ?? '').trim());
                    if (a == null || a <= 0) return 'Enter an amount greater than 0';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration: const InputDecoration(labelText: 'Sent via'),
                  items: [for (final m in PayoutModel.methods) DropdownMenuItem(value: m, child: Text(m))],
                  onChanged: (m) => setState(() => method = m ?? method),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(labelText: 'Note (optional)', hintText: 'e.g. transfer reference'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.pop(ctx, (
                amount: double.parse(amountCtrl.text.trim()),
                method: method,
                note: noteCtrl.text,
              ));
            },
            child: const Text('Record payout'),
          ),
        ],
      ),
    ),
  );
}
