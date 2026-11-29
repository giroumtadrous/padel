import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/core/errors/friendly_error.dart';
import 'package:padel/core/widgets/app_error_view.dart';
import 'package:padel/core/widgets/app_loading.dart';
import 'package:padel/features/admin/presentation/widgets/pending_payment_card.dart';
import 'package:padel/features/auth/data/models/user_model.dart';
import 'package:padel/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:padel/features/auth/presentation/bloc/auth_state.dart';
import 'package:padel/features/booking/data/models/booking_model.dart';
import 'package:padel/features/booking/data/services/booking_service.dart';
import 'package:padel/core/widgets/notification_bell.dart';

/// "Payments" bottom-bar tab for admins and venue owners: every deposit
/// waiting for review across the venues they manage, soonest game first.
class PendingPaymentsScreen extends StatefulWidget {
  const PendingPaymentsScreen({super.key});

  @override
  State<PendingPaymentsScreen> createState() => _PendingPaymentsScreenState();
}

class _PendingPaymentsScreenState extends State<PendingPaymentsScreen> {
  Stream<List<BookingModel>>? _stream;
  String? _streamUid;
  final _actioning = <String>{};

  Stream<List<BookingModel>> _streamFor(UserModel user) {
    if (_stream == null || _streamUid != user.uid) {
      _streamUid = user.uid;
      _stream = context.read<BookingService>().pendingPaymentsFor(user);
    }
    return _stream!;
  }

  Future<void> _verify(BookingModel booking, bool approved) async {
    setState(() => _actioning.add(booking.id));
    try {
      await context.read<BookingService>().verifyPayment(bookingId: booking.id, approved: approved);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(approved
              ? 'Approved — ${booking.courtName} is confirmed and the player was notified.'
              : 'Rejected — the booking was cancelled and the player was notified.'),
          backgroundColor: approved ? AppColors.success : null,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e)), backgroundColor: AppColors.error),
      );
    } finally {
      if (mounted) setState(() => _actioning.remove(booking.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Payments to review'),
        automaticallyImplyLeading: false,
        actions: [if (auth is AuthAuthenticated) NotificationBell(userId: auth.user.uid)],
      ),
      body: auth is! AuthAuthenticated
          ? const SizedBox.shrink()
          : StreamBuilder<List<BookingModel>>(
              stream: _streamFor(auth.user),
              builder: (context, snap) {
                if (snap.hasError) {
                  if (isSignedOutError(snap.error!)) return const SizedBox.shrink();
                  return AppErrorView(message: friendlyError(snap.error!));
                }
                if (!snap.hasData) return const AppLoadingSpinner();
                final pending = snap.data!;
                final venues = pending.map((b) => b.venueId).toSet().length;
                final bottom = MediaQuery.paddingOf(context).bottom;

                if (pending.isEmpty) {
                  return Padding(
                    padding: EdgeInsets.only(bottom: bottom),
                    child: const AppEmptyView(
                      title: 'All caught up 🎉',
                      subtitle: 'New deposit screenshots from players will appear here, '
                          'and you\'ll get a notification.',
                      icon: Icons.verified_rounded,
                    ),
                  );
                }

                return ListView(
                  padding: EdgeInsets.fromLTRB(16, 16, 16, 24 + bottom),
                  children: [
                    _Header(count: pending.length, venues: venues),
                    const SizedBox(height: 14),
                    for (final b in pending)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: PendingPaymentCard(
                          booking: b,
                          isActioning: _actioning.contains(b.id),
                          onApprove: () => _verify(b, true),
                          onReject: () => _verify(b, false),
                        ),
                      ),
                  ],
                );
              },
            ),
    );
  }
}

class _Header extends StatelessWidget {
  final int count;
  final int venues;
  const _Header({required this.count, required this.venues});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
            child: Text(
              '$count',
              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$count deposit${count == 1 ? '' : 's'} to review',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  'Check each screenshot matches the amount, then approve. '
                  '${venues > 1 ? 'Across $venues venues · ' : ''}Soonest games first.',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
