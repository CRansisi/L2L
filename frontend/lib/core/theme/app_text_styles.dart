import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

abstract final class AppTextStyles {
  static TextTheme forBrightness(Brightness brightness) {
    final base = brightness == Brightness.dark
        ? ThemeData.dark().textTheme
        : ThemeData.light().textTheme;
    return GoogleFonts.figtreeTextTheme(base).apply(
      fontFamilyFallback: const ['Noto Sans Sinhala', 'Noto Sans Tamil'],
    );
  }

  static TextStyle? errorText(BuildContext context) => Theme.of(context)
      .textTheme
      .bodySmall
      ?.copyWith(color: Theme.of(context).colorScheme.error);
}
