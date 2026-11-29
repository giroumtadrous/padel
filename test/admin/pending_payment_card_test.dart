import 'package:flutter_test/flutter_test.dart';
import 'package:padel/core/constants/app_constants.dart';
import 'package:padel/features/admin/presentation/widgets/pending_payment_card.dart';

void main() {
  final now = DateTime(2026, 12, 1, 12);

  test('urgency label rounds sensibly and flags games within 6 hours', () {
    expect(gameUrgency(now.add(const Duration(minutes: 40)), now), ('Game in 40 min', true));
    expect(gameUrgency(now.add(const Duration(hours: 2, minutes: 59)), now), ('Game in 3 h', true));
    expect(gameUrgency(now.add(const Duration(hours: 10)), now), ('Game in 10 h', false));
    expect(gameUrgency(now.add(const Duration(days: 2)) .subtract(const Duration(seconds: 8)), now), ('Game in 2 days', false));
    expect(gameUrgency(now.subtract(const Duration(minutes: 5)), now), ('Game already started', true));
  });

  test('payment methods have readable names', () {
    expect(paymentMethodLabel(AppConstants.paymentVodafone), 'Mobile wallet');
    expect(paymentMethodLabel(AppConstants.paymentInstaPay), 'InstaPay');
    expect(paymentMethodLabel('something_new'), 'something_new');
  });
}
