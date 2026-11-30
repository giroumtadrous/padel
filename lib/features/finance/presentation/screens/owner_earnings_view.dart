import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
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

final _dayFmt = DateFormat('d MMM');

/// Venue owner's money screen, kept deliberately short:
/// what Malaaby owes you · ask for it · where it's sent · what you received.
///
/// Malaaby admins reuse it for one venue ([showAdminActions]) to record
/// payments and edit the venue's payment details.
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
  String? _venueFilter; // null = all venues

  bool _loading = true;
  bool _busy = false;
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
        _service.venueNames(widget.venueIds),
        _service.bookings(widget.venueIds),
        _service.payouts(widget.venueIds),
        _service.payoutInfo(widget.venueIds),
        _service.payoutRequests(widget.venueIds),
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

  void _snack(String text, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: error ? AppColors.error : null),
    );
  }

  Future<void> _requestPayment(VenueLedger ledger) async {
    final auth = context.read<AuthBloc>().state;
    if (auth is! AuthAuthenticated) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Request payment?'),
        content: Text('Ask Malaaby to send you ${egp(ledger.balance)}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Request')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _service.requestPayout(
        venueId: ledger.venueId,
        venueName: ledger.venueName,
        amount: ledger.balance,
        uid: auth.user.uid,
        name: auth.user.displayName,
      );
      if (!mounted) return;
      _snack('Request sent — Malaaby will send your money soon.');
      await _load();
    } catch (e) {
      if (mounted) _snack(friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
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
        settlesRequestIds: [
          for (final r in _requests)
            if (r.venueId == ledger.venueId && r.isPending) r.id,
        ],
      );
      if (!mounted) return;
      _snack('Recorded ${egp(input.amount)} to ${ledger.venueName}');
      _load();
    } catch (e) {
      if (mounted) _snack(friendlyError(e), error: true);
    }
  }

  Future<void> _editPayoutInfo(VenueLedger ledger) async {
    final info = await showPayoutInfoDialog(context, venueName: ledger.venueName, current: _payoutInfo[ledger.venueId]);
    if (info == null || !mounted) return;
    try {
      await _service.savePayoutInfo(ledger.venueId, info);
      if (!mounted) return;
      setState(() => _payoutInfo = {..._payoutInfo, ledger.venueId: info});
    } catch (e) {
      if (mounted) _snack(friendlyError(e), error: true);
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

    final names = _venueFilter == null ? _venueNames : {_venueFilter!: _venueNames[_venueFilter!] ?? ''};
    final ledgers = VenueLedger.build(
      venueNames: names,
      bookings: _bookings,
      payouts: _payouts,
      period: FinancePeriod.allTime,
      now: DateTime.now(),
    );
    final single = ledgers.length == 1 ? ledgers.single : null;
    final balance = ledgers.fold(0.0, (s, l) => s + l.balance);
    final payouts = [for (final l in ledgers) ...l.payouts]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final openRequest = _requests.where((r) => r.isPending && names.containsKey(r.venueId)).firstOrNull;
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

          // 1. What Malaaby owes — and the one action.
          BalanceHeroCard(
            label: admin ? 'Malaaby owes this venue' : 'Malaaby owes you',
            amount: balance,
            details: [
              if (payouts.isNotEmpty) 'Last payment: ${egp(payouts.first.amount)} on ${_dayFmt.format(payouts.first.createdAt)}',
              if (openRequest != null)
                '${admin ? 'They asked' : 'You asked'} for ${egp(openRequest.amount)} on ${_dayFmt.format(openRequest.createdAt)}',
            ],
            action: _heroAction(single, openRequest, balance, admin),
          ),

          // 2. Where the money goes.
          if (single != null) ...[
            FinanceSectionTitle(admin ? 'How to pay them' : 'Malaaby sends your money to'),
            if (!admin && (_payoutInfo[single.venueId]?.isEmpty ?? true))
              const InfoNote('Malaaby hasn\'t saved your payment details yet. Contact Malaaby to add your InstaPay or wallet number.')
            else
              PayoutDestination(
                info: _payoutInfo[single.venueId],
                onEdit: admin ? () => _editPayoutInfo(single) : null,
              ),
          ],

          // 3. Money received.
          FinanceSectionTitle(admin ? 'Payments sent' : 'Payments you received'),
          if (payouts.isEmpty)
            const Text('None yet.', style: TextStyle(color: AppColors.textSecondary))
          else
            for (final p in payouts) PayoutTile(p, showVenue: _venueNames.length > 1),

          const SizedBox(height: 16),
          const Text(
            'Players pay half the court price in the app — Malaaby sends it to you. '
            'They pay you the other half in cash.',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget? _heroAction(VenueLedger? single, PayoutRequest? openRequest, double balance, bool admin) {
    if (single == null) {
      return const Text('Pick a venue above to request a payment.',
          style: TextStyle(color: Colors.white70, fontSize: 12.5));
    }
    if (admin) {
      return ElevatedButton.icon(
        onPressed: () => _recordPayout(single),
        icon: const Icon(Icons.payments_rounded, size: 18),
        label: const Text('Record a payment'),
      );
    }
    if (openRequest != null) {
      return const Row(
        children: [
          Icon(Icons.hourglass_top_rounded, size: 18, color: Colors.white),
          SizedBox(width: 6),
          Text('Waiting for Malaaby to send it',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        ],
      );
    }
    if (balance <= 0.5) return null;
    return ElevatedButton.icon(
      onPressed: _busy ? null : () => _requestPayment(single),
      icon: const Icon(Icons.front_hand_rounded, size: 18),
      label: const Text('Request payment'),
    );
  }
}
