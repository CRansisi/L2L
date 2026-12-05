import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/phone_countries.dart';
import '../../providers/profile_provider.dart';
import '../../shared/widgets/primary_button.dart';

class ChangeNumberInputScreen extends ConsumerStatefulWidget {
  const ChangeNumberInputScreen({super.key});

  @override
  ConsumerState<ChangeNumberInputScreen> createState() =>
      _ChangeNumberInputScreenState();
}

class _ChangeNumberInputScreenState
    extends ConsumerState<ChangeNumberInputScreen> {
  final _formKey = GlobalKey<FormState>();
  final _oldController = TextEditingController();
  final _newController = TextEditingController();

  late CountryDialCode _oldCountry;
  CountryDialCode _newCountry = PhoneCountries.sriLanka;
  String? _matchError;

  @override
  void initState() {
    super.initState();
    final existing = ref.read(profileProvider)?.phone ?? '';
    final (country, _) = PhoneCountries.splitPhone(existing);
    _oldCountry = country;
    _newCountry = country;
  }

  @override
  void dispose() {
    _oldController.dispose();
    _newController.dispose();
    super.dispose();
  }

  String _toE164(CountryDialCode country, String input) {
    final digits = input.trim().replaceAll(RegExp(r'\D'), '');
    final stripped =
        digits.startsWith('0') && digits.length > country.minDigits
            ? digits.substring(1)
            : digits;
    return '${country.dialCode}$stripped';
  }

  void _next() {
    setState(() => _matchError = null);
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final enteredOld = _toE164(_oldCountry, _oldController.text);
    final enteredNew = _toE164(_newCountry, _newController.text);
    final registeredRaw = ref.read(profileProvider)?.phone ?? '';
    final registeredE164 = PhoneCountries.toE164(registeredRaw);

    if (registeredE164.isNotEmpty && enteredOld != registeredE164) {
      setState(() => _matchError = AppStrings.currentPhoneMismatch);
      return;
    }
    if (enteredNew == enteredOld) {
      setState(() => _matchError = AppStrings.newPhoneMustDiffer);
      return;
    }

    context.push(RouteNames.changeNumberConfirm, extra: enteredNew);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.mainSurface,
      appBar: AppBar(title: const Text(AppStrings.changeNumber)),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Text(
                      AppStrings.enterOldPhonePrompt,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: AppColors.primaryDeep,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 10),
                    _PhoneCountryRow(
                      country: _oldCountry,
                      controller: _oldController,
                      label: AppStrings.currentPhoneNumber,
                      onCountryChanged: (c) => setState(() {
                        _oldCountry = c;
                        _matchError = null;
                      }),
                      onTextChanged: (_) {
                        if (_matchError != null) {
                          setState(() => _matchError = null);
                        }
                      },
                      validator: (v) =>
                          PhoneCountries.validateNumber(_oldCountry, v ?? ''),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      AppStrings.enterNewPhonePrompt,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: AppColors.primaryDeep,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 10),
                    _PhoneCountryRow(
                      country: _newCountry,
                      controller: _newController,
                      label: AppStrings.newPhoneNumber,
                      onCountryChanged: (c) => setState(() {
                        _newCountry = c;
                        _matchError = null;
                      }),
                      onTextChanged: (_) {
                        if (_matchError != null) {
                          setState(() => _matchError = null);
                        }
                      },
                      validator: (v) =>
                          PhoneCountries.validateNumber(_newCountry, v ?? ''),
                    ),
                    if (_matchError != null) ...[
                      const SizedBox(height: 14),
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
                          _matchError!,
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
                  label: AppStrings.next,
                  onPressed: _next,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhoneCountryRow extends StatelessWidget {
  const _PhoneCountryRow({
    required this.country,
    required this.controller,
    required this.label,
    required this.onCountryChanged,
    required this.onTextChanged,
    required this.validator,
  });

  final CountryDialCode country;
  final TextEditingController controller;
  final String label;
  final ValueChanged<CountryDialCode> onCountryChanged;
  final ValueChanged<String> onTextChanged;
  final String? Function(String?) validator;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 112,
          child: DropdownButtonFormField<CountryDialCode>(
            key: ValueKey(country.code),
            initialValue: country,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: AppStrings.country,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 14,
              ),
            ),
            items: PhoneCountries.supported
                .map(
                  (c) => DropdownMenuItem(
                    value: c,
                    child: Text('${c.code} ${c.dialCode}'),
                  ),
                )
                .toList(),
            onChanged: (selected) {
              if (selected != null) {
                onCountryChanged(selected);
              }
            },
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextFormField(
            controller: controller,
            keyboardType: TextInputType.phone,
            maxLength: country.maxDigits,
            onChanged: onTextChanged,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: label,
              counterText: '',
              prefixIcon: const Icon(
                Icons.phone_outlined,
                color: AppColors.primary,
              ),
            ),
            validator: validator,
          ),
        ),
      ],
    );
  }
}
