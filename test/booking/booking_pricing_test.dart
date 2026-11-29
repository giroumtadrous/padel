import 'package:flutter_test/flutter_test.dart';
import 'package:padel/features/booking/data/models/booking_model.dart';
import 'package:padel/features/booking/domain/booking_pricing.dart';

void main() {
  group('BookingPricing', () {
    test('1 hour at EGP 400: pay 230 online (200 half + 30 fee), 200 cash', () {
      final p = BookingPricing.calculate(courtPrice: 400, durationMinutes: 60);
      expect(p.appFee, 30);
      expect(p.venueShare, 200);
      expect(p.payOnline, 230);
      expect(p.cashAtVenue, 200);
      expect(p.playerTotal, 430);
    });

    test('fee is EGP 15 per 30-minute slot', () {
      expect(BookingPricing.calculate(courtPrice: 200, durationMinutes: 30).appFee, 15);
      expect(BookingPricing.calculate(courtPrice: 600, durationMinutes: 90).appFee, 45);
      expect(BookingPricing.calculate(courtPrice: 800, durationMinutes: 120).appFee, 60);
    });

    test('odd prices split without losing a piaster', () {
      final p = BookingPricing.calculate(courtPrice: 351, durationMinutes: 60);
      expect(p.venueShare + p.cashAtVenue, 351);
    });
  });

  group('BookingModel shares', () {
    BookingModel booking({double? appFee, double? venueShare, double deposit = 230, double cash = 200}) =>
        BookingModel(
          id: 'b',
          userId: 'u',
          courtId: 'c',
          venueId: 'v',
          venueName: 'V',
          courtName: 'C',
          slotIds: const [],
          date: '2026-12-01',
          startTime: DateTime(2026, 12, 1, 18),
          endTime: DateTime(2026, 12, 1, 19),
          durationMinutes: 60,
          totalPrice: 400,
          depositAmount: deposit,
          cashDueAmount: cash,
          appFee: appFee,
          venueShare: venueShare,
          createdAt: DateTime(2026, 11, 30),
        );

    test('uses stored values on new bookings', () {
      final b = booking(appFee: 30, venueShare: 200);
      expect(b.appFee, 30);
      expect(b.venueShare, 200);
    });

    test('derives them for older bookings (old 20 EGP/hour fee)', () {
      final b = booking(deposit: 220, cash: 200);
      expect(b.venueShare, 200);
      expect(b.appFee, 20);
    });

    test('a booking counts as completed once its start time has passed', () {
      final b = booking(); // starts 2026-12-01 18:00
      expect(b.effectiveStatus(DateTime(2026, 12, 1, 17, 59)), BookingStatus.upcoming);
      expect(b.effectiveStatus(DateTime(2026, 12, 1, 18)), BookingStatus.completed);
      expect(b.copyWith(status: BookingStatus.cancelled).effectiveStatus(DateTime(2027)), BookingStatus.cancelled);
    });

    test('venueShare/appFee survive a JSON round trip', () {
      final b = booking(appFee: 30, venueShare: 200);
      final json = b.toJson();
      expect(json['appFee'], 30);
      expect(json['venueShare'], 200);
    });
  });
}
