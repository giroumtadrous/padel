import 'package:flutter_test/flutter_test.dart';
import 'package:padel/features/booking/data/models/booking_model.dart';
import 'package:padel/features/finance/data/models/payout_model.dart';
import 'package:padel/features/finance/domain/venue_ledger.dart';

// Wed 2026-12-02 12:00.
final now = DateTime(2026, 12, 2, 12);

BookingModel booking(
  String id, {
  String venue = 'v1',
  required DateTime start,
  double price = 400,
  int minutes = 60,
  String payment = 'paid',
  BookingStatus status = BookingStatus.upcoming,
}) =>
    BookingModel(
      id: id,
      userId: 'u',
      courtId: 'c',
      venueId: venue,
      venueName: venue,
      courtName: 'Court 1',
      slotIds: const [],
      date: '',
      startTime: start,
      endTime: start.add(Duration(minutes: minutes)),
      durationMinutes: minutes,
      totalPrice: price,
      depositAmount: price / 2 + 15 * minutes / 30,
      cashDueAmount: price / 2,
      appFee: 15 * minutes / 30,
      venueShare: price / 2,
      paymentStatus: payment,
      status: status,
      createdAt: start,
    );

PayoutModel payout(double amount, DateTime at, {String venue = 'v1'}) =>
    PayoutModel(id: 'p$amount', venueId: venue, venueName: venue, amount: amount, method: 'InstaPay', createdAt: at);

void main() {
  group('FinancePeriod', () {
    test('weeks start on Saturday', () {
      final (start, end) = FinancePeriod.thisWeek.range(now);
      expect(start, DateTime(2026, 11, 28)); // Saturday
      expect(end, DateTime(2026, 12, 5));
    });

    test('a Saturday starts its own week', () {
      final (start, _) = FinancePeriod.thisWeek.range(DateTime(2026, 11, 28, 9));
      expect(start, DateTime(2026, 11, 28));
    });

    test('last month wraps across the year', () {
      final (start, end) = FinancePeriod.lastMonth.range(DateTime(2027, 1, 10));
      expect(start, DateTime(2026, 12));
      expect(end, DateTime(2027, 1));
    });
  });

  group('VenueLedger', () {
    List<VenueLedger> build(List<BookingModel> bookings, {List<PayoutModel> payouts = const [], FinancePeriod period = FinancePeriod.allTime}) =>
        VenueLedger.build(
          venueNames: const {'v1': 'Smash', 'v2': 'Maadi'},
          bookings: bookings,
          payouts: payouts,
          period: period,
          now: now,
        );

    test('played games are owed; future games are only "upcoming"', () {
      final l = build([
        booking('played', start: DateTime(2026, 12, 1, 18)),
        booking('future', start: DateTime(2026, 12, 3, 18)),
      ]).firstWhere((l) => l.venueId == 'v1');
      expect(l.earned, 200);
      expect(l.upcoming, 200);
      expect(l.balance, 200);
    });

    test('cancelled, pending and rejected bookings are not owed', () {
      final l = build([
        booking('c', start: DateTime(2026, 12, 1), status: BookingStatus.cancelled),
        booking('p', start: DateTime(2026, 12, 1), payment: 'pending_verification'),
        booking('r', start: DateTime(2026, 12, 1), payment: 'rejected', status: BookingStatus.cancelled),
      ]).firstWhere((l) => l.venueId == 'v1');
      expect(l.earned, 0);
      expect(l.games, 0);
      expect(l.pendingReviews, 1);
    });

    test('payouts reduce the balance; newest payout first', () {
      final l = build(
        [booking('a', start: DateTime(2026, 11, 20)), booking('b', start: DateTime(2026, 11, 21))],
        payouts: [payout(150, DateTime(2026, 11, 25)), payout(100, DateTime(2026, 11, 30))],
      ).firstWhere((l) => l.venueId == 'v1');
      expect(l.earned, 400);
      expect(l.paidOut, 250);
      expect(l.balance, 150);
      expect(l.lastPayout!.amount, 100);
    });

    test('period stats only include games in the period', () {
      final l = build(
        [
          booking('lastMonth', start: DateTime(2026, 11, 10), minutes: 90, price: 600),
          booking('thisMonth', start: DateTime(2026, 12, 1, 20)),
        ],
        period: FinancePeriod.thisMonth,
      ).firstWhere((l) => l.venueId == 'v1');
      expect(l.games, 1);
      expect(l.hours, 1);
      expect(l.courtRevenue, 400);
      expect(l.onlineForVenue, 200);
      expect(l.cashAtVenue, 200);
      expect(l.appFees, 30);
      // All-time balance still includes last month's game.
      expect(l.earned, 500);
    });

    test('venues are separated and sorted by what is owed', () {
      final ledgers = build([
        booking('a', start: DateTime(2026, 12, 1)),
        booking('b', venue: 'v2', start: DateTime(2026, 12, 1), price: 1000),
      ]);
      expect(ledgers.map((l) => l.venueId), ['v2', 'v1']);
      expect(ledgers.first.balance, 500);
    });

    test('totals add up across venues', () {
      final ledgers = build([
        booking('a', start: DateTime(2026, 12, 1)),
        booking('b', venue: 'v2', start: DateTime(2026, 12, 1), price: 1000),
      ], payouts: [payout(600, DateTime(2026, 12, 1), venue: 'v2')]);
      final t = FinanceTotals.of(ledgers);
      expect(t.appFees, 60);
      expect(t.collectedOnline, 760);
      // v2 was overpaid by 100 — that must not hide what v1 is owed.
      expect(t.owedToVenues, 200);
    });
  });
}
