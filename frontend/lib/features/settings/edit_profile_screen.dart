import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/phone_countries.dart';
import '../../core/utils/validators.dart';
import '../../models/app_language.dart';
import '../../models/user_profile.dart';
import '../../providers/backend_providers.dart';
import '../../providers/chats_provider.dart';
import '../../providers/onboarding_provider.dart';
import '../../providers/profile_provider.dart';
import '../../shared/widgets/app_avatar.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/language_selector.dart';
import '../../shared/widgets/primary_button.dart';
import 'profile_photo_picker.dart';

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _picker = ImagePicker();

  String? _photoPath;
  AppLanguage? _language;
  bool _contactsAccess = false;
  bool _saving = false;

  // Baseline values used to show Save Changes only when edits exist.
  late String _initialName;
  AppLanguage? _initialLanguage;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(profileProvider) ?? const UserProfile();
    _applyBaseline(profile);
    _nameController.addListener(_onFormChanged);
  }

  void _applyBaseline(UserProfile profile) {
    _initialName = profile.name.trim();
    _initialLanguage = profile.preferredLanguage;

    _nameController.text = profile.name;
    _photoPath = profile.photoPath;
    _language = profile.preferredLanguage;
    _contactsAccess = profile.contactsAccess;
  }

  void _onFormChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  bool get _hasChanges {
    final currentName = _nameController.text.trim();
    return currentName != _initialName ||
        _language?.code != _initialLanguage?.code;
  }

  @override
  void dispose() {
    _nameController.removeListener(_onFormChanged);
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _openCamera() async {
    final cropped = await pickAndCropProfilePhotoFromCamera(context);
    if (cropped != null && mounted) {
      await _applyAndPersistPhoto(cropped);
    }
  }

  Future<void> _pickFromGallery() async {
    final cropped =
        await pickAndCropProfilePhotoFromGallery(context, picker: _picker);
    if (cropped != null && mounted) {
      await _applyAndPersistPhoto(cropped);
    }
  }

  Future<void> _deletePhoto() async {
    await _applyAndPersistPhoto(null);
  }

  Future<void> _applyAndPersistPhoto(String? nextPhotoPath) async {
    if (!mounted) {
      return;
    }
    setState(() => _photoPath = nextPhotoPath);

    final current = ref.read(profileProvider) ?? const UserProfile();
    final updated = UserProfile(
      name: current.name.isNotEmpty
          ? current.name
          : _nameController.text.trim(),
      phone: current.phone,
      photoPath: nextPhotoPath,
      preferredLanguage: current.preferredLanguage ?? _language,
      contactsAccess: current.contactsAccess,
    );
    ref.read(profileProvider.notifier).updateProfile(updated);

    final repo = ref.read(repositoryProvider);
    if (repo != null && repo.isSignedIn) {
      try {
        await repo.updateProfile(
          name: updated.name,
          languageCode: updated.preferredLanguage?.code,
          avatarUrl: nextPhotoPath,
          updateAvatar: true,
        );
        ref.invalidate(chatsProvider);
      } catch (_) {}
    }
  }

  void _showPhotoOptions() {
    final currentPhoto = (_photoPath ?? '').trim();
    showProfilePhotoOptionsSheet(
      context,
      onViewPhoto: currentPhoto.isNotEmpty
          ? () => viewProfilePhoto(
                context,
                title: _nameController.text.trim().isEmpty
                    ? AppStrings.editProfile
                    : _nameController.text.trim(),
                photoUrl: currentPhoto,
              )
          : null,
      onCamera: _openCamera,
      onGallery: _pickFromGallery,
      onDelete: _deletePhoto,
    );
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false) || _saving) {
      return;
    }
    setState(() => _saving = true);
    final trimmedName = _nameController.text.trim();
    final repo = ref.read(repositoryProvider);
    final current = ref.read(profileProvider) ?? const UserProfile();

    if (repo != null && repo.isSignedIn) {
      try {
        await repo.updateProfile(
          name: trimmedName,
          languageCode: _language?.code,
          avatarUrl: _photoPath,
          updateAvatar: true,
        );
      } catch (_) {
        if (mounted) {
          setState(() => _saving = false);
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
    final updated = UserProfile(
      name: trimmedName,
      phone: current.phone,
      photoPath: _photoPath,
      preferredLanguage: _language,
      contactsAccess: _contactsAccess,
    );
    ref.read(profileProvider.notifier).updateProfile(updated);
    ref.invalidate(chatsProvider);

    setState(() {
      _saving = false;
      _initialName = trimmedName;
      _initialLanguage = _language;
    });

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
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.error,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(88, 42),
                ),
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
    final profile = ref.watch(profileProvider);
    ref.listen<UserProfile?>(profileProvider, (_, next) {
      if (next != null && !_hasChanges && mounted) {
        setState(() => _applyBaseline(next));
      } else if (next != null && mounted) {
        setState(() => _photoPath = next.photoPath);
      }
    });

    final hasChanges = _hasChanges;
    final formattedPhone = PhoneCountries.formatDisplay(profile?.phone ?? '');

    return Scaffold(
      backgroundColor: AppColors.mainSurface,
      appBar: AppBar(title: const Text(AppStrings.editProfile)),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Center(
                      child: GestureDetector(
                        onTap: _showPhotoOptions,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            AppAvatar(
                              name: _nameController.text,
                              photoPath: _photoPath,
                              radius: 56,
                            ),
                            Positioned(
                              right: -2,
                              bottom: -2,
                              child: Semantics(
                                button: true,
                                label: AppStrings.profilePhoto,
                                child: Material(
                                  color: AppColors.primary,
                                  shape: const CircleBorder(
                                    side: BorderSide(
                                      color: Colors.white,
                                      width: 2.5,
                                    ),
                                  ),
                                  child: InkWell(
                                    onTap: _showPhotoOptions,
                                    customBorder: const CircleBorder(),
                                    child: const Padding(
                                      padding: EdgeInsets.all(8),
                                      child: Icon(
                                        Icons.camera_alt,
                                        color: Colors.white,
                                        size: 18,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    AppTextField(
                      controller: _nameController,
                      label: AppStrings.name,
                      prefixIcon: const Icon(
                        Icons.person_outline,
                        color: AppColors.primary,
                      ),
                      validator: (value) => Validators.name(value ?? ''),
                    ),
                    const SizedBox(height: 16),
                    LanguageSelector(
                      value: _language,
                      asDropdown: true,
                      prefixIcon: const Icon(
                        Icons.language,
                        color: AppColors.primary,
                      ),
                      onChanged: (value) => setState(() => _language = value),
                    ),
                    const SizedBox(height: 16),
                    Material(
                      color: AppColors.mainSurface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(color: AppColors.border),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        minTileHeight: 62,
                        leading: const Icon(
                          Icons.phone_outlined,
                          color: AppColors.primary,
                        ),
                        title: const Text(
                          AppStrings.phoneNumber,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        subtitle: Text(
                          formattedPhone.isEmpty
                              ? AppStrings.changeNumber
                              : formattedPhone,
                          style:
                              Theme.of(context).textTheme.bodyLarge?.copyWith(
                                    color: AppColors.textPrimary,
                                    fontWeight: FontWeight.w500,
                                  ),
                        ),
                        trailing: const Icon(
                          Icons.chevron_right,
                          color: AppColors.textSecondary,
                        ),
                        onTap: () => context.push(RouteNames.changeNumber),
                      ),
                    ),
                    if (hasChanges) ...[
                      const SizedBox(height: 24),
                      PrimaryButton(
                        label: AppStrings.saveChanges,
                        icon: Icons.check,
                        onPressed: _saving ? null : _save,
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _logOut,
                    icon: const Icon(Icons.logout, color: Colors.white),
                    label: const Text(
                      AppStrings.logOut,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.error,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
