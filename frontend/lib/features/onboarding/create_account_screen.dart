import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/constants/app_limits.dart';
import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/validators.dart';
import '../../models/app_language.dart';
import '../../models/user_profile.dart';
import '../../providers/profile_provider.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/language_selector.dart';
import '../../shared/widgets/primary_button.dart';

class CreateAccountScreen extends ConsumerStatefulWidget {
  const CreateAccountScreen({super.key});

  @override
  ConsumerState<CreateAccountScreen> createState() =>
      _CreateAccountScreenState();
}

class _CreateAccountScreenState extends ConsumerState<CreateAccountScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _picker = ImagePicker();
  AppLanguage? _language;
  String? _photoPath;
  bool _languageError = false;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(profileProvider);
    if (profile != null) {
      _nameController.text = profile.name;
      _phoneController.text = profile.phone;
      _language = profile.preferredLanguage;
      _photoPath = profile.photoPath;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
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

  void _continue() {
    final valid = _formKey.currentState?.validate() ?? false;
    setState(() => _languageError = _language == null);
    if (!valid || _language == null) {
      return;
    }
    ref.read(profileProvider.notifier).updateProfile(
          UserProfile(
            name: _nameController.text.trim(),
            phone: _phoneController.text.trim(),
            photoPath: _photoPath,
            preferredLanguage: _language,
          ),
        );
    context.go(RouteNames.otp);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.createAccountTitle)),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Center(
                child: Semantics(
                  button: true,
                  label: AppStrings.profilePhoto,
                  child: InkWell(
                    onTap: _pickPhoto,
                    customBorder: const CircleBorder(),
                    child: CircleAvatar(
                      radius: 48,
                      backgroundImage: _photoPath == null
                          ? null
                          : FileImage(File(_photoPath!)),
                      child: _photoPath == null
                          ? const Icon(Icons.add_a_photo_outlined, size: 30)
                          : null,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              AppTextField(
                controller: _nameController,
                label: AppStrings.name,
                validator: (value) => Validators.name(value ?? ''),
                inputAction: TextInputAction.next,
                autofocus: true,
              ),
              const SizedBox(height: 12),
              AppTextField(
                controller: _phoneController,
                label: AppStrings.phoneNumber,
                keyboardType: TextInputType.phone,
                validator: (value) => Validators.phone(value ?? ''),
                maxLength: AppLimits.phoneDigits,
                inputAction: TextInputAction.done,
                prefix: const Text('${AppStrings.countryCode} '),
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
              const SizedBox(height: 12),
              LanguageSelector(
                value: _language,
                onChanged: (language) => setState(() {
                  _language = language;
                  _languageError = false;
                }),
              ),
              if (_languageError)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    AppStrings.requiredField,
                    style: AppTextStyles.errorText(context),
                  ),
                ),
              const SizedBox(height: 20),
              PrimaryButton(
                label: AppStrings.createAccount,
                onPressed: _continue,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
