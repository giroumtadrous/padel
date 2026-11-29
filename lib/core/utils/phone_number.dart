/// Phone number helpers.
///
/// Users can type their number however they're used to and we turn it into
/// the international (E.164) form Firebase needs. All of these become
/// `+201012345678`:
///
///   01012345678 · 1012345678 · +201012345678 · 201012345678
///   00201012345678 · +20 010 1234 5678 · 010-1234-5678 · ٠١٠١٢٣٤٥٦٧٨
class PhoneNumber {
  PhoneNumber._();

  static const egyptCode = '20';

  /// Egyptian mobile numbers: 10, 11, 12 or 15 followed by 8 digits.
  static final _egyptMobile = RegExp(r'^1[0125]\d{8}$');

  /// Returns the number in `+<country><number>` form, or `null` if it can't
  /// be a valid number. Numbers without a country code are treated as
  /// Egyptian.
  static String? normalize(String? input) {
    if (input == null) return null;
    final s = _westernDigits(input.trim());
    if (s.isEmpty) return null;

    final hasPlus = s.startsWith('+');
    var digits = s.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return null;

    if (!hasPlus && digits.startsWith('00')) {
      // 00 is the international dialling prefix: 0020… → 20…
      digits = digits.substring(2);
    } else if (!hasPlus && !digits.startsWith(egyptCode)) {
      // Local Egyptian number: 010… or 10… → 2010…
      digits = egyptCode + (digits.startsWith('0') ? digits.substring(1) : digits);
    }
    // Otherwise it already starts with a country code (2010…, +2010…).

    if (digits.startsWith(egyptCode)) {
      var national = digits.substring(egyptCode.length);
      // People often keep the local 0 after the country code: +20 010… → +20 10…
      if (national.startsWith('0')) national = national.substring(1);
      if (!_egyptMobile.hasMatch(national)) return null;
      return '+$egyptCode$national';
    }

    // Other countries: accept any plausible E.164 number.
    if (digits.length < 8 || digits.length > 15) return null;
    return '+$digits';
  }

  /// Form-field validator. Returns an error message, or `null` if valid.
  static String? validate(String? input, {bool required = true}) {
    if (input == null || input.trim().isEmpty) {
      return required ? 'Phone number is required' : null;
    }
    if (normalize(input) == null) {
      return 'Enter a valid mobile number, e.g. 01012345678';
    }
    return null;
  }

  /// Converts Arabic-Indic (٠-٩) and Eastern Arabic/Persian (۰-۹) digits to
  /// 0-9 so numbers typed on an Arabic keyboard work too.
  static String _westernDigits(String s) {
    final buffer = StringBuffer();
    for (final rune in s.runes) {
      if (rune >= 0x0660 && rune <= 0x0669) {
        buffer.writeCharCode(0x30 + rune - 0x0660);
      } else if (rune >= 0x06F0 && rune <= 0x06F9) {
        buffer.writeCharCode(0x30 + rune - 0x06F0);
      } else {
        buffer.writeCharCode(rune);
      }
    }
    return buffer.toString();
  }
}
