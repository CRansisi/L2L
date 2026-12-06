import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/phone_countries.dart';
import '../../models/user_profile.dart';
import '../../providers/backend_providers.dart';
import '../../providers/chats_provider.dart';
import '../../providers/profile_provider.dart';
import '../../shared/widgets/primary_button.dart';
import '../../shared/widgets/switch_tile.dart';

class ChangeNumberConfirmScreen extends ConsumerStatefulWidget {
  const ChangeNumberConfirmScreen({required this.newPhoneE164, super.key});

  final String newPhoneE164;

  @override
  ConsumerState<ChangeNumberConfirmScreen> createState() =>
      _ChangeNumberConfirmScreenState();
}

class _ChangeNumberConfirmScreenState
    extends ConsumerState<ChangeNumberConfirmScreen> {
  bool _shareWithContacts = true;
  bool _updating = false;
  String? _error;

  Future<void> _done() async {
    if (_updating) {
      return;
    }
    setState(() {
      _updating = true;
      _error = null;
    });

    final repo = ref.read(repositoryProvider);
    if (repo != null && repo.isSignedIn) {
      try {
        await repo.changePhoneNumber(
          newPhoneE164: widget.newPhoneE164,
          shareWithContacts: _shareWithContacts,
        );
      } catch (_) {
        if (mounted) {
          setState(() {
            _updating = false;
            _error = AppStrings.phoneUpdateFailed;
          });
        }
        return;
      }
    }

    if (!mounted) {
      return;
    }
      final existing = ref.read(profileProvider) ?? const UserProfile();
    ref.read(profileProvider.notifier).updateProfile(
          UserProfile(
            name: existing.name,
            phone: widget.newPhoneE164,
            photoPath: existing.photoPath,
            preferredLanguage: existing.preferredLanguage,
            contactsAccess: existing.contactsAccess,
          ),
        );
    await ref.read(chatsProvider.notifier).refresh();
    if (!mounted) {
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Phone number changed successfully.'),
        duration: Duration(seconds: 3),
      ),
    );

    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go(RouteNames.home);
      return;
    }

    final nav = Navigator.of(context);
    nav.popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final formatted = PhoneCountries.formatDisplay(widget.newPhoneE164);

    return Scaffold(
      backgroundColor: AppColors.mainSurface,
      appBar: AppBar(title: const Text(AppStrings.changeNumber)),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  const SizedBox(height: 12),
                  Center(
                    child: Container(
                      width: 76,
                      height: 76,
                      decoration: const BoxDecoration(
                        color: AppColors.secondarySurface,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.verified_user_outlined,
                        color: AppColors.primary,
                        size: 38,
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    AppStrings.aboutToChangeNumber
                        .replaceFirst('{phone}', formatted),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 24),
                  Material(
                    color: AppColors.secondarySurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: const BorderSide(color: AppColors.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      child: SwitchTile(
                        title: AppStrings.shareNewNumber,
                        subtitle:
                            'Notify your personal chats and groups about your new number.',
                        value: _shareWithContacts,
                        onChanged: _updating
                            ? (_) {}
                            : (v) => setState(() => _shareWithContacts = v),
                      ),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.error.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppColors.error.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Text(
                        _error!,
                        style: AppTextStyles.errorText(context),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: PrimaryButton(
                label: _updating ? AppStrings.updating : AppStrings.done,
                onPressed: _updating ? null : _done,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
