import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/validators.dart';
import '../../models/app_language.dart';
import '../../models/user_profile.dart';
import '../../providers/backend_providers.dart';
import '../../providers/chats_provider.dart';
import '../../providers/onboarding_provider.dart';
import '../../providers/profile_provider.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/language_selector.dart';
import '../../shared/widgets/primary_button.dart';
import '../../shared/widgets/switch_tile.dart';

class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key});

  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends ConsumerState<AccountScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _picker = ImagePicker();
  String? _photoPath;
  bool _contactsAccess = false;
  AppLanguage? _language;
  String? _permissionError;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(profileProvider) ?? const UserProfile();
    _nameController.text = profile.name;
    _phoneController.text = profile.phone;
    _photoPath = profile.photoPath;
    _contactsAccess = profile.contactsAccess;
    _language = profile.preferredLanguage;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _changePhoto() async {
    try {
      final photo = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 88,
      );
      if (photo != null && mounted) {
        setState(() => _photoPath = photo.path);
      }
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text(AppStrings.photoError)),
        );
      }
    }
  }

  Future<void> _setContactsAccess(bool value) async {
    if (!value) {
      setState(() => _contactsAccess = false);
      return;
    }
    PermissionStatus status;
    try {
      status = await Permission.contacts.request();
    } on PlatformException {
      if (mounted) {
        setState(() => _permissionError = AppStrings.permissionError);
      }
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _contactsAccess = status.isGranted || status.isLimited;
      _permissionError = _contactsAccess ? null : AppStrings.contactsDenied;
    });
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final repo = ref.read(repositoryProvider);
    if (repo != null && repo.isSignedIn) {
      try {
        await repo.updateProfile(
          name: _nameController.text.trim(),
          languageCode: _language?.code,
        );
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text(AppStrings.actionFailed)),
          );
        }
        return;
      }
    }
    if (!mounted) {
      return;
    }
    ref.read(profileProvider.notifier).updateProfile(
          UserProfile(
            name: _nameController.text.trim(),
            phone: _phoneController.text,
            photoPath: _photoPath,
            preferredLanguage: _language,
            contactsAccess: _contactsAccess,
          ),
        );
    // Existing messages are re-translated lazily into the new language.
    ref.invalidate(chatsProvider);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text(AppStrings.saved)),
    );
  }

  Future<void> _logOut() async {
    final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text(AppStrings.logOut),
            content: const Text(AppStrings.logOutConfirm),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text(AppStrings.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text(AppStrings.logOut),
              ),
            ],
          ),
        ) ??
        false;
    if (confirmed && mounted) {
      final repo = ref.read(repositoryProvider);
      try {
        await repo?.signOut();
      } catch (_) {
        // Local state is cleared below regardless.
      }
      if (!mounted) {
        return;
      }
      ref.read(onboardingProvider.notifier).reset();
      ref.read(profileProvider.notifier).clear();
      context.go(RouteNames.splash);
    }
  }

  @override
  Widget build(BuildContext context) {
    final language = _language;
    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.account)),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Center(
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 48,
                      backgroundImage: _photoPath == null
                          ? null
                          : FileImage(File(_photoPath!)),
                      child: _photoPath == null
                          ? const Icon(Icons.person_outline, size: 40)
                          : null,
                    ),
                    TextButton(
                      onPressed: _changePhoto,
                      style: const ButtonStyle(
                        minimumSize: WidgetStatePropertyAll(Size.fromHeight(48)),
                      ),
                      child: const Text(AppStrings.changePhoto),
                    ),
                    if (_photoPath != null)
                      TextButton(
                        onPressed: () => setState(() => _photoPath = null),
                        style: const ButtonStyle(
                          minimumSize:
                              WidgetStatePropertyAll(Size.fromHeight(48)),
                        ),
                        child: const Text(AppStrings.removePhoto),
                      ),
                  ],
                ),
              ),
              AppTextField(
                controller: _nameController,
                label: AppStrings.name,
                validator: (value) => Validators.name(value ?? ''),
              ),
              const SizedBox(height: 16),
              AppTextField(
                controller: _phoneController,
                label: AppStrings.phoneNumber,
                readOnly: true,
              ),
              const SizedBox(height: 16),
              LanguageSelector(
                value: language,
                asDropdown: true,
                onChanged: (value) => setState(() => _language = value),
              ),
              const SizedBox(height: 12),
              SwitchTile(
                title: AppStrings.contactsAccess,
                value: _contactsAccess,
                onChanged: _setContactsAccess,
              ),
              if (_permissionError != null)
                Text(
                  _permissionError!,
                  style: AppTextStyles.errorText(context),
                ),
              const SizedBox(height: 12),
              PrimaryButton(label: AppStrings.save, onPressed: _save),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: _logOut,
                style: const ButtonStyle(
                  minimumSize: WidgetStatePropertyAll(Size.fromHeight(48)),
                ),
                child: const Text(AppStrings.logOut),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
