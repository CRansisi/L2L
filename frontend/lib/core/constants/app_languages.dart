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

  static const supported = [sinhala, tamil, singlish, tanglish];
}
