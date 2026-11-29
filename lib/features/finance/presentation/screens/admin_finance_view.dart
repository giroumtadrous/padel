import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/core/errors/friendly_error.dart';
import 'package:padel/core/widgets/app_error_view.dart';
import 'package:padel/core/widgets/app_loading.dart';
import 'package:padel/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:padel/features/auth/presentation/bloc/auth_state.dart';
import 'package:padel/features/booking/data/models/booking_model.dart';
import 'package:padel/features/finance/data/models/payout_model.dart';
import 'package:padel/features/finance/data/services/finance_service.dart';
import 'package:padel/features/finance/domain/venue_ledger.dart';
import 'package:padel/features/finance/presentation/widgets/finance_widgets.dart';

/// Malaaby's own finance dashboard: what the app earned, what it owes each
/// venue, and recording the payouts.
class AdminFinanceView extends StatefulWidget {
  /// Injectable for tests/previews; defaults to Firestore.
  final FinanceService? service;
  const AdminFinanceView({super.key, this.service});

  @override
  State<AdminFinanceView> createState() => _AdminFinanceViewState();
}

class _AdminFinanceViewState extends State<AdminFinanceView> {
  late final FinanceService _service = widget.service ?? FinanceService();
  FinancePeriod _period = FinancePeriod.thisMonth;

  bool _loading = true;
  String? _error;
  Map<String, String> _venueNames = {};
  List<BookingModel> _bookings = [];
  List<PayoutModel> _payouts = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _venueNames.isEmpty;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _service.venueNames(),
        _service.bookings(),
        _service.payouts(),
      ]);
      if (!mounted) return;
      setState(() {
        _venueNames = results[0] as Map<String, String>;
        _bookings = results[1] as List<BookingModel>;
        _payouts = results[2] as List<PayoutModel>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || isSignedOutError(e)) return;
      setState(() {
        _error = friendlyError(e);
        _loading = false;
      });
    }
  }

  Future<void> _recordPayout(VenueLedger ledger) async {
    final input = await showRecordPayoutDialog(
      context,
      venueName: ledger.venueName,
      suggestedAmount: ledger.balance,
    );
    if (input == null || !mounted) return;
    final auth = context.read<AuthBloc>().state;
    if (auth is! AuthAuthenticated) return;
    try {
      await _service.recordPayout(
        venueId: ledger.venueId,
        venueName: ledger.venueName,
        amount: input.amount,
        method: input.method,
        note: input.note,
        adminUid: auth.user.uid,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Recorded ${egp(input.amount)} to ${ledger.venueName}')),
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e)), backgroundColor: AppColors.error),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const AppLoadingSpinner();
    if (_error != null) return AppErrorView(message: _error!, onRetry: _load);

    final now = DateTime.now();
    final ledgers = VenueLedger.build(
      venueNames: _venueNames,
      bookings: _bookings,
      payouts: _payouts,
      period: _period,
      now: now,
    );
    final totals = FinanceTotals.of(ledgers);
    final owing = ledgers.where((l) => l.balance > 0.5).length;
    final recentPayouts = [..._payouts]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: _load,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          BalanceHeroCard(
            label: 'You owe venues',
            amount: totals.owedToVenues,
            details: [
              owing == 0
                  ? 'All venues are paid up 🎉'
                  : '$owing venue${owing == 1 ? '' : 's'} waiting for a payout',
              if (totals.upcoming > 0) '+ ${egp(totals.upcoming)} more after upcoming games are played',
            ],
          ),
          if (totals.pendingReviews > 0) ...[
            const SizedBox(height: 12),
            Material(
              color: AppColors.warning.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(14),
              child: ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                leading: const Icon(Icons.fact_check_rounded, color: AppColors.textPrimary),
                title: Text(
                  '${totals.pendingReviews} deposit${totals.pendingReviews == 1 ? '' : 's'} waiting for review',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                trailing: const Text('Review',
                    style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700)),
                onTap: () => context.go('/payments'),
              ),
            ),
          ],
          const SizedBox(height: 18),
          PeriodChips(selected: _period, onChanged: (p) => setState(() => _period = p)),
          const SizedBox(height: 12),
          StatGrid([
            StatTileData('Malaaby earnings', egp(totals.appFees), Icons.account_balance_rounded, AppColors.gold,
                hint: 'Booking fees you keep'),
            StatTileData('Collected in app', egp(totals.collectedOnline), Icons.phone_iphone_rounded, AppColors.primary,
                hint: 'Half prices + fees'),
            StatTileData('Owed to venues', egp(totals.onlineForVenues), Icons.store_rounded, AppColors.navy,
                hint: 'From games in this period'),
            StatTileData('Paid out', egp(totals.payoutsInPeriod), Icons.call_made_rounded, AppColors.success),
            StatTileData('Games', '${totals.games}', Icons.sports_tennis_rounded, AppColors.secondary),
            StatTileData('Deposits to review', '${totals.pendingReviews}', Icons.fact_check_rounded,
                totals.pendingReviews > 0 ? AppColors.warning : AppColors.textHint),
          ]),
          FinanceSectionTitle('Venues', trailing: Text('${ledgers.length}', style: const TextStyle(color: AppColors.textSecondary))),
          if (ledgers.isEmpty)
            const Text('No venues yet.', style: TextStyle(color: AppColors.textSecondary))
          else
            for (final l in ledgers)
              _VenueBalanceCard(
                ledger: l,
                period: _period,
                onPay: () => _recordPayout(l),
                onOpen: () => context.push('/admin/finance/venue/${l.venueId}'),
              ),
          FinanceSectionTitle('Recent payouts', trailing: Text('${recentPayouts.length}', style: const TextStyle(color: AppColors.textSecondary))),
          if (recentPayouts.isEmpty)
            const Text('No payouts recorded yet.', style: TextStyle(color: AppColors.textSecondary))
          else
            for (final p in recentPayouts.take(20)) PayoutTile(p, showVenue: true),
        ],
      ),
    );
  }
}

class _VenueBalanceCard extends StatelessWidget {
  final VenueLedger ledger;
  final FinancePeriod period;
  final VoidCallback onPay;
  final VoidCallback onOpen;

  const _VenueBalanceCard({
    required this.ledger,
    required this.period,
    required this.onPay,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final owes = ledger.balance > 0.5;
    final overpaid = ledger.balance < -0.5;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: owes ? AppColors.primary.withValues(alpha: 0.35) : AppColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      ledger.venueName,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                    ),
                  ),
                  Text(
                    egp(ledger.balance),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: owes ? AppColors.primary : (overpaid ? AppColors.warning : AppColors.success),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                owes ? 'To pay' : (overpaid ? 'Paid ahead (will be deducted)' : 'Paid up'),
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 8),
              Text(
                '${period.label}: ${ledger.games} game${ledger.games == 1 ? '' : 's'} · fees ${egp(ledger.appFees)}\n'
                'All time: earned ${egp(ledger.earned)} · paid ${egp(ledger.paidOut)}'
                '${ledger.pendingReviews > 0 ? ' · ${ledger.pendingReviews} to review' : ''}',
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.4),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: onOpen,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 40),
                        padding: EdgeInsets.zero,
                        foregroundColor: AppColors.navy,
                        side: const BorderSide(color: AppColors.divider),
                      ),
                      child: const Text('Details'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: onPay,
                      style: ElevatedButton.styleFrom(minimumSize: const Size(0, 40), padding: EdgeInsets.zero),
                      icon: const Icon(Icons.payments_rounded, size: 18),
                      label: const Text('Record payout'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
