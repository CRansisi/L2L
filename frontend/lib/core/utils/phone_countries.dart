class CountryDialCode {
  const CountryDialCode({
    required this.name,
    required this.code,
    required this.dialCode,
    this.minDigits = 7,
    this.maxDigits = 12,
  });

  final String name;
  final String code;
  final String dialCode;
  final int minDigits;
  final int maxDigits;

  String get displayLabel => '$name ($dialCode)';
}

abstract final class PhoneCountries {
  static const sriLanka = CountryDialCode(
    name: 'Sri Lanka',
    code: 'LK',
    dialCode: '+94',
    minDigits: 9,
    maxDigits: 9,
  );

  static const supported = <CountryDialCode>[
    sriLanka,
    CountryDialCode(name: 'India', code: 'IN', dialCode: '+91', minDigits: 10, maxDigits: 10),
    CountryDialCode(name: 'United Kingdom', code: 'GB', dialCode: '+44', minDigits: 9, maxDigits: 11),
    CountryDialCode(name: 'United States', code: 'US', dialCode: '+1', minDigits: 10, maxDigits: 10),
    CountryDialCode(name: 'Australia', code: 'AU', dialCode: '+61', minDigits: 9, maxDigits: 9),
    CountryDialCode(name: 'Singapore', code: 'SG', dialCode: '+65', minDigits: 8, maxDigits: 8),
    CountryDialCode(name: 'United Arab Emirates', code: 'AE', dialCode: '+971', minDigits: 9, maxDigits: 9),
    CountryDialCode(name: 'Canada', code: 'CA', dialCode: '+1', minDigits: 10, maxDigits: 10),
  ];

  /// Converts a stored phone string into normalized E.164 format (e.g. +94771234567).
  static String toE164(String rawPhone) {
    final trimmed = rawPhone.trim();
    if (trimmed.isEmpty) {
      return '';
    }
    final digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) {
      return '';
    }
    if (trimmed.startsWith('+')) {
      return '+$digits';
    }
    // Legacy 9-digit local Sri Lanka numbers are stored without +94.
    if (digits.length == 9) {
      return '+94$digits';
    }
    if (digits.length == 10 && digits.startsWith('0')) {
      return '+94${digits.substring(1)}';
    }
    return '+$digits';
  }

  /// Splits an existing phone string into (CountryDialCode, localDigits).
  static (CountryDialCode, String) splitPhone(String rawPhone) {
    final e164 = toE164(rawPhone);
    if (e164.isEmpty) {
      return (sriLanka, '');
    }
    // Match longest dial code first so +971 matches before +9...
    final sorted = List<CountryDialCode>.from(supported)
      ..sort((a, b) => b.dialCode.length.compareTo(a.dialCode.length));
    for (final country in sorted) {
      if (e164.startsWith(country.dialCode)) {
        return (country, e164.substring(country.dialCode.length));
      }
    }
    return (sriLanka, e164.replaceFirst('+', ''));
  }

  /// Formats a phone string nicely with a space after its country code.
  static String formatDisplay(String rawPhone) {
    final e164 = toE164(rawPhone);
    if (e164.isEmpty) {
      return '';
    }
    final (country, local) = splitPhone(e164);
    if (e164.startsWith(country.dialCode) && local.isNotEmpty) {
      return '${country.dialCode} $local';
    }
    return e164;
  }

  static String? validateNumber(CountryDialCode country, String rawInput) {
    final digits = rawInput.trim().replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) {
      return 'Enter a phone number.';
    }
    if (digits.length < country.minDigits || digits.length > country.maxDigits) {
      if (country.minDigits == country.maxDigits) {
        return 'Enter a valid ${country.minDigits}-digit number for ${country.name}.';
      }
      return 'Enter a valid ${country.minDigits}-${country.maxDigits} digit number for ${country.name}.';
    }
    return null;
  }
}
