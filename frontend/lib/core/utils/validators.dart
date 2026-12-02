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

  static String? otp(String value) =>
      value.length == AppLimits.otpDigits && RegExp(r'^\d+$').hasMatch(value)
          ? null
          : AppStrings.invalidOtp;
}
