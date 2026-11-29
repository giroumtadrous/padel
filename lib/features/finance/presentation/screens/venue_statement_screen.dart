import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:padel/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:padel/features/auth/presentation/bloc/auth_state.dart';
import 'package:padel/features/finance/presentation/screens/owner_earnings_view.dart';

/// One venue's earnings as Malaaby admins see it (opened from the Finance
/// tab), with "Record payout".
class VenueStatementScreen extends StatelessWidget {
  final String venueId;
  const VenueStatementScreen({super.key, required this.venueId});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthBloc>().state;
    final isAdmin = auth is AuthAuthenticated && auth.user.isAdmin;
    return Scaffold(
      appBar: AppBar(title: const Text('Venue earnings')),
      body: OwnerEarningsView(venueIds: [venueId], showAdminActions: isAdmin),
    );
  }
}
