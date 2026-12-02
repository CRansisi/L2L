import 'app_language.dart';

class UserProfile {
  const UserProfile({
    this.name = '',
    this.phone = '',
    this.photoPath,
    this.preferredLanguage,
    this.contactsAccess = false,
  });

  final String name;
  final String phone;
  final String? photoPath;
  final AppLanguage? preferredLanguage;
  final bool contactsAccess;
}
