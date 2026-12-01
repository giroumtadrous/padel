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
  Map<String, PayoutInfo> _payoutInfo = {};
  List<PayoutRequest> _requests = [];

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
        _service.payoutInfo(),
        _service.payoutRequests(),
      ]);
      if (!mounted) return;
      setState(() {
        _venueNames = results[0] as Map<String, String>;
        _bookings = results[1] as List<BookingModel>;
        _payouts = results[2] as List<PayoutModel>;
        _payoutInfo = results[3] as Map<String, PayoutInfo>;
        _requests = results[4] as List<PayoutRequest>;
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

  List<PayoutRequest> _openRequestsFor(String venueId) =>
      _requests.where((r) => r.venueId == venueId && r.isPending).toList();

  Future<void> _editPayoutInfo(VenueLedger ledger) async {
    final info = await showPayoutInfoDialog(
      context,
      venueName: ledger.venueName,
      current: _payoutInfo[ledger.venueId],
    );
    if (info == null || !mounted) return;
    try {
      await _service.savePayoutInfo(ledger.venueId, info);
      if (!mounted) return;
      setState(() => _payoutInfo = {..._payoutInfo, ledger.venueId: info});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved how to pay ${ledger.venueName}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e)), backgroundColor: AppColors.error),
      );
    }
  }

  Future<void> _recordPayout(VenueLedger ledger) async {
    final input = await showRecordPayoutDialog(
      context,
      venueName: ledger.venueName,
      suggestedAmount: ledger.balance,
      payoutInfo: _payoutInfo[ledger.venueId],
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
        settlesRequestIds: [for (final r in _openRequestsFor(ledger.venueId)) r.id],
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
    final toPay = ledgers.where((l) => l.balance > 0.5).toList();
    final openRequests = _requests.where((r) => r.isPending).toList();
    final recentPayouts = [..._payouts]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: _load,
      child: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          // 1. To do — only what needs action.
          const FinanceSectionTitle('To do'),
          if (totals.pendingReviews > 0)
            _TodoCard(
              icon: Icons.fact_check_rounded,
              color: AppColors.primary,
              title: 'Review ${totals.pendingReviews} payment${totals.pendingReviews == 1 ? '' : 's'}',
              subtitle: 'Players are waiting for their booking to be confirmed',
              onTap: () => context.go('/payments'),
            ),
          if (openRequests.isNotEmpty)
            _TodoCard(
              icon: Icons.front_hand_rounded,
              color: AppColors.warning,
              title: '${openRequests.length} venue${openRequests.length == 1 ? ' asks' : 's ask'} to be paid',
              subtitle: openRequests.map((r) => '${r.venueName} · ${egp(r.amount)}').join('\n'),
            ),
          if (toPay.isNotEmpty)
            _TodoCard(
              icon: Icons.payments_rounded,
              color: AppColors.navy,
              title: 'Pay ${toPay.length} venue${toPay.length == 1 ? '' : 's'} · ${egp(totals.owedToVenues)}',
              subtitle: 'Send the money, then tap "Pay" below to record it',
            ),
          if (totals.pendingReviews == 0 && toPay.isEmpty && openRequests.isEmpty)
            const _TodoCard(
              icon: Icons.check_circle_rounded,
              color: AppColors.success,
              title: 'All done',
              subtitle: 'No payments to review and every venue is paid',
            ),

          // 2. How the app is doing, in two numbers.
          FinanceSectionTitle(_period.label),
          PeriodChips(selected: _period, onChanged: (p) => setState(() => _period = p)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _BigNumber(label: 'Malaaby earned', value: egp(totals.appFees), hint: 'fees minus discounts')),
              const SizedBox(width: 10),
              Expanded(child: _BigNumber(label: 'Games played', value: '${totals.games}', hint: 'paid bookings')),
            ],
          ),

          // 3. Each venue: what you owe and a Pay button.
          const FinanceSectionTitle('Venues'),
          if (ledgers.isEmpty)
            const Text('No venues yet.', style: TextStyle(color: AppColors.textSecondary))
          else
            for (final l in ledgers)
              _VenueRow(
                ledger: l,
                payoutInfo: _payoutInfo[l.venueId],
                requested: _openRequestsFor(l.venueId).fold(0.0, (s, r) => s + r.amount),
                onEditInfo: () => _editPayoutInfo(l),
                onPay: () => _recordPayout(l),
                onOpen: () => context.push('/admin/finance/venue/${l.venueId}'),
              ),

          // 4. History.
          const FinanceSectionTitle('Payments you sent'),
          if (recentPayouts.isEmpty)
            const Text('None yet.', style: TextStyle(color: AppColors.textSecondary))
          else
            for (final p in recentPayouts.take(10)) PayoutTile(p, showVenue: true),
        ],
      ),
    );
  }
}

class _TodoCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  const _TodoCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: color,
                  child: Icon(icon, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                      const SizedBox(height: 2),
                      Text(subtitle, style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                    ],
                  ),
                ),
                if (onTap != null) Icon(Icons.chevron_right_rounded, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BigNumber extends StatelessWidget {
  final String label;
  final String value;
  final String hint;
  const _BigNumber({required this.label, required this.value, required this.hint});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textSecondary)),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
          ),
          Text(hint, style: const TextStyle(fontSize: 11.5, color: AppColors.textHint)),
        ],
      ),
    );
  }
}

class _VenueRow extends StatelessWidget {
  final VenueLedger ledger;
  final PayoutInfo? payoutInfo;
  final double requested; // open payout requests from the owner
  final VoidCallback onEditInfo;
  final VoidCallback onPay;
  final VoidCallback onOpen;

  const _VenueRow({
    required this.ledger,
    required this.payoutInfo,
    required this.requested,
    required this.onEditInfo,
    required this.onPay,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final owes = ledger.balance > 0.5;
    final ahead = ledger.balance < -0.5;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onOpen,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(ledger.venueName,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                      const SizedBox(height: 2),
                      Text(
                        owes
                            ? 'You owe ${egp(ledger.balance)}'
                            : ahead
                                ? 'Paid ${egp(-ledger.balance)} ahead'
                                : 'Paid up ✓',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: owes ? AppColors.primary : AppColors.success,
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (requested > 0)
                        Container(
                          margin: const EdgeInsets.only(bottom: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.warning.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text('Asked for ${egp(requested)}',
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                        ),
                      GestureDetector(
                        onTap: onEditInfo,
                        child: Text(
                          payoutInfo == null || payoutInfo!.isEmpty
                              ? '+ Add how to pay them'
                              : payoutInfo!.summary,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: payoutInfo == null || payoutInfo!.isEmpty ? AppColors.secondary : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (owes)
                  ElevatedButton(
                    onPressed: onPay,
                    style: ElevatedButton.styleFrom(minimumSize: const Size(72, 40), padding: const EdgeInsets.symmetric(horizontal: 16)),
                    child: const Text('Pay'),
                  ),
                const Icon(Icons.chevron_right_rounded, color: AppColors.textHint),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
