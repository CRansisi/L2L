import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/user_profile.dart';

class ProfileNotifier extends Notifier<UserProfile?> {
  @override
  UserProfile? build() => null;

  void updateProfile(UserProfile profile) => state = profile;

  void clear() => state = null;
}

final profileProvider =
    NotifierProvider<ProfileNotifier, UserProfile?>(ProfileNotifier.new);
