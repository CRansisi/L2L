import 'package:flutter/material.dart';

import '../../core/constants/app_languages.dart';
import '../../core/constants/app_strings.dart';
import '../../models/app_language.dart';

class LanguageSelector extends StatelessWidget {
  const LanguageSelector({
    required this.value,
    required this.onChanged,
    this.asDropdown = false,
    this.prefixIcon,
    super.key,
  });

  final AppLanguage? value;
  final ValueChanged<AppLanguage> onChanged;
  final bool asDropdown;
  final Widget? prefixIcon;

  @override
  Widget build(BuildContext context) {
    if (asDropdown) {
      return DropdownButtonFormField<AppLanguage>(
        key: ValueKey(value?.code),
        initialValue: value,
        decoration: InputDecoration(
          labelText: AppStrings.preferredLanguage,
          prefixIcon: prefixIcon,
        ),
        items: AppLanguages.supported
            .map(
              (language) => DropdownMenuItem(
                value: language,
                child: Text(language.nativeName),
              ),
            )
            .toList(),
        onChanged: (language) {
          if (language != null) {
            onChanged(language);
          }
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          AppStrings.preferredLanguage,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        ...AppLanguages.supported.map(
          (language) => Card(
            clipBehavior: Clip.antiAlias,
            child: Semantics(
              inMutuallyExclusiveGroup: true,
              checked: value?.code == language.code,
              child: InkWell(
                onTap: () => onChanged(language),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Icon(
                        value?.code == language.code
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(language.nativeName),
                          subtitle: Text(language.name),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
