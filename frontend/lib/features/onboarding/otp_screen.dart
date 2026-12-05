import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_limits.dart';
import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/phone_countries.dart';
import '../../providers/backend_providers.dart';
import '../../providers/profile_provider.dart';
import '../../shared/widgets/app_text_field.dart';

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

  Future<void> _verify(String code) async {
    if (code.length != AppLimits.otpDigits) {
      if (_errorText != null) {
        setState(() => _errorText = null);
      }
      return;
    }
    final callback = widget.onCodeComplete;
    if (callback != null) {
      callback(code);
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
      await repo.verifyOtp(
        phone: PhoneCountries.toE164(profile?.phone ?? ''),
        code: code,
      );
      // Existing users may have a different name/language stored; apply the
      // values they just entered.
      await repo.updateProfile(
        name: profile?.name ?? '',
        languageCode: profile?.preferredLanguage?.code,
      );
      if (mounted) {
        context.go(RouteNames.contactsPermission);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _verifying = false;
          _errorText = AppStrings.codeInvalid;
        });
      }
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
        await repo.sendOtp(
          phone: PhoneCountries.toE164(profile.phone),
          name: profile.name,
          languageCode: profile.preferredLanguage?.code ?? 'en',
        );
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
              AppStrings.verifyNumber,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 12),
            Text(
              '${AppStrings.otpHelp} ${PhoneCountries.formatDisplay(ref.watch(profileProvider)?.phone ?? '')}',
            ),
            const SizedBox(height: 24),
            AppTextField(
              controller: _codeController,
              label: AppStrings.enterCode,
              keyboardType: TextInputType.number,
              maxLength: AppLimits.otpDigits,
              autofocus: true,
              onChanged: _verify,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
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
