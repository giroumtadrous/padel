import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/core/constants/app_constants.dart';
import 'package:padel/core/errors/friendly_error.dart';
import 'package:padel/features/admin/data/services/admin_service.dart';
import 'package:padel/features/auth/data/models/user_model.dart';
import 'package:padel/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:padel/features/auth/presentation/bloc/auth_state.dart';
import 'package:padel/features/booking/data/models/booking_model.dart';
import 'package:padel/features/booking/data/services/booking_service.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:padel/core/widgets/round_icon_button.dart';

final _dayFmt = DateFormat('EEEE, d MMM');
final _timeFmt = DateFormat('HH:mm');

/// Booking details for the venue: who is coming, when, what's been paid,
/// how much cash to collect — and a button to check the player in.
void showVenueBookingSheet(BuildContext context, BookingModel booking, {required String venueId}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => _VenueBookingSheet(initial: booking, venueId: venueId),
  );
}

/// The short code the player also sees in their booking details.
String bookingCode(BookingModel b) =>
    (b.id.length >= 8 ? b.id.substring(0, 8) : b.id).toUpperCase();

class _VenueBookingSheet extends StatefulWidget {
  final BookingModel initial;
  final String venueId;
  const _VenueBookingSheet({required this.initial, required this.venueId});

  @override
  State<_VenueBookingSheet> createState() => _VenueBookingSheetState();
}

class _VenueBookingSheetState extends State<_VenueBookingSheet> {
  late final Stream<BookingModel?> _booking =
      context.read<BookingService>().bookingStream(widget.initial.id);
  late final Future<UserModel?> _player =
      context.read<AdminService>().getUserProfile(widget.initial.userId);
  bool _checkingIn = false;

  Future<void> _checkIn(BookingModel b) async {
    final auth = context.read<AuthBloc>().state;
    if (auth is! AuthAuthenticated) return;
    setState(() => _checkingIn = true);
    try {
      await context.read<BookingService>().checkIn(bookingId: b.id, byUid: auth.user.uid);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e)), backgroundColor: AppColors.error),
      );
    } finally {
      if (mounted) setState(() => _checkingIn = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<BookingModel?>(
      stream: _booking,
      initialData: widget.initial,
      builder: (context, snap) {
        final b = snap.data ?? widget.initial;
        final status = b.effectiveStatus();
        final cancelled = status == BookingStatus.cancelled;

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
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

                // When & where.
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${_timeFmt.format(b.startTime)} – ${_timeFmt.format(b.endTime)}',
                            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                          ),
                          Text(
                            '${_dayFmt.format(b.startTime)} · ${b.courtName} · ${b.durationMinutes} min',
                            style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    _StatusChip(status: status),
                  ],
                ),
                const SizedBox(height: 16),

                // Who.
                FutureBuilder<UserModel?>(
                  future: _player,
                  builder: (context, ps) => _PlayerCard(
                    player: ps.data,
                    loading: ps.connectionState != ConnectionState.done,
                    onProfile: () {
                      Navigator.pop(context);
                      context.push('/admin/user/${b.userId}?venueId=${widget.venueId}');
                    },
                  ),
                ),
                const SizedBox(height: 12),

                // Money.
                _MoneyCard(booking: b),
                const SizedBox(height: 12),

                // Code to match with the player's app.
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                  decoration: BoxDecoration(
                    color: AppColors.cardElevated,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Booking code\n(the player sees it in their app)',
                          style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                        ),
                      ),
                      Text(
                        bookingCode(b),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 2,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Check-in.
                if (cancelled)
                  const _Notice(
                    icon: Icons.cancel_rounded,
                    color: AppColors.error,
                    text: 'This booking was cancelled — the slot is free.',
                  )
                else if (b.checkedInAt != null)
                  _Notice(
                    icon: Icons.how_to_reg_rounded,
                    color: AppColors.success,
                    text: 'Player checked in at ${_timeFmt.format(b.checkedInAt!)}',
                  )
                else
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _checkingIn ? null : () => _checkIn(b),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.success,
                        minimumSize: const Size.fromHeight(52),
                      ),
                      icon: _checkingIn
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.how_to_reg_rounded),
                      label: const Text('Player arrived — check in'),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StatusChip extends StatelessWidget {
  final BookingStatus status;
  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      BookingStatus.upcoming => ('Upcoming', AppColors.secondary),
      BookingStatus.completed => ('Started', AppColors.success),
      BookingStatus.cancelled => ('Cancelled', AppColors.error),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color)),
    );
  }
}

class _PlayerCard extends StatelessWidget {
  final UserModel? player;
  final bool loading;
  final VoidCallback onProfile;
  const _PlayerCard({required this.player, required this.loading, required this.onProfile});

  @override
  Widget build(BuildContext context) {
    final p = player;
    final name = p?.displayName.isNotEmpty == true ? p!.displayName : (loading ? 'Loading…' : 'Player');
    final phone = p?.phone?.trim() ?? '';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: AppColors.primary,
            backgroundImage: p?.photoUrl != null ? NetworkImage(p!.photoUrl!) : null,
            child: p?.photoUrl == null
                ? Text(name.isNotEmpty ? name[0].toUpperCase() : '?',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18))
                : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: GestureDetector(
              onTap: p == null ? null : onProfile,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                  Text(
                    phone.isNotEmpty ? phone : 'No phone number',
                    style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                  ),
                  if (p != null)
                    const Text('View profile',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.secondary)),
                ],
              ),
            ),
          ),
          if (phone.isNotEmpty)
            RoundIconButton(
              icon: Icons.call_rounded,
              tooltip: 'Call player',
              background: AppColors.success,
              onPressed: () => launchUrl(Uri(scheme: 'tel', path: phone)),
            ),
        ],
      ),
    );
  }
}

class _MoneyCard extends StatelessWidget {
  final BookingModel booking;
  const _MoneyCard({required this.booking});

  @override
  Widget build(BuildContext context) {
    final b = booking;
    final (onlineText, onlineIcon, onlineColor) = switch (b.paymentStatus) {
      AppConstants.paymentPaid => (
          'Paid in the app: EGP ${b.venueShare.toStringAsFixed(0)} — Malaaby sends it to you',
          Icons.check_circle_rounded,
          AppColors.success,
        ),
      AppConstants.paymentPending => (
          'Malaaby is still confirming the player\'s payment',
          Icons.hourglass_top_rounded,
          AppColors.warning,
        ),
      _ => ('Payment rejected — booking cancelled', Icons.cancel_rounded, AppColors.error),
    };
    final collectCash = b.effectiveStatus() != BookingStatus.cancelled;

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
          if (collectCash) ...[
            const Text('Collect in cash', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            Text(
              'EGP ${b.cashDueAmount.toStringAsFixed(0)}',
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
            ),
            const Divider(height: 22),
          ],
          Row(
            children: [
              Icon(onlineIcon, size: 18, color: onlineColor == AppColors.warning ? AppColors.textPrimary : onlineColor),
              const SizedBox(width: 8),
              Expanded(child: Text(onlineText, style: const TextStyle(fontSize: 13, color: AppColors.textPrimary))),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Court price EGP ${b.totalPrice.toStringAsFixed(0)}',
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  const _Notice({required this.icon, required this.color, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: color))),
        ],
      ),
    );
  }
}
