import 'package:flutter/material.dart';
import 'package:padel/core/constants/app_colors.dart';
import 'package:padel/features/venues/data/models/venue_model.dart';

/// Quick filters shared by the venues list and the map.
enum VenueFilter {
  openNow('Open now', Icons.schedule_rounded),
  topRated('4★ & up', Icons.star_rounded),
  parking('Parking', Icons.local_parking_rounded),
  showers('Showers', Icons.shower_rounded),
  rackets('Racket rental', Icons.sports_tennis_rounded),
  cafe('Café', Icons.local_cafe_rounded);

  final String label;
  final IconData icon;
  const VenueFilter(this.label, this.icon);

  bool matches(VenueModel v, DateTime now) {
    switch (this) {
      case VenueFilter.openNow:
        return v.isOpenAt(now);
      case VenueFilter.topRated:
        return v.rating >= 4.0;
      case VenueFilter.parking:
        return v.amenities.hasParking;
      case VenueFilter.showers:
        return v.amenities.hasShowers;
      case VenueFilter.rackets:
        return v.amenities.hasRacketRental;
      case VenueFilter.cafe:
        return v.amenities.hasCafe;
    }
  }
}

extension VenueAvailability on VenueModel {
  /// Whether the venue is open at [time], handling hours that run past
  /// midnight (e.g. 16 → 2) and 24h venues (open == close, or close == 24
  /// with open == 0).
  bool isOpenAt(DateTime time) {
    final h = time.hour;
    final open = openingHour % 24;
    final close = closingHour % 24;
    if (open == close) return true;
    if (close > open) return h >= open && h < close;
    return h >= open || h < close;
  }

  bool get hasLocation => latitude != 0 || longitude != 0;

  String get hoursLabel => '${_fmtHour(openingHour)} – ${_fmtHour(closingHour)}';
}

String _fmtHour(int hour) {
  final h = hour % 24;
  final suffix = h < 12 ? 'AM' : 'PM';
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12 $suffix';
}

List<VenueModel> applyVenueFilters(
  Iterable<VenueModel> venues,
  Set<VenueFilter> filters, {
  DateTime? now,
}) {
  if (filters.isEmpty) return venues.toList();
  final t = now ?? DateTime.now();
  return venues.where((v) => filters.every((f) => f.matches(v, t))).toList();
}

String formatDistance(double km) =>
    km < 1 ? '${(km * 1000).round()} m' : '${km.toStringAsFixed(km < 10 ? 1 : 0)} km';

/// Horizontally scrolling row of filter chips.
class VenueFilterBar extends StatelessWidget {
  final Set<VenueFilter> selected;
  final ValueChanged<VenueFilter> onToggle;
  final EdgeInsetsGeometry padding;

  /// Chips on the map sit over imagery, so they get a solid-ish background.
  final bool overMap;

  const VenueFilterBar({
    super.key,
    required this.selected,
    required this.onToggle,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.overMap = false,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: padding,
        itemCount: VenueFilter.values.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final f = VenueFilter.values[i];
          final isOn = selected.contains(f);
          return _FilterChip(filter: f, isOn: isOn, overMap: overMap, onTap: () => onToggle(f));
        },
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final VenueFilter filter;
  final bool isOn;
  final bool overMap;
  final VoidCallback onTap;

  const _FilterChip({
    required this.filter,
    required this.isOn,
    required this.overMap,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = isOn ? Colors.white : AppColors.textPrimary;
    return Semantics(
      button: true,
      selected: isOn,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: isOn
                ? AppColors.primary
                : (overMap ? Colors.white.withValues(alpha: 0.92) : AppColors.card),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: isOn ? AppColors.primary : AppColors.divider),
            boxShadow: overMap
                ? [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 8, offset: const Offset(0, 2))]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(filter.icon, size: 15, color: isOn ? Colors.white : AppColors.textSecondary),
              const SizedBox(width: 6),
              Text(
                filter.label,
                style: TextStyle(
                  fontSize: 12.5,
                  color: fg,
                  fontWeight: isOn ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
