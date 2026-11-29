import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/core/widgets/liquid_glass.dart';
import 'package:padel/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:padel/features/auth/presentation/bloc/auth_state.dart';
import 'package:padel/features/auth/data/models/user_model.dart';
import 'package:padel/features/booking/data/models/booking_model.dart';
import 'package:padel/features/booking/data/services/booking_service.dart';

class MainShell extends StatelessWidget {
  final StatefulNavigationShell navigationShell;

  const MainShell({super.key, required this.navigationShell});

  /// Height of the floating glass bar itself (excluding the safe-area inset
  /// and its outer margin). Screens under the shell get this added to
  /// `MediaQuery.padding.bottom` automatically via `extendBody`.
  static const double barHeight = 64;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthBloc, AuthState>(
      builder: (context, authState) {
        final user = authState is AuthAuthenticated ? authState.user : null;
        final items = user == null || !user.hasAdminAccess
            ? _playerItems
            : user.isAdmin
                ? _appAdminItems
                : _venueManagerItems;

        return Scaffold(
          // Lets content scroll underneath the translucent bar so the glass
          // actually has something to blur. Scaffold adds the bar's height to
          // the body's MediaQuery bottom padding, so SafeArea-aware content
          // still stays reachable.
          extendBody: true,
          body: navigationShell,
          bottomNavigationBar: _GlassBottomNav(
            items: items,
            user: user,
            currentIndex: navigationShell.currentIndex,
            onTap: (i) {
              HapticFeedback.selectionClick();
              navigationShell.goBranch(
                i,
                initialLocation: i == navigationShell.currentIndex,
              );
            },
          ),
        );
      },
    );
  }
}

// Branch indices, fixed by the StatefulShellRoute order in app_router.dart.
const _kVenuesBranch = 0;
const _kMatchesBranch = 1;
const _kTournamentsBranch = 2;
const _kMarketBranch = 3;
const _kAdminBranch = 4;
const _kProfileBranch = 5;
const _kBookingsBranch = 6;
const _kPaymentsBranch = 7;
const _kManageTournamentsBranch = 8;
const _kManageMarketBranch = 9;

class _NavSpec {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final int branch;

  /// Shows the live count of deposits waiting for review.
  final bool pendingBadge;
  const _NavSpec(this.icon, this.activeIcon, this.label, this.branch, {this.pendingBadge = false});
}

/// Malaaby admins (role == admin).
const _appAdminItems = [
  _NavSpec(Icons.dashboard_outlined, Icons.dashboard_rounded, 'Dashboard', _kAdminBranch),
  _NavSpec(Icons.fact_check_outlined, Icons.fact_check_rounded, 'Payments', _kPaymentsBranch, pendingBadge: true),
  _NavSpec(Icons.emoji_events_outlined, Icons.emoji_events_rounded, 'Tournaments', _kManageTournamentsBranch),
  _NavSpec(Icons.storefront_outlined, Icons.storefront_rounded, 'Market', _kManageMarketBranch),
  _NavSpec(Icons.person_outline_rounded, Icons.person_rounded, 'Profile', _kProfileBranch),
];

/// Venue owners and court admins.
const _venueManagerItems = [
  _NavSpec(Icons.dashboard_outlined, Icons.dashboard_rounded, 'Dashboard', _kAdminBranch),
  _NavSpec(Icons.fact_check_outlined, Icons.fact_check_rounded, 'Payments', _kPaymentsBranch, pendingBadge: true),
  _NavSpec(Icons.person_outline_rounded, Icons.person_rounded, 'Profile', _kProfileBranch),
];

const _playerItems = [
  _NavSpec(Icons.home_outlined, Icons.home_rounded, 'Home', _kVenuesBranch),
  _NavSpec(Icons.event_note_outlined, Icons.event_note_rounded, 'Bookings', _kBookingsBranch),
  _NavSpec(Icons.group_outlined, Icons.group_rounded, 'Matches', _kMatchesBranch),
  _NavSpec(Icons.emoji_events_outlined, Icons.emoji_events_rounded, 'Tournaments', _kTournamentsBranch),
  _NavSpec(Icons.storefront_outlined, Icons.storefront_rounded, 'Market', _kMarketBranch),
  _NavSpec(Icons.person_outline_rounded, Icons.person_rounded, 'Profile', _kProfileBranch),
];

class _GlassBottomNav extends StatefulWidget {
  final List<_NavSpec> items;
  final UserModel? user;
  final int currentIndex;
  final ValueChanged<int> onTap;

  const _GlassBottomNav({
    required this.items,
    required this.user,
    required this.currentIndex,
    required this.onTap,
  });

  @override
  State<_GlassBottomNav> createState() => _GlassBottomNavState();
}

class _GlassBottomNavState extends State<_GlassBottomNav> {
  Stream<List<BookingModel>>? _pending;
  String? _pendingUid;

  /// One live subscription per signed-in manager (not re-created on rebuild).
  Stream<List<BookingModel>>? _pendingStream() {
    final user = widget.user;
    if (user == null || !user.hasAdminAccess) {
      _pending = null;
      _pendingUid = null;
      return null;
    }
    if (_pendingUid != user.uid) {
      _pendingUid = user.uid;
      _pending = context
          .read<BookingService>()
          .pendingPaymentsFor(user)
          .handleError((Object _) {}); // badge is best-effort
    }
    return _pending;
  }

  @override
  Widget build(BuildContext context) {
    final stream = _pendingStream();
    if (stream == null) return _buildBar(context, 0);
    return StreamBuilder<List<BookingModel>>(
      stream: stream,
      builder: (context, snap) => _buildBar(context, snap.data?.length ?? 0),
    );
  }

  Widget _buildBar(BuildContext context, int pendingCount) {
    final items = widget.items;
    final currentIndex = widget.currentIndex;
    final onTap = widget.onTap;
    final activeSlot = items.indexWhere((s) => s.branch == currentIndex);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(14, 0, 14, bottomInset > 18 ? bottomInset - 6 : 12),
      child: LiquidGlass(
        borderRadius: BorderRadius.circular(MainShell.barHeight / 2),
        padding: const EdgeInsets.all(6),
        child: SizedBox(
          height: MainShell.barHeight - 12,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final slotWidth = constraints.maxWidth / items.length;
              return Stack(
                children: [
                  // Sliding glass "droplet" behind the active item.
                  if (activeSlot >= 0)
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 380),
                      curve: Curves.easeOutBack,
                      left: slotWidth * activeSlot,
                      top: 0,
                      bottom: 0,
                      width: slotWidth,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(26),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              AppColors.primary.withValues(alpha: 0.20),
                              AppColors.primary.withValues(alpha: 0.10),
                            ],
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.8),
                            width: 1,
                          ),
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      for (final spec in items)
                        Expanded(
                          child: _NavItem(
                            spec: spec,
                            isActive: spec.branch == currentIndex,
                            badge: spec.pendingBadge ? pendingCount : 0,
                            onTap: () => onTap(spec.branch),
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final _NavSpec spec;
  final bool isActive;
  final int badge;
  final VoidCallback onTap;

  const _NavItem({required this.spec, required this.isActive, required this.onTap, this.badge = 0});

  @override
  Widget build(BuildContext context) {
    final color = isActive ? AppColors.primary : AppColors.textPrimary.withValues(alpha: 0.62);
    return Semantics(
      button: true,
      selected: isActive,
      label: badge > 0 ? '${spec.label}, $badge waiting' : spec.label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedScale(
                  scale: isActive ? 1.12 : 1.0,
                  duration: const Duration(milliseconds: 220),
                  child: Icon(isActive ? spec.activeIcon : spec.icon, color: color, size: 23),
                ),
                if (badge > 0)
                  Positioned(
                    right: -10,
                    top: -6,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 18),
                      height: 18,
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      child: Text(
                        badge > 99 ? '99+' : '$badge',
                        style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  spec.label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: color,
                    fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
