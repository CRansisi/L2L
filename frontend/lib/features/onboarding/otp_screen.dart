import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/constants/app_limits.dart';
import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/phone_countries.dart';
import '../../providers/backend_providers.dart';
import '../../providers/profile_provider.dart';
import '../../shared/widgets/app_text_field.dart';
import '../../shared/widgets/primary_button.dart';
import 'terms_acceptance_screen.dart';

class OtpScreen extends ConsumerStatefulWidget {
  const OtpScreen({this.onCodeComplete, super.key});

  final ValueChanged<String>? onCodeComplete;

  @override
  ConsumerState<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends ConsumerState<OtpScreen> {
  final _codeController = TextEditingController();
  Timer? _timer;
  int _secondsRemaining = AppLimits.resendSeconds;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _startCountdown();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _codeController.dispose();
    super.dispose();
  }

  void _startCountdown() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_secondsRemaining <= 1) {
        timer.cancel();
        setState(() => _secondsRemaining = 0);
      } else {
        setState(() => _secondsRemaining--);
      }
    });
  }

  bool _verifying = false;

  Future<void> _verify(String code, {bool manualSubmit = false}) async {
    final trimmed = code.trim();
    final isEmailFlow = (ref.read(profileProvider)?.email ?? '').isNotEmpty;
    final autoLength = isEmailFlow ? 8 : AppLimits.otpDigits;
    if (!manualSubmit && trimmed.length != autoLength) {
      if (_errorText != null) {
        setState(() => _errorText = null);
      }
      return;
    }
    if (trimmed.length < AppLimits.otpDigits) {
      setState(() => _errorText = 'Enter the full verification code.');
      return;
    }
    final callback = widget.onCodeComplete;
    if (callback != null) {
      callback(trimmed);
      return;
    }
    final repo = ref.read(repositoryProvider);
    if (repo == null) {
      setState(() => _errorText = AppStrings.verificationPlaceholder);
      return;
    }
    if (_verifying) {
      return;
    }
    final profile = ref.read(profileProvider);
    setState(() {
      _verifying = true;
      _errorText = null;
    });
    try {
      // Only verify if not already signed in (prevents false "invalid code"
      // if a post-verification step retried after OTP already succeeded).
      if (!repo.isSignedIn) {
        final email = (profile?.email ?? '').trim().toLowerCase();
        if (email.isNotEmpty) {
          await repo.verifyEmailOtp(email: email, code: trimmed);
        } else {
          await repo.verifyOtp(
            phone: PhoneCountries.toE164(profile?.phone ?? ''),
            code: trimmed,
          );
        }
      }
    } on AuthException catch (e) {
      if (mounted) {
        setState(() {
          _verifying = false;
          _errorText =
              e.message.isNotEmpty ? e.message : AppStrings.codeInvalid;
        });
      }
      return;
    } catch (_) {
      if (mounted) {
        setState(() {
          _verifying = false;
          _errorText = AppStrings.codeInvalid;
        });
      }
      return;
    }

    // OTP is verified and session is active. Sync profile/avatar best-effort
    // (handle_new_user already populated display_name, phone, and language).
    try {
      String? uploadedAvatarUrl;
      final rawPhoto = profile?.photoPath;
      if (rawPhoto != null && rawPhoto.startsWith('data:image/')) {
        try {
          final comma = rawPhoto.indexOf(',');
          if (comma > 0) {
            final mime = rawPhoto.substring(5, rawPhoto.indexOf(';'));
            final bytes = base64Decode(rawPhoto.substring(comma + 1));
            uploadedAvatarUrl = await repo.uploadAvatar(
              bytes: bytes,
              mimeType: mime,
            );
          }
        } catch (_) {}
      }

      final phoneE164 = PhoneCountries.toE164(profile?.phone ?? '');
      await repo.updateProfile(
        name: profile?.name ?? '',
        phone: phoneE164.isNotEmpty ? phoneE164 : null,
        languageCode: profile?.preferredLanguage?.code,
        avatarUrl: uploadedAvatarUrl,
        updateAvatar: uploadedAvatarUrl != null,
      );
    } catch (_) {
      // Non-fatal: user is already authenticated and profile row exists.
    }

    final prefs = await SharedPreferences.getInstance();
    final alreadyAccepted =
        prefs.getBool(TermsAcceptanceScreen.acceptedPrefKey) == true;
    if (mounted) {
      context.go(
        alreadyAccepted
            ? RouteNames.contactsPermission
            : RouteNames.termsAcceptance,
      );
    }
  }

  Future<void> _resend() async {
    setState(() {
      _secondsRemaining = AppLimits.resendSeconds;
      _errorText = null;
    });
    _startCountdown();
    final repo = ref.read(repositoryProvider);
    final profile = ref.read(profileProvider);
    if (repo != null && profile != null) {
      try {
        final email = profile.email.trim().toLowerCase();
        if (email.isNotEmpty) {
          await repo.sendEmailOtp(
            email: email,
            name: profile.name,
            phone: PhoneCountries.toE164(profile.phone),
            languageCode: profile.preferredLanguage?.code ?? 'en',
          );
        } else {
          await repo.sendOtp(
            phone: PhoneCountries.toE164(profile.phone),
            name: profile.name,
            languageCode: profile.preferredLanguage?.code ?? 'en',
          );
        }
      } catch (_) {
        if (mounted) {
          setState(() => _errorText = AppStrings.otpSendFailed);
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: AppStrings.editDetails,
          onPressed: () => context.go(RouteNames.createAccount),
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text(AppStrings.editDetails),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              (ref.watch(profileProvider)?.email ?? '').isNotEmpty
                  ? 'Verify your email'
                  : AppStrings.verifyNumber,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 12),
            Text(
              (ref.watch(profileProvider)?.email ?? '').isNotEmpty
                  ? 'We sent a verification code to ${ref.watch(profileProvider)!.email}. Enter it once to sign in on this device.'
                  : '${AppStrings.otpHelp} ${PhoneCountries.formatDisplay(ref.watch(profileProvider)?.phone ?? '')}',
            ),
            const SizedBox(height: 24),
            AppTextField(
              controller: _codeController,
              label: (ref.watch(profileProvider)?.email ?? '').isNotEmpty
                  ? 'Enter verification code'
                  : AppStrings.enterCode,
              keyboardType: TextInputType.number,
              maxLength: (ref.watch(profileProvider)?.email ?? '').isNotEmpty
                  ? 8
                  : AppLimits.otpDigits,
              autofocus: true,
              onChanged: (value) {
                setState(() {});
                _verify(value);
              },
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            ),
            const SizedBox(height: 12),
            PrimaryButton(
              label: _verifying ? 'Verifying...' : 'Verify',
              onPressed: _verifying ||
                      _codeController.text.trim().length < AppLimits.otpDigits
                  ? null
                  : () => _verify(_codeController.text, manualSubmit: true),
            ),
            SizedBox(
              height: 48,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _errorText ?? '',
                  style: AppTextStyles.errorText(context),
                ),
              ),
            ),
            TextButton(
              onPressed: _secondsRemaining == 0 ? _resend : null,
              style: const ButtonStyle(
                minimumSize: WidgetStatePropertyAll(Size.fromHeight(48)),
              ),
              child: Text(
                _secondsRemaining == 0
                    ? AppStrings.resendCode
                    : AppStrings.resendCountdown(_secondsRemaining),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
