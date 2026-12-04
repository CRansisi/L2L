import '../../models/app_language.dart';

abstract final class AppLanguages {
  static const sinhala = AppLanguage(
    code: 'si',
    name: 'Sinhala',
    nativeName: 'සිංහල',
  );
  static const tamil = AppLanguage(
    code: 'ta',
    name: 'Tamil',
    nativeName: 'தமிழ்',
  );
  static const english = AppLanguage(
    code: 'en',
    name: 'English',
    nativeName: 'English',
  );
  static const singlish = AppLanguage(
    code: 'si-Latn',
    name: 'Singlish',
    nativeName: 'Singlish',
  );
  static const tanglish = AppLanguage(
    code: 'ta-Latn',
    name: 'Tanglish',
    nativeName: 'Tanglish',
  );

  static const supported = [sinhala, tamil, english, singlish, tanglish];

  static AppLanguage? byCode(String? code) {
    for (final language in supported) {
      if (language.code == code) {
        return language;
      }
    }
    return null;
  }
}
