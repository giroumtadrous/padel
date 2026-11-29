import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/core/constants/app_constants.dart';
import 'package:padel/core/widgets/app_error_view.dart';
import 'package:padel/core/widgets/app_loading.dart';
import 'package:padel/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:padel/features/auth/presentation/bloc/auth_state.dart';
import 'package:padel/features/booking/data/models/booking_model.dart';
import 'package:padel/features/booking/data/services/booking_service.dart';
import 'package:padel/features/booking/presentation/bloc/booking_bloc.dart';
import 'package:padel/features/booking/presentation/bloc/booking_event.dart';
import 'package:padel/features/booking/presentation/bloc/booking_state.dart';

final _dayFmt = DateFormat('EEE, d MMM yyyy');
final _timeFmt = DateFormat('HH:mm');

/// Upcoming / past bookings for the signed-in player.
///
/// [focusBookingId] (e.g. from tapping a notification) switches to the tab
/// that contains that booking, highlights it and opens its details.
class BookingsSection extends StatefulWidget {
  /// Hide the "My Bookings" heading when the host screen already shows one.
  final bool showTitle;
  final String? focusBookingId;

  /// The focused booking was just made — greet the player.
  final bool justBooked;

  const BookingsSection({super.key, this.showTitle = true, this.focusBookingId, this.justBooked = false});

  @override
  State<BookingsSection> createState() => _BookingsSectionState();
}

class _BookingsSectionState extends State<BookingsSection> {
  int _selectedTab = 0;
  String? _handledFocus;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  void _loadHistory() {
    final authState = context.read<AuthBloc>().state;
    if (authState is AuthAuthenticated) {
      context.read<BookingBloc>().add(LoadBookingHistory(authState.user.uid));
    }
  }

  /// Opens the notification's booking once history has loaded.
  void _maybeFocus(BookingHistoryLoaded state) {
    final id = widget.focusBookingId;
    if (id == null || id == _handledFocus) return;
    final inUpcoming = state.upcoming.where((b) => b.id == id).firstOrNull;
    final booking = inUpcoming ?? state.past.where((b) => b.id == id).firstOrNull;
    if (booking == null) return;
    _handledFocus = id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _selectedTab = inUpcoming != null ? 0 : 1);
      showBookingDetails(context, booking, justBooked: widget.justBooked);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showTitle) ...[
          Text('My Bookings', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 12),
        ],
        BlocConsumer<BookingBloc, BookingState>(
          listenWhen: (previous, current) =>
              current is CancellationSuccess || _isActionError(previous, current),
          listener: (context, state) {
            if (state is BookingError) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(state.message), backgroundColor: AppColors.error),
              );
              return;
            }
            if (state is CancellationSuccess) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Booking cancelled',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          state.wasRefunded
                              ? 'EGP ${state.refundAmount.toStringAsFixed(0)} refunded to your wallet'
                              : 'No refund: cancelled less than 6 hours before the game, '
                                  'or the payment wasn\'t confirmed yet.',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  backgroundColor: state.wasRefunded ? AppColors.success : AppColors.warning,
                  duration: const Duration(seconds: 4),
                ),
              );
            }
          },
          // A failed cancel shouldn't replace the list with an error page.
          buildWhen: (previous, current) =>
              current is! CancellationSuccess && !_isActionError(previous, current),
          builder: (context, state) {
            if (state is BookingHistoryLoading) return const ShimmerList(itemCount: 2);
            if (state is BookingError) {
              return AppErrorView(message: state.message, onRetry: _loadHistory);
            }
            if (state is! BookingHistoryLoaded) return const SizedBox.shrink();

            _maybeFocus(state);
            final authState = context.read<AuthBloc>().state;
            final userId = authState is AuthAuthenticated ? authState.user.uid : '';
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SegmentedTabs(
                  selected: _selectedTab,
                  labels: ['Upcoming (${state.upcoming.length})', 'Past (${state.past.length})'],
                  onChanged: (i) => setState(() => _selectedTab = i),
                ),
                const SizedBox(height: 14),
                if (_selectedTab == 0)
                  _BookingList(
                    bookings: state.upcoming,
                    emptyTitle: 'No upcoming bookings',
                    emptySubtitle: 'Book a court and it will show up here.',
                    focusId: widget.focusBookingId,
                    userId: userId,
                  )
                else
                  _BookingList(
                    bookings: state.past,
                    emptyTitle: 'No past bookings',
                    emptySubtitle: 'Games you have played or cancelled appear here.',
                    focusId: widget.focusBookingId,
                    userId: userId,
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

bool _isActionError(BookingState previous, BookingState current) =>
    current is BookingError && (previous is BookingHistoryLoaded || previous is CancellationSuccess);

void showBookingDetails(BuildContext context, BookingModel booking, {bool justBooked = false}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => _BookingDetailsSheet(booking: booking, justBooked: justBooked),
  );
}

class _SegmentedTabs extends StatelessWidget {
  final int selected;
  final List<String> labels;
  final ValueChanged<int> onChanged;
  const _SegmentedTabs({required this.selected, required this.labels, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.cardElevated,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == selected ? AppColors.card : Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                    boxShadow: i == selected
                        ? [BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 6, offset: const Offset(0, 2))]
                        : null,
                  ),
                  child: Text(
                    labels[i],
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: i == selected ? FontWeight.w800 : FontWeight.w500,
                      color: i == selected ? AppColors.textPrimary : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BookingList extends StatelessWidget {
  final List<BookingModel> bookings;
  final String emptyTitle;
  final String emptySubtitle;
  final String? focusId;
  final String userId;

  const _BookingList({
    required this.bookings,
    required this.emptyTitle,
    required this.emptySubtitle,
    required this.focusId,
    required this.userId,
  });

  @override
  Widget build(BuildContext context) {
    if (bookings.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 24),
        child: AppEmptyView(title: emptyTitle, subtitle: emptySubtitle, icon: Icons.event_available_rounded),
      );
    }
    return Column(
      children: [
        for (final b in bookings)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: _BookingTicket(booking: b, highlighted: b.id == focusId, userId: userId),
          ),
      ],
    );
  }
}

/// Look & label for each status.
({String label, IconData icon, Color color}) _statusStyle(BookingStatus s) {
  switch (s) {
    case BookingStatus.upcoming:
      return (label: 'Upcoming', icon: Icons.event_available_rounded, color: AppColors.secondary);
    case BookingStatus.completed:
      return (label: 'Completed', icon: Icons.check_circle_rounded, color: AppColors.success);
    case BookingStatus.cancelled:
      return (label: 'Cancelled', icon: Icons.cancel_rounded, color: AppColors.error);
  }
}

/// "Starts in 3 h", "Tomorrow at 18:00"… for upcoming games.
String _countdown(DateTime start, DateTime now) {
  final d = start.difference(now);
  if (d.inMinutes < 60) return 'Starts in ${d.inMinutes.clamp(1, 59)} min';
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(start.year, start.month, start.day);
  final days = day.difference(today).inDays;
  if (days == 0) return 'Today · starts in ${(d.inMinutes / 60).round()} h';
  if (days == 1) return 'Tomorrow at ${_timeFmt.format(start)}';
  return 'In $days days';
}

class _BookingTicket extends StatefulWidget {
  final BookingModel booking;
  final bool highlighted;
  final String userId;

  const _BookingTicket({required this.booking, required this.highlighted, required this.userId});

  @override
  State<_BookingTicket> createState() => _BookingTicketState();
}

class _BookingTicketState extends State<_BookingTicket> {
  bool? _hasReview;

  BookingStatus get _status => widget.booking.effectiveStatus();

  @override
  void initState() {
    super.initState();
    if (_status == BookingStatus.completed) _checkReview();
  }

  Future<void> _checkReview() async {
    try {
      final has = await BookingService().hasReviewForBooking(widget.booking.id, widget.userId);
      if (mounted) setState(() => _hasReview = has);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.booking;
    final status = _status;
    final style = _statusStyle(status);
    final now = DateTime.now();
    final isUpcoming = status == BookingStatus.upcoming;
    final pending = b.paymentStatus == AppConstants.paymentPending && status != BookingStatus.cancelled;
    final rejected = b.paymentStatus == AppConstants.paymentRejected;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: widget.highlighted ? AppColors.primary : AppColors.border,
          width: widget.highlighted ? 2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: (widget.highlighted ? AppColors.primary : AppColors.navy).withValues(alpha: widget.highlighted ? 0.18 : 0.06),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => showBookingDetails(context, b),
          child: Column(
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _DateBlock(date: b.startTime, active: isUpcoming),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    b.venueName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                _Pill(label: style.label, icon: style.icon, color: style.color),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${b.courtName} · ${b.durationMinutes} min${b.isOpenMatch ? ' · Open match' : ''}',
                              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                const Icon(Icons.schedule_rounded, size: 16, color: AppColors.textPrimary),
                                const SizedBox(width: 5),
                                Text(
                                  '${_timeFmt.format(b.startTime)} – ${_timeFmt.format(b.endTime)}',
                                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              switch (status) {
                                BookingStatus.upcoming => _countdown(b.startTime, now),
                                BookingStatus.completed => 'Played on ${DateFormat('d MMM').format(b.startTime)}',
                                BookingStatus.cancelled => b.cancelledAt != null
                                    ? 'Cancelled on ${DateFormat('d MMM').format(b.cancelledAt!)}'
                                    : 'Cancelled',
                              },
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: isUpcoming ? AppColors.secondary : AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (pending || rejected)
                _Banner(
                  icon: pending ? Icons.hourglass_top_rounded : Icons.error_outline_rounded,
                  color: pending ? AppColors.warning : AppColors.error,
                  text: pending
                      ? 'Payment screenshot is being checked — we\'ll notify you.'
                      : 'Payment was rejected, so this booking was cancelled.',
                ),
              _Footer(
                booking: b,
                status: status,
                hasReview: _hasReview,
                onCancel: () => _confirmCancel(context),
                onRate: () => context.push(
                  '/booking/${b.id}/review',
                  extra: {'venueId': b.venueId, 'venueName': b.venueName},
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _confirmCancel(BuildContext context) {
    final b = widget.booking;
    final refundable = b.startTime.difference(DateTime.now()).inHours >= 6 &&
        b.paymentStatus == AppConstants.paymentPaid;
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancel this booking?'),
        content: Text(
          refundable
              ? 'EGP ${b.venueShare.toStringAsFixed(0)} will go back to your Malaaby wallet. '
                  'The booking fee is not refunded.'
              : 'You won\'t get a refund: it\'s less than 6 hours before the game, '
                  'or your payment hasn\'t been confirmed yet.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Keep booking')),
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              context.read<BookingBloc>().add(
                    CancelBooking(
                      bookingId: b.id,
                      totalPrice: b.totalPrice,
                      depositAmount: b.depositAmount,
                      bookingTime: b.startTime,
                    ),
                  );
            },
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: const Text('Cancel booking'),
          ),
        ],
      ),
    );
  }
}

class _DateBlock extends StatelessWidget {
  final DateTime date;
  final bool active;
  const _DateBlock({required this.date, required this.active});

  @override
  Widget build(BuildContext context) {
    final fg = active ? Colors.white : AppColors.textSecondary;
    return Container(
      width: 74,
      decoration: BoxDecoration(
        gradient: active ? AppColors.navyGradient : null,
        color: active ? null : AppColors.cardElevated,
      ),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(DateFormat('EEE').format(date).toUpperCase(),
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg.withValues(alpha: 0.8))),
          Text('${date.day}', style: TextStyle(fontSize: 28, height: 1.15, fontWeight: FontWeight.w800, color: fg)),
          Text(DateFormat('MMM').format(date).toUpperCase(),
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg.withValues(alpha: 0.8))),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  const _Pill({required this.label, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  const _Banner({required this.icon, required this.color, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      color: color.withValues(alpha: 0.12),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color == AppColors.warning ? AppColors.textPrimary : color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          ),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  final BookingModel booking;
  final BookingStatus status;
  final bool? hasReview;
  final VoidCallback onCancel;
  final VoidCallback onRate;

  const _Footer({
    required this.booking,
    required this.status,
    required this.hasReview,
    required this.onCancel,
    required this.onRate,
  });

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    if (status == BookingStatus.upcoming) {
      if (booking.paymentStatus != AppConstants.paymentRejected && booking.cashDueAmount > 0) {
        children.add(Expanded(
          child: Row(
            children: [
              const Icon(Icons.payments_outlined, size: 18, color: AppColors.success),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Bring EGP ${booking.cashDueAmount.toStringAsFixed(0)} cash',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
        ));
      } else {
        children.add(const Spacer());
      }
      children.add(TextButton(
        onPressed: onCancel,
        style: TextButton.styleFrom(foregroundColor: AppColors.error),
        child: const Text('Cancel'),
      ));
    } else if (status == BookingStatus.completed) {
      children.add(Expanded(
        child: Text(
          'EGP ${booking.totalPrice.toStringAsFixed(0)} court price',
          style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
        ),
      ));
      if (hasReview == false) {
        children.add(FilledButton.icon(
          onPressed: onRate,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.gold,
            foregroundColor: AppColors.navy,
            visualDensity: VisualDensity.compact,
          ),
          icon: const Icon(Icons.star_rounded, size: 16),
          label: const Text('Rate venue', style: TextStyle(fontWeight: FontWeight.w700)),
        ));
      } else if (hasReview == true) {
        children.add(const Row(children: [
          Icon(Icons.star_rounded, size: 16, color: AppColors.gold),
          SizedBox(width: 4),
          Text('Rated', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
        ]));
      }
    } else {
      return const SizedBox.shrink();
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.divider))),
      child: Row(children: children),
    );
  }
}

class _BookingDetailsSheet extends StatelessWidget {
  final BookingModel booking;

  /// Opened right after booking: show a confirmation banner on top.
  final bool justBooked;
  const _BookingDetailsSheet({required this.booking, this.justBooked = false});

  @override
  Widget build(BuildContext context) {
    final status = booking.effectiveStatus();
    final style = _statusStyle(status);
    final ref = booking.id.length >= 8 ? booking.id.substring(0, 8).toUpperCase() : booking.id.toUpperCase();

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, MediaQuery.of(context).viewInsets.bottom + 20),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: AppColors.divider, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 16),
              if (justBooked) ...[
                _JustBookedBanner(confirmed: booking.paymentStatus == AppConstants.paymentPaid),
                const SizedBox(height: 16),
              ],
              Row(
                children: [
                  Expanded(
                    child: Text(booking.venueName,
                        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                  ),
                  _Pill(label: style.label, icon: style.icon, color: style.color),
                ],
              ),
              const SizedBox(height: 2),
              Text(booking.courtName, style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: 16),
              _DetailRow(icon: Icons.calendar_today_rounded, label: 'Date', value: _dayFmt.format(booking.startTime)),
              _DetailRow(
                icon: Icons.access_time_rounded,
                label: 'Time',
                value: '${_timeFmt.format(booking.startTime)} – ${_timeFmt.format(booking.endTime)}',
              ),
              _DetailRow(icon: Icons.timer_outlined, label: 'Duration', value: '${booking.durationMinutes} min'),
              if (booking.isOpenMatch)
                const _DetailRow(icon: Icons.group_rounded, label: 'Open match', value: 'Yes'),
              if (status == BookingStatus.cancelled && booking.cancelledAt != null)
                _DetailRow(icon: Icons.cancel_outlined, label: 'Cancelled on', value: _dayFmt.format(booking.cancelledAt!)),
              const Divider(height: 28),
              _DetailRow(icon: Icons.credit_card_rounded, label: 'Payment method', value: _paymentMethodLabel(booking.paymentMethod)),
              _DetailRow(icon: Icons.sports_tennis_rounded, label: 'Court price', value: 'EGP ${booking.totalPrice.toStringAsFixed(0)}'),
              _DetailRow(icon: Icons.phone_iphone_rounded, label: 'Paid in the app', value: 'EGP ${booking.depositAmount.toStringAsFixed(0)}'),
              _DetailRow(icon: Icons.payments_outlined, label: 'Cash at the venue', value: 'EGP ${booking.cashDueAmount.toStringAsFixed(0)}'),
              if (booking.paymentStatus == AppConstants.paymentPending ||
                  booking.paymentStatus == AppConstants.paymentRejected) ...[
                const SizedBox(height: 10),
                _Banner(
                  icon: booking.paymentStatus == AppConstants.paymentPending
                      ? Icons.hourglass_top_rounded
                      : Icons.error_outline_rounded,
                  color: booking.paymentStatus == AppConstants.paymentPending ? AppColors.warning : AppColors.error,
                  text: booking.paymentStatus == AppConstants.paymentPending
                      ? 'Your payment screenshot is being checked.'
                      : 'Your payment was rejected and the booking was cancelled.',
                ),
              ],
              if (booking.paymentProofUrl != null && booking.paymentProofUrl!.isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text('Payment screenshot',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    booking.paymentProofUrl!,
                    height: 170,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      height: 100,
                      alignment: Alignment.center,
                      color: AppColors.cardElevated,
                      child: const Text('Could not load screenshot'),
                    ),
                  ),
                ),
              ],
              if (booking.checkedInAt != null) ...[
                const SizedBox(height: 10),
                _Banner(
                  icon: Icons.how_to_reg_rounded,
                  color: AppColors.success,
                  text: 'Checked in at the venue at ${_timeFmt.format(booking.checkedInAt!)}',
                ),
              ],
              const SizedBox(height: 14),
              Center(
                child: Text('Booking code $ref — show it at the venue if asked',
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              ),
              const SizedBox(height: 4),
            ],
          ),
        ),
      ),
    );
  }

  String _paymentMethodLabel(String method) {
    switch (method) {
      case AppConstants.paymentCard:
        return 'Card';
      case AppConstants.paymentWallet:
        return 'Wallet';
      case AppConstants.paymentVodafone:
        return 'Vodafone Cash';
      case AppConstants.paymentFawry:
        return 'Fawry';
      case AppConstants.paymentInstaPay:
        return 'InstaPay';
      default:
        return method;
    }
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _DetailRow({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 16, color: AppColors.primary),
          const SizedBox(width: 10),
          Text(label, style: Theme.of(context).textTheme.bodyMedium),
          const Spacer(),
          Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
        ],
      ),
    );
  }
}

class _JustBookedBanner extends StatelessWidget {
  final bool confirmed;
  const _JustBookedBanner({required this.confirmed});

  @override
  Widget build(BuildContext context) {
    final color = confirmed ? AppColors.success : AppColors.secondary;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(confirmed ? Icons.check_circle_rounded : Icons.hourglass_top_rounded, color: color, size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  confirmed ? 'Booking confirmed 🎉' : 'Booking received',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: color),
                ),
                const SizedBox(height: 2),
                Text(
                  confirmed
                      ? 'See you on the court!'
                      : "We're checking your payment screenshot and will notify you.",
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textPrimary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
