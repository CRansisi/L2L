import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_limits.dart';
import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_text_styles.dart';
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

  void _verify(String code) {
    if (code.length == AppLimits.otpDigits) {
      final callback = widget.onCodeComplete;
      if (callback == null) {
        setState(() => _errorText = AppStrings.verificationPlaceholder);
      } else {
        callback(code);
      }
    } else if (_errorText != null) {
      setState(() => _errorText = null);
    }
  }

  void _resend() {
    setState(() {
      _secondsRemaining = AppLimits.resendSeconds;
      _errorText = null;
    });
    _startCountdown();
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
              '${AppStrings.otpHelp} ${AppStrings.countryCode} ${ref.watch(profileProvider)?.phone ?? ''}',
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
