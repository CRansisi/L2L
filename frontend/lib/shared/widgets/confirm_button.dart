import 'package:flutter/material.dart';

import '../../core/constants/app_strings.dart';

class ConfirmButton extends StatelessWidget {
  const ConfirmButton({
    required this.title,
    required this.confirmation,
    required this.onConfirm,
    super.key,
  });

  final String title;
  final String confirmation;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonal(
      onPressed: () async {
        final confirmed = await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: Text(title),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text(AppStrings.cancel),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text(AppStrings.confirm),
                  ),
                ],
              ),
            ) ??
            false;
        if (confirmed) {
          onConfirm();
        }
      },
      style: const ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size.fromHeight(48)),
      ),
      child: Text(confirmation),
    );
  }
}
