import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/core/widgets/liquid_glass.dart';
import 'package:padel/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:padel/features/auth/presentation/bloc/auth_state.dart';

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
        final isAdmin = authState is AuthAuthenticated && authState.user.hasAdminAccess;

        return Scaffold(
          // Lets content scroll underneath the translucent bar so the glass
          // actually has something to blur. Scaffold adds the bar's height to
          // the body's MediaQuery bottom padding, so SafeArea-aware content
          // still stays reachable.
          extendBody: true,
          body: navigationShell,
          bottomNavigationBar: _GlassBottomNav(
            isAdmin: isAdmin,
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

class _NavSpec {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final int branch;
  const _NavSpec(this.icon, this.activeIcon, this.label, this.branch);
}

const _adminItems = [
  _NavSpec(Icons.dashboard_outlined, Icons.dashboard_rounded, 'Dashboard', _kAdminBranch),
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

class _GlassBottomNav extends StatelessWidget {
  final bool isAdmin;
  final int currentIndex;
  final ValueChanged<int> onTap;

  const _GlassBottomNav({required this.isAdmin, required this.currentIndex, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final items = isAdmin ? _adminItems : _playerItems;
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
  final VoidCallback onTap;

  const _NavItem({required this.spec, required this.isActive, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = isActive ? AppColors.primary : AppColors.textPrimary.withValues(alpha: 0.62);
    return Semantics(
      button: true,
      selected: isActive,
      label: spec.label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedScale(
              scale: isActive ? 1.12 : 1.0,
              duration: const Duration(milliseconds: 220),
              child: Icon(isActive ? spec.activeIcon : spec.icon, color: color, size: 23),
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
