import 'package:flutter/material.dart';

abstract final class AppColors {
  // Link2Lanka teal & light-blue palette
  static const primaryBackground = Color(0xFFCFE3E7);
  static const mainSurface = Color(0xFFFFFFFF);
  static const secondarySurface = Color(0xFFE8F3F5);
  static const primary = Color(0xFF0B7285);
  static const primaryDeep = Color(0xFF08505E);
  static const accent = Color(0xFF14B8C4);
  static const textPrimary = Color(0xFF0C2A31);
  static const textSecondary = Color(0xFF527179);
  static const chatBackground = Color(0xFFE6F1F3);
  static const outgoingLight = Color(0xFFCDEEF2);
  static const incomingLight = Color(0xFFFFFFFF);
  static const error = Color(0xFFB42318);

  // Supporting neutral / status tokens
  static const border = Color(0xFFD5E6EA);
  static const divider = Color(0xFFE3EFF2);
  static const warningBackground = Color(0xFFFFF4D6);
  static const warningText = Color(0xFF6B4A00);
  static const star = Color(0xFFF59E0B);

  // Legacy aliases & dark mode tokens
  static const lightBackground = secondarySurface;
  static const lightSurface = mainSurface;
  static const darkBackground = Color(0xFF041216);
  static const darkSurface = Color(0xFF0D2830);
  static const darkPrimary = Color(0xFF2BB5C7);
  static const outgoingDark = Color(0xFF0E4A56);
  static const incomingDark = Color(0xFF11303A);
}
