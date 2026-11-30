import 'package:padel/features/venues/data/models/venue_model.dart';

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

String formatDistance(double km) =>
    km < 1 ? '${(km * 1000).round()} m' : '${km.toStringAsFixed(km < 10 ? 1 : 0)} km';
