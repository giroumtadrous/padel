import 'package:padel/core/constants/app_constants.dart';
import 'package:padel/features/booking/data/models/booking_model.dart';
import 'package:padel/features/finance/data/models/payout_model.dart';

/// Reporting periods for the finance dashboards. Weeks start on Saturday
/// (the Egyptian work week).
enum FinancePeriod {
  thisWeek('This week'),
  thisMonth('This month'),
  lastMonth('Last month'),
  allTime('All time');

  final String label;
  const FinancePeriod(this.label);

  /// [start, end) for this period relative to [now]; null = unbounded.
  (DateTime?, DateTime?) range(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    switch (this) {
      case FinancePeriod.thisWeek:
        // DateTime.saturday == 6; days since the last Saturday.
        final sinceSaturday = (today.weekday - DateTime.saturday) % 7;
        final start = today.subtract(Duration(days: sinceSaturday));
        return (start, start.add(const Duration(days: 7)));
      case FinancePeriod.thisMonth:
        return (DateTime(now.year, now.month), DateTime(now.year, now.month + 1));
      case FinancePeriod.lastMonth:
        return (DateTime(now.year, now.month - 1), DateTime(now.year, now.month));
      case FinancePeriod.allTime:
        return (null, null);
    }
  }

  bool contains(DateTime t, DateTime now) {
    final (start, end) = range(now);
    return (start == null || !t.isBefore(start)) && (end == null || t.isBefore(end));
  }
}

/// A booking counts toward what Malaaby owes the venue when its online
/// payment was actually received and it wasn't cancelled.
bool countsTowardVenue(BookingModel b) =>
    b.paymentStatus == AppConstants.paymentPaid && b.status != BookingStatus.cancelled;

/// Money owed for a game becomes due once the game has started.
bool isPlayed(BookingModel b, DateTime now) => !b.startTime.isAfter(now);

/// Everything the dashboards show for one venue.
class VenueLedger {
  final String venueId;
  final String venueName;

  // ── Selected period (by game date) ──
  int games = 0;
  double hours = 0;
  double courtRevenue = 0;
  double onlineForVenue = 0; // half price collected by Malaaby for the venue
  double cashAtVenue = 0; // half price the venue collects itself
  double appFees = 0; // Malaaby's fees, minus discounts it paid for
  double payoutsInPeriod = 0;
  final List<BookingModel> periodBookings = [];

  // ── All time ──
  double earned = 0; // venue share of games already played
  double upcoming = 0; // venue share of games not played yet
  double paidOut = 0;
  int pendingReviews = 0; // deposits waiting for approval
  final List<PayoutModel> payouts = [];

  VenueLedger(this.venueId, this.venueName);

  /// What Malaaby still has to pay this venue.
  double get balance => earned - paidOut;

  PayoutModel? get lastPayout => payouts.isEmpty ? null : payouts.first;

  /// Builds a ledger per venue. [venueNames] decides which venues appear
  /// (venues with no activity still get an empty ledger).
  static List<VenueLedger> build({
    required Map<String, String> venueNames,
    required List<BookingModel> bookings,
    required List<PayoutModel> payouts,
    required FinancePeriod period,
    required DateTime now,
  }) {
    final ledgers = {
      for (final e in venueNames.entries) e.key: VenueLedger(e.key, e.value),
    };

    for (final b in bookings) {
      final l = ledgers[b.venueId];
      if (l == null) continue;

      if (b.paymentStatus == AppConstants.paymentPending &&
          b.status != BookingStatus.cancelled) {
        l.pendingReviews++;
      }
      if (!countsTowardVenue(b)) continue;

      if (isPlayed(b, now)) {
        l.earned += b.venueShare;
      } else {
        l.upcoming += b.venueShare;
      }

      if (period.contains(b.startTime, now)) {
        l.games++;
        l.hours += b.durationMinutes / 60;
        l.courtRevenue += b.totalPrice;
        l.onlineForVenue += b.venueShare;
        l.cashAtVenue += b.cashDueAmount;
        l.appFees += b.malaabyEarning;
        l.periodBookings.add(b);
      }
    }

    final sortedPayouts = [...payouts]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    for (final p in sortedPayouts) {
      final l = ledgers[p.venueId];
      if (l == null) continue;
      l.paidOut += p.amount;
      l.payouts.add(p);
      if (period.contains(p.createdAt, now)) l.payoutsInPeriod += p.amount;
    }

    for (final l in ledgers.values) {
      l.periodBookings.sort((a, b) => b.startTime.compareTo(a.startTime));
    }
    return ledgers.values.toList()..sort((a, b) => b.balance.compareTo(a.balance));
  }
}

/// Totals across venues (admin dashboard).
class FinanceTotals {
  final double owedToVenues; // sum of positive balances
  final double upcoming;
  final double appFees;
  final double collectedOnline; // venue share + fees, in period
  final double onlineForVenues;
  final double payoutsInPeriod;
  final int games;
  final int pendingReviews;

  FinanceTotals.of(List<VenueLedger> ledgers)
      : owedToVenues = ledgers.fold(0.0, (s, l) => s + (l.balance > 0 ? l.balance : 0)),
        upcoming = ledgers.fold(0.0, (s, l) => s + l.upcoming),
        appFees = ledgers.fold(0.0, (s, l) => s + l.appFees),
        collectedOnline = ledgers.fold(0.0, (s, l) => s + l.onlineForVenue + l.appFees), // after discounts
        onlineForVenues = ledgers.fold(0.0, (s, l) => s + l.onlineForVenue),
        payoutsInPeriod = ledgers.fold(0.0, (s, l) => s + l.payoutsInPeriod),
        games = ledgers.fold(0, (s, l) => s + l.games),
        pendingReviews = ledgers.fold(0, (s, l) => s + l.pendingReviews);
}
