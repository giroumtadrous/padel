import 'package:flutter_test/flutter_test.dart';
import 'package:padel/core/utils/phone_number.dart';

void main() {
  group('PhoneNumber.normalize', () {
    const expected = '+201012345678';

    for (final input in [
      '01012345678',
      '1012345678',
      '+201012345678',
      '201012345678',
      '00201012345678',
      '+2001012345678',
      '+20 010 1234 5678',
      '010-1234-5678',
      '(010) 1234 5678',
      ' 01012345678 ',
      '٠١٠١٢٣٤٥٦٧٨',
      '۰۱۰۱۲۳۴۵۶۷۸',
      '+٢٠١٠١٢٣٤٥٦٧٨',
    ]) {
      test('"$input" -> $expected', () {
        expect(PhoneNumber.normalize(input), expected);
      });
    }

    test('all Egyptian mobile prefixes are accepted', () {
      expect(PhoneNumber.normalize('01112345678'), '+201112345678');
      expect(PhoneNumber.normalize('01212345678'), '+201212345678');
      expect(PhoneNumber.normalize('01512345678'), '+201512345678');
    });

    test('rejects invalid Egyptian numbers', () {
      expect(PhoneNumber.normalize(''), isNull);
      expect(PhoneNumber.normalize('abc'), isNull);
      expect(PhoneNumber.normalize('0101234567'), isNull); // too short
      expect(PhoneNumber.normalize('010123456789'), isNull); // too long
      expect(PhoneNumber.normalize('01312345678'), isNull); // not a mobile prefix
      expect(PhoneNumber.normalize('0223456789'), isNull); // Cairo landline
    });

    test('keeps other countries in international form', () {
      expect(PhoneNumber.normalize('+44 7911 123456'), '+447911123456');
      expect(PhoneNumber.normalize('00966501234567'), '+966501234567');
    });
  });

  group('PhoneNumber.validate', () {
    test('required / invalid / valid', () {
      expect(PhoneNumber.validate(''), 'Phone number is required');
      expect(PhoneNumber.validate('123'), isNotNull);
      expect(PhoneNumber.validate('01012345678'), isNull);
    });
  });
}
