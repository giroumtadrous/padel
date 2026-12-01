import 'package:flutter_test/flutter_test.dart';
import 'package:padel/features/booking/data/models/booking_model.dart';
import 'package:padel/features/booking/domain/booking_pricing.dart';
import 'package:padel/features/discounts/data/models/discount_code.dart';

DiscountCode code({
  String type = DiscountCode.percent,
  double value = 20,
  int? maxUses,
  int used = 0,
  DateTime? expires,
  List<String> venues = const [],
  bool active = true,
}) =>
    DiscountCode(
      code: 'WELCOME20',
      type: type,
      value: value,
      maxUses: maxUses,
      usedCount: used,
      expiresAt: expires,
      venueIds: venues,
      active: active,
      createdAt: DateTime(2026),
    );

void main() {
  final now = DateTime(2026, 12, 1, 18);

  test('normalize: trims, capitals, no spaces', () {
    expect(DiscountCode.normalize('  welcome 20 '), 'WELCOME20');
  });

  test('percentage comes off the in-app payment', () {
    // Court 400 for 1 h → 200 venue half + 30 fee = 230 in the app.
    final p = BookingPricing.calculate(courtPrice: 400, durationMinutes: 60);
    final d = code(value: 20).discountOn(p.payOnline);
    expect(d, 46);
    expect(p.payOnlineAfter(d), 184);
    expect(p.venueShare, 200); // the venue still gets its full half
  });

  test('fixed amount, never more than what is paid in the app', () {
    expect(code(type: DiscountCode.fixed, value: 50).discountOn(230), 50);
    expect(code(type: DiscountCode.fixed, value: 500).discountOn(230), 230);
    expect(code(value: 100).discountOn(230), 230);
    expect(BookingPricing.calculate(courtPrice: 400, durationMinutes: 60).payOnlineAfter(230), 0);
  });

  test('labels', () {
    expect(code(value: 20).label, '20% off');
    expect(code(type: DiscountCode.fixed, value: 50).label, 'EGP 50 off');
  });

  test('problemFor: active, expiry, uses and venues', () {
    expect(code().problemFor('v1', now), isNull);
    expect(code(active: false).problemFor('v1', now), contains('no longer active'));
    expect(code(expires: now.subtract(const Duration(minutes: 1))).problemFor('v1', now), contains('expired'));
    expect(code(expires: now.add(const Duration(days: 1))).problemFor('v1', now), isNull);
    expect(code(maxUses: 5, used: 5).problemFor('v1', now), contains('fully used'));
    expect(code(maxUses: 5, used: 4).problemFor('v1', now), isNull);
    expect(code(venues: ['v2']).problemFor('v1', now), contains("doesn't work"));
    expect(code(venues: ['v1', 'v2']).problemFor('v1', now), isNull);
  });

  test('Malaaby earning is its fee minus the discount it paid for', () {
    final b = BookingModel(
      id: 'b',
      userId: 'u',
      courtId: 'c',
      venueId: 'v1',
      venueName: '',
      courtName: '',
      slotIds: const [],
      date: '',
      startTime: now,
      endTime: now,
      durationMinutes: 60,
      totalPrice: 400,
      depositAmount: 184,
      cashDueAmount: 200,
      appFee: 30,
      venueShare: 200,
      discountCode: 'WELCOME20',
      discountAmount: 46,
      createdAt: now,
    );
    expect(b.venueShare, 200);
    expect(b.malaabyEarning, -16);
    final json = b.toJson();
    expect(json['discountCode'], 'WELCOME20');
    expect(json['discountAmount'], 46);
  });
}
