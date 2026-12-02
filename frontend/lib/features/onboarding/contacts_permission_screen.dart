import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_text_styles.dart';
import '../../models/user_profile.dart';
import '../../providers/onboarding_provider.dart';
import '../../providers/profile_provider.dart';
import '../../shared/widgets/primary_button.dart';

class ContactsPermissionScreen extends ConsumerStatefulWidget {
  const ContactsPermissionScreen({super.key});

  @override
  ConsumerState<ContactsPermissionScreen> createState() =>
      _ContactsPermissionScreenState();
}

class _ContactsPermissionScreenState
    extends ConsumerState<ContactsPermissionScreen> {
  String? _error;

  Future<void> _requestPermission() async {
    PermissionStatus status;
    try {
      status = await Permission.contacts.request();
    } on PlatformException {
      if (mounted) {
        setState(() => _error = AppStrings.permissionError);
      }
      return;
    }
    if (!mounted) {
      return;
    }
    if (status.isGranted || status.isLimited) {
      _complete(contactsAccess: true);
    } else {
      setState(() => _error = AppStrings.contactsDenied);
    }
  }

  void _complete({required bool contactsAccess}) {
    final profile = ref.read(profileProvider) ?? const UserProfile();
    ref.read(profileProvider.notifier).updateProfile(
          UserProfile(
            name: profile.name,
            phone: profile.phone,
            photoPath: profile.photoPath,
            preferredLanguage: profile.preferredLanguage,
            contactsAccess: contactsAccess,
          ),
        );
    ref.read(onboardingProvider.notifier).complete();
    context.go(RouteNames.home);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.contactsPermissionTitle)),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.people_outline,
                size: 72,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 20),
              Text(
                AppStrings.contactsPermissionBody,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: AppTextStyles.errorText(context),
                ),
              ],
              const SizedBox(height: 24),
              PrimaryButton(
                label: AppStrings.allow,
                onPressed: _requestPermission,
              ),
              TextButton(
                onPressed: () => _complete(contactsAccess: false),
                style: const ButtonStyle(
                  minimumSize: WidgetStatePropertyAll(Size.fromHeight(48)),
                ),
                child: const Text(AppStrings.notNow),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
