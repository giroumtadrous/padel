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
import 'package:intl/intl.dart';

/// Earnings dashboard for venue owners: what Malaaby owes them, what their
/// courts made, payouts received and every game behind the numbers.
///
/// Admins reuse it for a single venue ([showAdminActions]) to record payouts.
class OwnerEarningsView extends StatefulWidget {
  final List<String> venueIds;
  final bool showAdminActions;

  /// Injectable for tests/previews; defaults to Firestore.
  final FinanceService? service;

  const OwnerEarningsView({
    super.key,
    required this.venueIds,
    this.showAdminActions = false,
    this.service,
  });

  @override
  State<OwnerEarningsView> createState() => _OwnerEarningsViewState();
}

class _OwnerEarningsViewState extends State<OwnerEarningsView> {
  late final FinanceService _service = widget.service ?? FinanceService();
  FinancePeriod _period = FinancePeriod.thisMonth;
  String? _venueFilter; // null = all venues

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
      _loading = _bookings.isEmpty;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _service.venueNames(widget.venueIds),
        _service.bookings(widget.venueIds),
        _service.payouts(widget.venueIds),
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
    if (_venueNames.isEmpty) {
      return const AppEmptyView(
        title: 'No venue assigned',
        subtitle: 'Contact Malaaby to get your venue linked to your account.',
        icon: Icons.store_outlined,
      );
    }

    final now = DateTime.now();
    final names = _venueFilter == null
        ? _venueNames
        : {_venueFilter!: _venueNames[_venueFilter!] ?? ''};
    final ledgers = VenueLedger.build(
      venueNames: names,
      bookings: _bookings,
      payouts: _payouts,
      period: _period,
      now: now,
    );

    final balance = ledgers.fold(0.0, (s, l) => s + l.balance);
    final upcoming = ledgers.fold(0.0, (s, l) => s + l.upcoming);
    final payouts = [for (final l in ledgers) ...l.payouts]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final games = [for (final l in ledgers) ...l.periodBookings]..sort((a, b) => b.startTime.compareTo(a.startTime));
    final pending = ledgers.fold(0, (s, l) => s + l.pendingReviews);
    double sum(double Function(VenueLedger) f) => ledgers.fold(0.0, (s, l) => s + f(l));

    final last = payouts.isEmpty ? null : payouts.first;
    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: _load,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          if (_venueNames.length > 1) ...[
            DropdownButtonFormField<String?>(
              initialValue: _venueFilter,
              decoration: const InputDecoration(labelText: 'Venue'),
              items: [
                const DropdownMenuItem(value: null, child: Text('All my venues')),
                for (final e in _venueNames.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _venueFilter = v),
            ),
            const SizedBox(height: 14),
          ],
          BalanceHeroCard(
            label: widget.showAdminActions ? 'Malaaby owes this venue' : 'Malaaby owes you',
            amount: balance,
            details: [
              if (upcoming > 0) '+ ${egp(upcoming)} more after upcoming games are played',
              if (last != null)
                'Last payout ${egp(last.amount)} on ${DateFormat('d MMM').format(last.createdAt)}'
              else
                'No payouts yet',
            ],
            action: widget.showAdminActions && ledgers.length == 1
                ? ElevatedButton.icon(
                    onPressed: () => _recordPayout(ledgers.single),
                    icon: const Icon(Icons.payments_rounded, size: 18),
                    label: const Text('Record payout'),
                  )
                : null,
          ),
          if (pending > 0) ...[
            const SizedBox(height: 12),
            _PendingReviewCard(
              count: pending,
              onReview: () async {
                final venueId = ledgers.firstWhere((l) => l.pendingReviews > 0).venueId;
                await context.push('/admin/payments?venueId=$venueId');
                _load();
              },
            ),
          ],
          const SizedBox(height: 18),
          PeriodChips(selected: _period, onChanged: (p) => setState(() => _period = p)),
          const SizedBox(height: 12),
          StatGrid([
            StatTileData('Games', '${sum((l) => l.games.toDouble()).round()}', Icons.sports_tennis_rounded, AppColors.secondary,
                hint: '${NumberFormat('0.#').format(sum((l) => l.hours))} hours booked'),
            StatTileData('Court revenue', egp(sum((l) => l.courtRevenue)), Icons.trending_up_rounded, AppColors.navy),
            StatTileData('Paid online', egp(sum((l) => l.onlineForVenue)), Icons.phone_iphone_rounded, AppColors.primary,
                hint: 'Malaaby sends this to you'),
            StatTileData('Cash at venue', egp(sum((l) => l.cashAtVenue)), Icons.payments_outlined, AppColors.success,
                hint: 'You collect this yourself'),
            if (widget.showAdminActions)
              StatTileData('Malaaby fees', egp(sum((l) => l.appFees)), Icons.account_balance_rounded, AppColors.gold),
            StatTileData('Paid out', egp(sum((l) => l.payoutsInPeriod)), Icons.call_received_rounded, AppColors.success),
          ]),
          const SizedBox(height: 12),
          const InfoNote(
            'Players pay half the court price in the app — Malaaby sends that half to you. '
            'They pay the other half to you in cash at the venue. Only paid, non-cancelled '
            'games count, and each one becomes due once it has been played.',
          ),
          FinanceSectionTitle('Payouts', trailing: Text('${payouts.length}', style: const TextStyle(color: AppColors.textSecondary))),
          if (payouts.isEmpty)
            const Text('No payouts yet.', style: TextStyle(color: AppColors.textSecondary))
          else
            for (final p in payouts) PayoutTile(p, showVenue: _venueNames.length > 1),
          FinanceSectionTitle('Games · ${_period.label.toLowerCase()}',
              trailing: Text('${games.length}', style: const TextStyle(color: AppColors.textSecondary))),
          if (games.isEmpty)
            const Text('No paid games in this period.', style: TextStyle(color: AppColors.textSecondary))
          else
            for (final b in games) GameEarningTile(b, now: now, showFee: widget.showAdminActions),
        ],
      ),
    );
  }
}

class _PendingReviewCard extends StatelessWidget {
  final int count;
  final VoidCallback onReview;
  const _PendingReviewCard({required this.count, required this.onReview});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.warning.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onReview,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          child: Row(
            children: [
              const Icon(Icons.fact_check_rounded, color: AppColors.textPrimary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '$count deposit${count == 1 ? '' : 's'} waiting for your review. '
                  'They count once approved.',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                ),
              ),
              TextButton(onPressed: onReview, child: const Text('Review')),
            ],
          ),
        ),
      ),
    );
  }
}
