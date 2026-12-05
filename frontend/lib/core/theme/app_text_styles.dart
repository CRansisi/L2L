import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';

abstract final class AppTextStyles {
  static TextTheme forBrightness(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final base = isDark
        ? ThemeData.dark().textTheme
        : ThemeData.light().textTheme;
    final figtree = GoogleFonts.figtreeTextTheme(base);

    final primaryColor = isDark ? Colors.white : AppColors.textPrimary;
    final secondaryColor = isDark ? Colors.white70 : AppColors.textSecondary;

    final sinhalaFamily = GoogleFonts.notoSansSinhala().fontFamily;
    final tamilFamily = GoogleFonts.notoSansTamil().fontFamily;
    final fallbacks = <String>[
      if (sinhalaFamily != null) sinhalaFamily,
      if (tamilFamily != null) tamilFamily,
      'Noto Sans Sinhala',
      'Noto Sans Tamil',
    ];

    TextStyle? styleWith(TextStyle? style, {Color? color, FontWeight? weight}) {
      return style?.copyWith(
        color: color,
        fontWeight: weight,
        fontFamilyFallback: fallbacks,
      );
    }

    return figtree.copyWith(
      headlineLarge: styleWith(figtree.headlineLarge, color: primaryColor, weight: FontWeight.w700),
      headlineMedium: styleWith(figtree.headlineMedium, color: primaryColor, weight: FontWeight.w700),
      headlineSmall: styleWith(figtree.headlineSmall, color: primaryColor, weight: FontWeight.w600),
      titleLarge: styleWith(figtree.titleLarge, color: primaryColor, weight: FontWeight.w600),
      titleMedium: styleWith(figtree.titleMedium, color: primaryColor, weight: FontWeight.w600),
      titleSmall: styleWith(figtree.titleSmall, color: primaryColor, weight: FontWeight.w600),
      bodyLarge: styleWith(figtree.bodyLarge, color: primaryColor),
      bodyMedium: styleWith(figtree.bodyMedium, color: primaryColor),
      bodySmall: styleWith(figtree.bodySmall, color: secondaryColor),
      labelLarge: styleWith(figtree.labelLarge, color: primaryColor, weight: FontWeight.w600),
      labelMedium: styleWith(figtree.labelMedium, color: secondaryColor),
      labelSmall: styleWith(figtree.labelSmall, color: secondaryColor),
    );
  }

  static TextStyle? errorText(BuildContext context) => Theme.of(context)
      .textTheme
      .bodySmall
      ?.copyWith(color: Theme.of(context).colorScheme.error);
}
