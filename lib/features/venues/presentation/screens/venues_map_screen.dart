import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/core/services/location_service.dart';
import 'package:padel/core/widgets/app_error_view.dart';
import 'package:padel/core/widgets/app_loading.dart';
import 'package:padel/core/widgets/liquid_glass.dart';
import 'package:padel/features/venues/data/models/venue_model.dart';
import 'package:padel/features/venues/presentation/bloc/venues_bloc.dart';
import 'package:padel/features/venues/presentation/bloc/venues_event.dart';
import 'package:padel/features/venues/presentation/bloc/venues_state.dart';
import 'package:padel/features/venues/presentation/widgets/venue_filters.dart';
import 'package:url_launcher/url_launcher.dart';

/// Cairo, Egypt — used as the map's default center when the user's location
/// isn't available yet (permission not granted, or still resolving).
const _fallbackCenter = LatLng(30.0444, 31.2357);

const _carouselHeight = 140.0;

class VenuesMapScreen extends StatefulWidget {
  const VenuesMapScreen({super.key});

  @override
  State<VenuesMapScreen> createState() => _VenuesMapScreenState();
}

class _VenuesMapScreenState extends State<VenuesMapScreen> with TickerProviderStateMixin {
  final _locationService = LocationService();
  final _mapController = MapController();
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  final _pageController = PageController(viewportFraction: 0.88);

  final Set<VenueFilter> _filters = {};
  String _query = '';

  LatLng? _userLocation;
  String? _locationError;
  bool _locating = false;
  bool _mapReady = false;
  bool _didInitialFit = false;
  String? _selectedVenueId;

  AnimationController? _moveAnim;

  /// Venues currently shown (after search/filters), kept so location
  /// callbacks can frame the nearest courts.
  List<VenueModel> _visible = const [];

  /// True while the carousel is being scrolled by code (not the user), so
  /// the pages it passes through don't each re-target the camera.
  bool _programmaticPage = false;

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(() => setState(() {}));
    // Defer so the first setState happens after the initial frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _resolveLocation(moveCamera: true);
    });
  }

  @override
  void dispose() {
    _moveAnim?.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    _pageController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  // ── Location ─────────────────────────────────────────────────────────────

  Future<void> _resolveLocation({bool moveCamera = true}) async {
    if (_userLocation != null && moveCamera) {
      // Already known — recenter immediately, refresh in the background.
      _focusNearby();
    }
    setState(() {
      _locating = true;
      _locationError = null;
    });
    try {
      final position = await _locationService.getCurrentLocation();
      final location = LatLng(position.latitude, position.longitude);
      if (!mounted) return;
      setState(() {
        _userLocation = location;
        _locating = false;
      });
      if (moveCamera) {
        // Let the list re-sort by distance first, then frame it.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _focusNearby();
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _locationError = e.toString().replaceFirst('Exception: ', '');
        _locating = false;
      });
    }
  }

  double? _distanceTo(VenueModel v) {
    final u = _userLocation;
    if (u == null) return null;
    return _locationService.distanceKm(u.latitude, u.longitude, v.latitude, v.longitude);
  }

  // ── Camera ───────────────────────────────────────────────────────────────

  /// Smoothly flies the camera to [dest] instead of jumping.
  void _animateTo(LatLng dest, double zoom) {
    if (!_mapReady) return;
    final camera = _mapController.camera;
    final latTween = Tween<double>(begin: camera.center.latitude, end: dest.latitude);
    final lngTween = Tween<double>(begin: camera.center.longitude, end: dest.longitude);
    final zoomTween = Tween<double>(begin: camera.zoom, end: zoom);

    _moveAnim?.dispose();
    final controller = AnimationController(duration: const Duration(milliseconds: 650), vsync: this);
    _moveAnim = controller;
    final curve = CurvedAnimation(parent: controller, curve: Curves.easeInOutCubic);
    controller.addListener(() {
      _mapController.move(
        LatLng(latTween.evaluate(curve), lngTween.evaluate(curve)),
        zoomTween.evaluate(curve),
      );
    });
    controller.forward();
  }

  void _zoomBy(double delta) {
    if (!_mapReady) return;
    final c = _mapController.camera;
    _animateTo(c.center, (c.zoom + delta).clamp(3.0, 18.0));
  }

  EdgeInsets get _fitPadding {
    final mq = MediaQuery.of(context);
    // Wide side padding: the selected pin's name label extends ~70px
    // either side of its point.
    return EdgeInsets.fromLTRB(
      84,
      mq.padding.top + 150,
      84,
      mq.padding.bottom + _carouselHeight + 90,
    );
  }

  /// Animates the camera so every point in [points] is on screen.
  void _fitPoints(List<LatLng> points, {double maxZoom = 15}) {
    if (!_mapReady || points.isEmpty) return;
    if (points.length == 1) {
      _animateTo(points.first, 14);
      return;
    }
    final target = CameraFit.coordinates(
      coordinates: points,
      maxZoom: maxZoom,
      padding: _fitPadding,
    ).fit(_mapController.camera);
    _animateTo(target.center, target.zoom);
  }

  void _fitAll(List<VenueModel> venues) {
    _fitPoints([
      for (final v in venues) LatLng(v.latitude, v.longitude),
      if (_userLocation != null) _userLocation!,
    ]);
  }

  /// "Near me": frame the user together with the closest few courts, and
  /// highlight the nearest one in the carousel.
  void _focusNearby() {
    final user = _userLocation;
    if (user == null) return;
    // _visible is already sorted by distance once a location is known.
    final nearest = _visible.take(3).toList();
    if (nearest.isEmpty) {
      _animateTo(user, 14);
      return;
    }
    setState(() => _selectedVenueId = nearest.first.id);
    _scrollCarouselTo(0);
    _fitPoints([user, for (final v in nearest) LatLng(v.latitude, v.longitude)]);
  }

  // ── Selection ────────────────────────────────────────────────────────────

  void _selectVenue(VenueModel venue, List<VenueModel> visible, {bool fromCarousel = false}) {
    HapticFeedback.selectionClick();
    setState(() => _selectedVenueId = venue.id);
    final zoom = _mapReady ? math.max(_mapController.camera.zoom, 14.0) : 14.0;
    _animateTo(LatLng(venue.latitude, venue.longitude), zoom);
    if (!fromCarousel) {
      final index = visible.indexWhere((v) => v.id == venue.id);
      if (index >= 0) _scrollCarouselTo(index);
    }
  }

  Future<void> _scrollCarouselTo(int index) async {
    if (!_pageController.hasClients) return;
    _programmaticPage = true;
    try {
      await _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    } finally {
      _programmaticPage = false;
    }
  }

  void _toggleFilter(VenueFilter f) {
    setState(() {
      _filters.contains(f) ? _filters.remove(f) : _filters.add(f);
      _selectedVenueId = null;
    });
    if (_pageController.hasClients) _pageController.jumpToPage(0);
  }

  List<VenueModel> _visibleVenues(List<VenueModel> all) {
    final q = _query.trim().toLowerCase();
    var list = all.where((v) => v.hasLocation).where((v) {
      if (q.isEmpty) return true;
      return v.name.toLowerCase().contains(q) ||
          v.city.toLowerCase().contains(q) ||
          v.address.toLowerCase().contains(q);
    });
    final filtered = applyVenueFilters(list, _filters);
    if (_userLocation != null) {
      filtered.sort((a, b) => _distanceTo(a)!.compareTo(_distanceTo(b)!));
    } else {
      filtered.sort((a, b) => b.rating.compareTo(a.rating));
    }
    return filtered;
  }

  // ── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: AppColors.background,
        resizeToAvoidBottomInset: false,
        body: BlocBuilder<VenuesBloc, VenuesState>(
          builder: (context, state) {
            if (state is VenuesLoading) return const AppLoadingSpinner();
            if (state is VenuesError) {
              return AppErrorView(
                message: state.message,
                onRetry: () => context.read<VenuesBloc>().add(const LoadVenues()),
              );
            }
            if (state is! VenuesLoaded) return const AppLoadingSpinner();

            final visible = _visibleVenues(state.venues);
            _visible = visible;
            final selected = visible.where((v) => v.id == _selectedVenueId).firstOrNull;

            // First time we have both the map and venues: frame everything,
            // unless we're already zooming to the user's location.
            if (_mapReady && !_didInitialFit && visible.isNotEmpty) {
              _didInitialFit = true;
              if (_userLocation == null && !_locating) {
                WidgetsBinding.instance.addPostFrameCallback((_) => _fitAll(visible));
              }
            }

            final mq = MediaQuery.of(context);
            final bottomInset = mq.padding.bottom;
            final showSuggestions = _searchFocus.hasFocus && _query.trim().isNotEmpty;

            return Stack(
              children: [
                _buildMap(visible, selected),

                // Top: search + filters.
                Positioned(
                  top: mq.padding.top + 8,
                  left: 0,
                  right: 0,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: _buildSearchBar(context),
                      ),
                      const SizedBox(height: 10),
                      if (showSuggestions)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: _SuggestionsPanel(
                            venues: visible.take(6).toList(),
                            distanceOf: _distanceTo,
                            onPick: (v) {
                              _searchFocus.unfocus();
                              _selectVenue(v, visible);
                            },
                          ),
                        )
                      else
                        VenueFilterBar(
                          selected: _filters,
                          onToggle: _toggleFilter,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          overMap: true,
                        ),
                      if (!showSuggestions && _locationError != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                          child: _ErrorBanner(
                            message: _locationError!,
                            onRetry: () => _resolveLocation(),
                            onDismiss: () => setState(() => _locationError = null),
                          ),
                        ),
                    ],
                  ),
                ),

                // Right side: map controls.
                Positioned(
                  right: 12,
                  bottom: bottomInset + _carouselHeight + 28,
                  child: Column(
                    children: [
                      GlassIconButton(
                        icon: Icons.add_rounded,
                        tooltip: 'Zoom in',
                        size: 46,
                        onPressed: () => _zoomBy(1),
                      ),
                      const SizedBox(height: 8),
                      GlassIconButton(
                        icon: Icons.remove_rounded,
                        tooltip: 'Zoom out',
                        size: 46,
                        onPressed: () => _zoomBy(-1),
                      ),
                      const SizedBox(height: 8),
                      GlassIconButton(
                        icon: Icons.zoom_out_map_rounded,
                        tooltip: 'Show all courts',
                        size: 46,
                        onPressed: () => _fitAll(visible),
                      ),
                    ],
                  ),
                ),

                // Left: big, labeled "Near me" button.
                Positioned(
                  left: 12,
                  bottom: bottomInset + _carouselHeight + 28,
                  child: _NearMeButton(
                    locating: _locating,
                    active: _userLocation != null,
                    onPressed: _locating ? null : () => _resolveLocation(),
                  ),
                ),

                // Bottom: venue carousel.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: bottomInset + 12,
                  height: _carouselHeight,
                  child: visible.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: _NoResultsCard(
                            onClear: () {
                              _searchCtrl.clear();
                              setState(() {
                                _query = '';
                                _filters.clear();
                              });
                            },
                          ),
                        )
                      : PageView.builder(
                          controller: _pageController,
                          itemCount: visible.length,
                          onPageChanged: (i) {
                            if (_programmaticPage) return;
                            _selectVenue(visible[i], visible, fromCarousel: true);
                          },
                          itemBuilder: (_, i) {
                            final v = visible[i];
                            return Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              child: _VenueCarouselCard(
                                venue: v,
                                distanceKm: _distanceTo(v),
                                selected: v.id == _selectedVenueId,
                                onTap: () => _selectVenue(v, visible),
                              ),
                            );
                          },
                        ),
                ),

                // OSM attribution (required by the tile usage policy).
                Positioned(
                  left: 14,
                  bottom: bottomInset + _carouselHeight + 14,
                  child: const IgnorePointer(
                    child: Text(
                      '© OpenStreetMap contributors',
                      style: TextStyle(fontSize: 9, color: Colors.black54),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildMap(List<VenueModel> visible, VenueModel? selected) {
    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: _userLocation ?? _fallbackCenter,
        initialZoom: _userLocation != null ? 13 : 10,
        minZoom: 3,
        maxZoom: 18,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
        onMapReady: () {
          _mapReady = true;
          if (_userLocation != null) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _focusNearby();
            });
          }
          // Trigger the initial "fit all" pass in build.
          if (mounted) setState(() {});
        },
        onTap: (_, __) {
          _searchFocus.unfocus();
          setState(() => _selectedVenueId = null);
        },
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.giroumtadrous.malaaby',
          retinaMode: RetinaMode.isHighDensity(context),
        ),
        if (_userLocation != null)
          MarkerLayer(
            markers: [
              Marker(
                point: _userLocation!,
                width: 64,
                height: 64,
                child: const _UserLocationDot(),
              ),
            ],
          ),
        MarkerLayer(
          markers: [
            // Selected marker last so it draws on top.
            for (final venue in visible.where((v) => v.id != selected?.id))
              _venueMarker(venue, false, visible),
            if (selected != null) _venueMarker(selected, true, visible),
          ],
        ),
      ],
    );
  }

  Marker _venueMarker(VenueModel venue, bool isSelected, List<VenueModel> visible) {
    return Marker(
      point: LatLng(venue.latitude, venue.longitude),
      width: isSelected ? 140 : 76,
      height: isSelected ? 62 : 48,
      alignment: Alignment.topCenter,
      child: GestureDetector(
        onTap: () => _selectVenue(venue, visible),
        child: _VenuePin(venue: venue, selected: isSelected),
      ),
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    return LiquidGlass(
      borderRadius: BorderRadius.circular(18),
      opacity: 0.82,
      child: SizedBox(
        height: 54,
        child: Row(
          children: [
            IconButton(
              tooltip: 'Back',
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/venues');
                }
              },
              icon: const Icon(Icons.arrow_back_rounded, color: AppColors.textPrimary),
            ),
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                focusNode: _searchFocus,
                textInputAction: TextInputAction.search,
                style: const TextStyle(fontSize: 15, color: AppColors.textPrimary),
                decoration: const InputDecoration(
                  hintText: 'Search courts or areas',
                  hintStyle: TextStyle(color: AppColors.textSecondary, fontSize: 15),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  isDense: true,
                ),
                onChanged: (v) => setState(() {
                  _query = v;
                  _selectedVenueId = null;
                }),
                onSubmitted: (_) => _searchFocus.unfocus(),
              ),
            ),
            if (_query.isNotEmpty)
              IconButton(
                tooltip: 'Clear',
                onPressed: () {
                  _searchCtrl.clear();
                  setState(() => _query = '');
                },
                icon: const Icon(Icons.close_rounded, color: AppColors.textSecondary),
              )
            else
              const Padding(
                padding: EdgeInsets.only(right: 14),
                child: Icon(Icons.search_rounded, color: AppColors.textSecondary),
              ),
          ],
        ),
      ),
    );
  }
}

// ── Widgets ────────────────────────────────────────────────────────────────

class _NearMeButton extends StatelessWidget {
  final bool locating;
  final bool active;
  final VoidCallback? onPressed;

  const _NearMeButton({required this.locating, required this.active, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Show courts near me',
      child: Material(
        color: AppColors.primary,
        shape: const StadiumBorder(),
        elevation: 6,
        shadowColor: AppColors.primary.withValues(alpha: 0.5),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (locating)
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                  )
                else
                  Icon(
                    active ? Icons.my_location_rounded : Icons.location_searching_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                const SizedBox(width: 10),
                Text(
                  locating ? 'Locating…' : 'Near me',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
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

class _UserLocationDot extends StatefulWidget {
  const _UserLocationDot();

  @override
  State<_UserLocationDot> createState() => _UserLocationDotState();
}

class _UserLocationDotState extends State<_UserLocationDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final t = _c.value;
        return Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 20 + 44 * t,
              height: 20 + 44 * t,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.secondary.withValues(alpha: 0.30 * (1 - t)),
              ),
            ),
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.secondary,
                border: Border.all(color: Colors.white, width: 3),
                boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Map pin: a rounded bubble with the venue rating (and name when selected)
/// and a small pointer underneath.
class _VenuePin extends StatelessWidget {
  final VenueModel venue;
  final bool selected;
  const _VenuePin({required this.venue, required this.selected});

  @override
  Widget build(BuildContext context) {
    final bg = selected ? AppColors.primary : AppColors.navy;
    // Bottom-aligned so the pointer tip sits exactly on the venue's point.
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: EdgeInsets.symmetric(horizontal: selected ? 12 : 8, vertical: selected ? 8 : 6),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 8, offset: const Offset(0, 3)),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.sports_tennis_rounded, size: selected ? 16 : 13, color: Colors.white),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  selected
                      ? venue.name
                      : (venue.rating > 0 ? venue.rating.toStringAsFixed(1) : 'New'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: selected ? 13 : 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        CustomPaint(
          size: const Size(12, 7),
          painter: _PinTailPainter(bg),
        ),
      ],
    );
  }
}

class _PinTailPainter extends CustomPainter {
  final Color color;
  _PinTailPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _PinTailPainter old) => old.color != color;
}

class _VenueCarouselCard extends StatelessWidget {
  final VenueModel venue;
  final double? distanceKm;
  final bool selected;
  final VoidCallback onTap;

  const _VenueCarouselCard({
    required this.venue,
    required this.distanceKm,
    required this.selected,
    required this.onTap,
  });

  Future<void> _openDirections() async {
    final stored = venue.googleMapsUrl?.trim() ?? '';
    final uri = stored.isNotEmpty
        ? Uri.parse(stored)
        : Uri.parse(
            'https://www.google.com/maps/dir/?api=1&destination=${venue.latitude},${venue.longitude}',
          );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final isOpen = venue.isOpenAt(DateTime.now());
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: selected ? AppColors.primary : Colors.transparent,
            width: 2,
          ),
        ),
        child: LiquidGlass(
          borderRadius: BorderRadius.circular(20),
          opacity: 0.88,
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      venue.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const Icon(Icons.star_rounded, size: 16, color: AppColors.gold),
                  const SizedBox(width: 2),
                  Text(
                    venue.rating.toStringAsFixed(1),
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                venue.address.isNotEmpty ? '${venue.address}, ${venue.city}' : venue.city,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  _Pill(
                    label: isOpen ? 'Open' : 'Closed',
                    color: isOpen ? AppColors.success : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      venue.hoursLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, color: AppColors.textSecondary),
                    ),
                  ),
                  if (distanceKm != null) ...[
                    const SizedBox(width: 8),
                    const Icon(Icons.near_me_rounded, size: 13, color: AppColors.secondary),
                    const SizedBox(width: 2),
                    Text(
                      formatDistance(distanceKm!),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.secondary,
                      ),
                    ),
                  ],
                ],
              ),
              const Spacer(),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _openDirections,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        foregroundColor: AppColors.navy,
                        side: const BorderSide(color: AppColors.divider),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                      icon: const Icon(Icons.directions_rounded, size: 18),
                      label: const Text('Directions'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => context.push('/venues/${venue.id}'),
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                      icon: const Icon(Icons.event_available_rounded, size: 18),
                      label: const Text('Book'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final Color color;
  const _Pill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }
}

class _SuggestionsPanel extends StatelessWidget {
  final List<VenueModel> venues;
  final double? Function(VenueModel) distanceOf;
  final ValueChanged<VenueModel> onPick;

  const _SuggestionsPanel({required this.venues, required this.distanceOf, required this.onPick});

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      borderRadius: BorderRadius.circular(18),
      opacity: 0.9,
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: venues.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'No matching courts',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final v in venues)
                  ListTile(
                    dense: true,
                    onTap: () => onPick(v),
                    leading: const CircleAvatar(
                      radius: 16,
                      backgroundColor: AppColors.navy,
                      child: Icon(Icons.sports_tennis_rounded, size: 16, color: Colors.white),
                    ),
                    title: Text(
                      v.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                    ),
                    subtitle: Text(v.city, maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: distanceOf(v) != null
                        ? Text(
                            formatDistance(distanceOf(v)!),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.secondary,
                            ),
                          )
                        : null,
                  ),
              ],
            ),
    );
  }
}

class _NoResultsCard extends StatelessWidget {
  final VoidCallback onClear;
  const _NoResultsCard({required this.onClear});

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      borderRadius: BorderRadius.circular(20),
      opacity: 0.88,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          const Icon(Icons.search_off_rounded, color: AppColors.textSecondary, size: 32),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'No courts match your search or filters.',
              style: TextStyle(fontSize: 14, color: AppColors.textPrimary, fontWeight: FontWeight.w600),
            ),
          ),
          TextButton(onPressed: onClear, child: const Text('Clear')),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  final VoidCallback onDismiss;
  const _ErrorBanner({required this.message, required this.onRetry, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    return LiquidGlass(
      borderRadius: BorderRadius.circular(16),
      opacity: 0.9,
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      child: Row(
        children: [
          const Icon(Icons.location_off_rounded, color: AppColors.error, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(message, style: const TextStyle(fontSize: 12, color: AppColors.textPrimary)),
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
          IconButton(
            tooltip: 'Dismiss',
            onPressed: onDismiss,
            icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}
