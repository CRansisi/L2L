import '../constants/app_limits.dart';
import '../constants/app_strings.dart';

abstract final class Validators {
  static String? name(String value) =>
      value.trim().isEmpty ? AppStrings.invalidName : null;

  static String? phone(String value) {
    return value.length == AppLimits.phoneDigits &&
            RegExp(r'^\d+$').hasMatch(value)
        ? null
        : AppStrings.invalidPhone;
  }

  static String? email(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      return 'Enter your email address';
    }
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(trimmed)
        ? null
        : 'Enter a valid email address';
  }

  static String? otp(String value) =>
      value.length == AppLimits.otpDigits && RegExp(r'^\d+$').hasMatch(value)
          ? null
          : AppStrings.invalidOtp;
}
