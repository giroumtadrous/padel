import 'package:padel/core/constants/app_constants.dart';

/// How a booking's money is split. Single source of truth for the booking
/// screen, the saved booking and the finance dashboards.
///
///   • The player pays **online** (in the app): half the court price plus
///     Malaaby's fee of [AppConstants.appFeePerSlot] per 30-minute slot.
///   • The player pays the **other half in cash** at the venue.
///   • Malaaby keeps the fee and later pays the venue the half it collected
///     online ([venueShare]).
class BookingPricing {
  /// Full court price (what the venue charges for the time booked).
  final double courtPrice;

  /// Malaaby's booking fee — kept by the app.
  final double appFee;

  /// Half the court price, collected online and owed to the venue.
  final double venueShare;

  /// The other half, paid by the player in cash at the venue.
  final double cashAtVenue;

  const BookingPricing._({
    required this.courtPrice,
    required this.appFee,
    required this.venueShare,
    required this.cashAtVenue,
  });

  factory BookingPricing.calculate({
    required double courtPrice,
    required int durationMinutes,
  }) {
    final slots = durationMinutes / AppConstants.slotMinutes;
    final half = _round(courtPrice / 2);
    return BookingPricing._(
      courtPrice: courtPrice,
      appFee: _round(AppConstants.appFeePerSlot * slots),
      venueShare: half,
      cashAtVenue: _round(courtPrice - half),
    );
  }

  /// What the player pays in the app now (stored as `depositAmount`).
  double get payOnline => venueShare + appFee;

  /// Everything the player pays in total (online + cash).
  double get playerTotal => payOnline + cashAtVenue;

  /// What the player pays in the app after a discount of [discount].
  double payOnlineAfter(double discount) {
    final v = payOnline - discount;
    return v <= 0 ? 0 : _round(v);
  }

  static double _round(double v) => (v * 100).roundToDouble() / 100;
}
