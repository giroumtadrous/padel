import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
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
    final names = _venueFilter == null ? _venueNames : {_venueFilter!: _venueNames[_venueFilter!] ?? ''};
    final ledgers = VenueLedger.build(
      venueNames: names,
      bookings: _bookings,
      payouts: _payouts,
      period: _period,
      now: now,
    );
    double sum(double Function(VenueLedger) f) => ledgers.fold(0.0, (s, l) => s + f(l));

    final balance = sum((l) => l.balance);
    final upcoming = sum((l) => l.upcoming);
    final games = sum((l) => l.games.toDouble()).round();
    final hours = sum((l) => l.hours);
    final pending = ledgers.fold(0, (s, l) => s + l.pendingReviews);
    final payouts = [for (final l in ledgers) ...l.payouts]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final gameList = [for (final l in ledgers) ...l.periodBookings]..sort((a, b) => b.startTime.compareTo(a.startTime));
    final last = payouts.isEmpty ? null : payouts.first;
    final admin = widget.showAdminActions;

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

          // 1. The one number that matters.
          BalanceHeroCard(
            label: admin ? 'Malaaby owes this venue' : 'Malaaby owes you',
            amount: balance,
            details: [
              last != null
                  ? 'Last payment: ${egp(last.amount)} on ${DateFormat('d MMM').format(last.createdAt)}'
                  : 'No payments yet',
              if (upcoming > 0) '${egp(upcoming)} more after upcoming games are played',
            ],
            action: admin && ledgers.length == 1
                ? ElevatedButton.icon(
                    onPressed: () => _recordPayout(ledgers.single),
                    icon: const Icon(Icons.payments_rounded, size: 18),
                    label: const Text('Record a payment to this venue'),
                  )
                : null,
          ),
          if (pending > 0) ...[
            const SizedBox(height: 10),
            InfoNote(
              '$pending new booking${pending == 1 ? ' is' : 's are'} waiting for Malaaby to confirm '
              'the player\'s payment. ${pending == 1 ? 'It counts' : 'They count'} once confirmed.',
            ),
          ],

          // 2. A few plain numbers for the chosen period.
          FinanceSectionTitle(_period.label),
          PeriodChips(selected: _period, onChanged: (p) => setState(() => _period = p)),
          const SizedBox(height: 12),
          _SimpleSummary(rows: [
            ('Games played', '$games${hours > 0 ? ' · ${NumberFormat('0.#').format(hours)} h' : ''}', Icons.sports_tennis_rounded),
            ('Paid in the app — Malaaby sends you', egp(sum((l) => l.onlineForVenue)), Icons.phone_iphone_rounded),
            ('Paid to you in cash', egp(sum((l) => l.cashAtVenue)), Icons.payments_outlined),
            if (admin) ('Malaaby booking fees', egp(sum((l) => l.appFees)), Icons.account_balance_rounded),
          ]),
          const SizedBox(height: 8),
          const Text(
            'For every game, the player pays half in the app (Malaaby sends it to you) '
            'and half to you in cash.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),

          // 3. History.
          FinanceSectionTitle(admin ? 'Payments sent' : 'Payments from Malaaby'),
          if (payouts.isEmpty)
            const Text('None yet.', style: TextStyle(color: AppColors.textSecondary))
          else
            for (final p in payouts) PayoutTile(p, showVenue: _venueNames.length > 1),
          FinanceSectionTitle('Games · ${_period.label.toLowerCase()}'),
          if (gameList.isEmpty)
            const Text('No paid games in this period.', style: TextStyle(color: AppColors.textSecondary))
          else
            for (final b in gameList) GameEarningTile(b, now: now, showFee: admin),
        ],
      ),
    );
  }
}

/// A short list of label → value rows in one card (easier to read than tiles).
class _SimpleSummary extends StatelessWidget {
  final List<(String, String, IconData)> rows;
  const _SimpleSummary({required this.rows});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Icon(rows[i].$3, size: 20, color: AppColors.navy),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(rows[i].$1, style: const TextStyle(fontSize: 14, color: AppColors.textPrimary)),
                  ),
                  Text(rows[i].$2, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
