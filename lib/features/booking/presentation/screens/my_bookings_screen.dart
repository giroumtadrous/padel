import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/core/widgets/sign_in_prompt.dart';
import 'package:padel/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:padel/features/auth/presentation/bloc/auth_state.dart';
import 'package:padel/features/booking/presentation/bloc/booking_bloc.dart';
import 'package:padel/features/booking/presentation/bloc/booking_event.dart';
import 'package:padel/features/booking/presentation/screens/booking_history_screen.dart';

/// Bottom-bar "Bookings" tab — the player's upcoming and past sessions, one
/// tap away from anywhere in the app. Guests see a sign-in prompt instead.
class MyBookingsScreen extends StatelessWidget {
  /// Booking to open (from `/bookings?booking=<id>`, e.g. a notification).
  final String? focusBookingId;

  /// True right after booking: also shows a "Booking confirmed" message.
  final bool justBooked;

  const MyBookingsScreen({super.key, this.focusBookingId, this.justBooked = false});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthBloc, AuthState>(
      builder: (context, authState) {
        final user = authState is AuthAuthenticated ? authState.user : null;
        return Scaffold(
          backgroundColor: AppColors.background,
          body: RefreshIndicator(
            color: AppColors.primary,
            onRefresh: () async {
              if (user != null) {
                context.read<BookingBloc>().add(LoadBookingHistory(user.uid));
              }
            },
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(child: _Header(hasUser: user != null)),
                if (user == null)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: SignInPrompt(
                      icon: Icons.event_note_rounded,
                      title: 'Sign in to see your bookings',
                      message:
                          'Keep track of upcoming games, cancel when plans change, and rate the courts you played at.',
                    ),
                  )
                else
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      16,
                      16,
                      MediaQuery.paddingOf(context).bottom + 24,
                    ),
                    sliver: SliverToBoxAdapter(
                      // Keyed by uid so switching accounts reloads history.
                      child: BookingsSection(
                        // Re-created per user and per focused booking so a new
                        // notification tap opens its booking again.
                        key: ValueKey('${user.uid}-$focusBookingId'),
                        showTitle: false,
                        focusBookingId: focusBookingId,
                        justBooked: justBooked,
                      ),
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

class _Header extends StatelessWidget {
  final bool hasUser;
  const _Header({required this.hasUser});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: AppColors.navyGradient,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'My Bookings',
                      style: GoogleFonts.playfairDisplay(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textOnDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Your upcoming games and match history',
                      style: TextStyle(color: AppColors.textBlueGrey, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              if (hasUser)
                FilledButton.icon(
                  onPressed: () => context.go('/venues'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Book', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
