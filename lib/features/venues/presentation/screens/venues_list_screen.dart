import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/core/services/location_service.dart';
import 'package:padel/core/widgets/app_error_view.dart';
import 'package:padel/core/widgets/app_loading.dart';
import 'package:padel/core/widgets/notification_bell.dart';
import 'package:padel/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:padel/features/auth/presentation/bloc/auth_state.dart';
import 'package:padel/features/venues/data/models/venue_model.dart';
import 'package:padel/features/venues/presentation/bloc/venues_bloc.dart';
import 'package:padel/features/venues/presentation/bloc/venues_event.dart';
import 'package:padel/features/venues/presentation/bloc/venues_state.dart';
import 'package:padel/features/venues/presentation/widgets/venue_filters.dart';
import 'package:google_fonts/google_fonts.dart';

class VenuesListScreen extends StatefulWidget {
  const VenuesListScreen({super.key});

  @override
  State<VenuesListScreen> createState() => _VenuesListScreenState();
}

class _VenuesListScreenState extends State<VenuesListScreen> {
  final _searchCtrl = TextEditingController();
  final _locationService = LocationService();
  final Set<VenueFilter> _filters = {};
  bool _sortByDistance = false;
  bool _locatingForSort = false;
  double? _userLat;
  double? _userLng;

  @override
  void initState() {
    super.initState();
    context.read<VenuesBloc>().add(const LoadVenues());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _toggleSortByDistance() async {
    if (_sortByDistance) {
      setState(() => _sortByDistance = false);
      return;
    }

    if (_userLat != null && _userLng != null) {
      setState(() => _sortByDistance = true);
      return;
    }

    setState(() => _locatingForSort = true);
    try {
      final position = await _locationService.getCurrentLocation();
      if (!mounted) return;
      setState(() {
        _userLat = position.latitude;
        _userLng = position.longitude;
        _sortByDistance = true;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _locatingForSort = false);
    }
  }

  double? _distanceTo(VenueModel v) {
    if (_userLat == null || _userLng == null || !v.hasLocation) return null;
    return _locationService.distanceKm(_userLat!, _userLng!, v.latitude, v.longitude);
  }

  void _toggleFilter(VenueFilter f) {
    setState(() => _filters.contains(f) ? _filters.remove(f) : _filters.add(f));
  }

  void _clearAll() {
    _searchCtrl.clear();
    context.read<VenuesBloc>().add(const SearchVenues(''));
    setState(_filters.clear);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          _buildNavyHeader(context),
          Expanded(
            child: BlocBuilder<VenuesBloc, VenuesState>(
              builder: (context, state) {
                if (state is VenuesLoading) return const ShimmerList();
                if (state is VenuesError) {
                  return AppErrorView(
                    message: state.message,
                    onRetry: () => context.read<VenuesBloc>().add(const LoadVenues()),
                  );
                }
                if (state is VenuesLoaded) {
                  var venues = applyVenueFilters(state.filtered, _filters);
                  if (_sortByDistance && _userLat != null && _userLng != null) {
                    venues.sort((a, b) {
                      final da = _distanceTo(a) ?? double.infinity;
                      final db = _distanceTo(b) ?? double.infinity;
                      return da.compareTo(db);
                    });
                  }
                  return _buildBody(context, venues);
                }
                return const ShimmerList();
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavyHeader(BuildContext context) {
    return BlocBuilder<AuthBloc, AuthState>(
      builder: (context, authState) {
        final user = authState is AuthAuthenticated ? authState.user : null;
        final name = user?.displayName.split(' ').first ?? '';

        return Container(
          color: AppColors.navy,
          child: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name.isNotEmpty ? 'Hi, $name!' : 'Find a Court',
                              style: GoogleFonts.playfairDisplay(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textOnDark,
                              ),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'Book your next padel session',
                              style: TextStyle(color: AppColors.textBlueGrey, fontSize: 12.5),
                            ),
                          ],
                        ),
                      ),
                      if (user != null) NotificationBell(userId: user.uid),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: () => context.go('/profile'),
                        child: CircleAvatar(
                          radius: 20,
                          backgroundColor: AppColors.primary,
                          backgroundImage: user?.photoUrl != null
                              ? NetworkImage(user!.photoUrl!)
                              : null,
                          child: user?.photoUrl == null
                              ? Text(
                                  (user?.displayName.isNotEmpty == true)
                                      ? user!.displayName[0].toUpperCase()
                                      : '?',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: TextField(
                    controller: _searchCtrl,
                    textInputAction: TextInputAction.search,
                    style: const TextStyle(color: AppColors.textPrimary, fontSize: 15),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: Colors.white,
                      hintText: 'Search courts, areas, cities...',
                      hintStyle: const TextStyle(color: AppColors.textHint, fontSize: 14),
                      prefixIcon: const Icon(Icons.search_rounded, size: 22, color: AppColors.textSecondary),
                      suffixIcon: _searchCtrl.text.isNotEmpty
                          ? IconButton(
                              tooltip: 'Clear search',
                              onPressed: () {
                                _searchCtrl.clear();
                                context.read<VenuesBloc>().add(const SearchVenues(''));
                                setState(() {});
                              },
                              icon: const Icon(Icons.clear_rounded, size: 18),
                            )
                          : null,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
                      ),
                    ),
                    onChanged: (v) {
                      context.read<VenuesBloc>().add(SearchVenues(v));
                      setState(() {});
                    },
                  ),
                ),
                // Big, obvious Map / Near me actions.
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: _HeaderActionButton(
                          icon: Icons.map_rounded,
                          label: 'Map view',
                          subtitle: 'Courts around you',
                          onTap: () => context.push('/venues/map'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _HeaderActionButton(
                          icon: Icons.near_me_rounded,
                          label: 'Near me',
                          subtitle: _sortByDistance ? 'Sorted by distance' : 'Closest first',
                          active: _sortByDistance,
                          loading: _locatingForSort,
                          onTap: _locatingForSort ? null : _toggleSortByDistance,
                        ),
                      ),
                    ],
                  ),
                ),
                // Wave divider
                ClipPath(
                  clipper: _WaveClipper(),
                  child: Container(
                    height: 22,
                    color: AppColors.background,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, List<VenueModel> venues) {
    final hasActiveFilters = _filters.isNotEmpty || _searchCtrl.text.isNotEmpty;
    return ListView(
      padding: EdgeInsets.fromLTRB(0, 0, 0, 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        VenueFilterBar(selected: _filters, onToggle: _toggleFilter),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Text(
                venues.length == 1 ? '1 venue' : '${venues.length} venues',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              if (_sortByDistance) ...[
                const SizedBox(width: 6),
                const Text('· nearest first',
                    style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
              ],
              const Spacer(),
              if (hasActiveFilters)
                TextButton(
                  onPressed: _clearAll,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 32),
                  ),
                  child: const Text('Clear all'),
                ),
            ],
          ),
        ),
        if (venues.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 40),
            child: AppEmptyView(
              title: 'No venues found',
              subtitle: 'Try a different search or remove some filters',
              icon: Icons.search_off_rounded,
            ),
          )
        else
          ...venues.map((v) => Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: _VenueCard(venue: v, distanceKm: _distanceTo(v)),
              )),
      ],
    );
  }
}

/// Large header button used for "Map view" and "Near me".
class _HeaderActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback? onTap;
  final bool active;
  final bool loading;

  const _HeaderActionButton({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.onTap,
    this.active = false,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final bg = active ? AppColors.primary : Colors.white.withValues(alpha: 0.10);
    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: active ? AppColors.primary : Colors.white.withValues(alpha: 0.22),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: active ? Colors.white.withValues(alpha: 0.22) : AppColors.primary,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: loading
                      ? const Padding(
                          padding: EdgeInsets.all(9),
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Icon(icon, size: 20, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: active ? Colors.white.withValues(alpha: 0.85) : AppColors.textBlueGrey,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VenueCard extends StatelessWidget {
  final VenueModel venue;
  final double? distanceKm;

  const _VenueCard({required this.venue, this.distanceKm});

  @override
  Widget build(BuildContext context) {
    final isOpen = venue.isOpenAt(DateTime.now());
    final amenities = <IconData>[
      if (venue.amenities.hasParking) Icons.local_parking_rounded,
      if (venue.amenities.hasShowers) Icons.shower_rounded,
      if (venue.amenities.hasRacketRental) Icons.sports_tennis_rounded,
      if (venue.amenities.hasCafe) Icons.local_cafe_rounded,
    ];

    return GestureDetector(
      onTap: () => context.go('/venues/${venue.id}'),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
          boxShadow: [
            BoxShadow(
              color: AppColors.navy.withValues(alpha: 0.05),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                SizedBox(
                  height: 130,
                  width: double.infinity,
                  child: venue.imageUrls.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: venue.imageUrls.first,
                          fit: BoxFit.cover,
                          placeholder: (_, __) => const _CourtPlaceholder(),
                          errorWidget: (_, __, ___) => const _CourtPlaceholder(),
                        )
                      : const _CourtPlaceholder(),
                ),
                Positioned(
                  top: 10,
                  left: 12,
                  child: _Badge(
                    label: isOpen ? 'Open now' : 'Closed',
                    color: isOpen ? AppColors.success : const Color(0xFF6B7280),
                    icon: Icons.circle,
                  ),
                ),
                if (distanceKm != null)
                  Positioned(
                    top: 10,
                    right: 12,
                    child: _Badge(
                      label: formatDistance(distanceKm!),
                      color: AppColors.navy,
                      icon: Icons.near_me_rounded,
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          venue.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(Icons.star_rounded, size: 16, color: AppColors.gold),
                      const SizedBox(width: 2),
                      Text(
                        venue.rating.toStringAsFixed(1),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (venue.reviewCount > 0) ...[
                        const SizedBox(width: 2),
                        Text(
                          '(${venue.reviewCount})',
                          style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(Icons.location_on_outlined, size: 14, color: AppColors.textSecondary),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          venue.address.isNotEmpty ? '${venue.address}, ${venue.city}' : venue.city,
                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(Icons.schedule_rounded, size: 14, color: AppColors.textSecondary),
                      const SizedBox(width: 3),
                      Text(
                        venue.hoursLabel,
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                      const Spacer(),
                      for (final icon in amenities)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: AppColors.cardElevated,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(icon, size: 14, color: AppColors.navy),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData icon;
  const _Badge({required this.label, required this.color, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: icon == Icons.circle ? 7 : 11, color: Colors.white),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

class _CourtPlaceholder extends StatelessWidget {
  const _CourtPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(gradient: AppColors.navyGradient),
      child: Center(
        child: Opacity(
          opacity: 0.35,
          child: CustomPaint(
            size: const Size(160, 90),
            painter: _CourtDiagramPainter(),
          ),
        ),
      ),
    );
  }
}

/// Wave clipper for the navy-to-cream transition
class _WaveClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path();
    path.lineTo(0, 0);
    path.cubicTo(
      size.width * 0.25, size.height * 1.2,
      size.width * 0.75, -size.height * 0.2,
      size.width, size.height,
    );
    path.lineTo(size.width, size.height);
    path.lineTo(0, size.height);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(CustomClipper<Path> oldClipper) => false;
}

/// Minimal padel court diagram
class _CourtDiagramPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    final w = size.width;
    final h = size.height;

    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), paint);
    canvas.drawLine(Offset(w / 2, 0), Offset(w / 2, h), paint);
    canvas.drawLine(Offset(w * 0.25, h * 0.25), Offset(w * 0.25, h * 0.75), paint);
    canvas.drawLine(Offset(w * 0.75, h * 0.25), Offset(w * 0.75, h * 0.75), paint);
    canvas.drawLine(Offset(w * 0.25, h / 2), Offset(w * 0.75, h / 2), paint);
    paint.strokeWidth = 3;
    canvas.drawLine(Offset(0, h / 2), Offset(w, h / 2), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
