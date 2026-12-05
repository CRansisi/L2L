import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../shared/widgets/primary_button.dart';

class ChangeNumberIntroScreen extends StatelessWidget {
  const ChangeNumberIntroScreen({super.key});

  @override
  Widget build(BuildContext context) {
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
                      width: 88,
                      height: 88,
                      decoration: const BoxDecoration(
                        color: AppColors.secondarySurface,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.phonelink_setup_outlined,
                        color: AppColors.primary,
                        size: 44,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    AppStrings.changeNumberIntroTitle,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 20),
                  const _InfoPoint(
                    icon: Icons.manage_accounts_outlined,
                    text: AppStrings.changeNumberNote1,
                  ),
                  const SizedBox(height: 14),
                  const _InfoPoint(
                    icon: Icons.sms_outlined,
                    text: AppStrings.changeNumberNote2,
                  ),
                  const SizedBox(height: 14),
                  const _InfoPoint(
                    icon: Icons.forum_outlined,
                    text: AppStrings.changeNumberNote3,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: PrimaryButton(
                label: AppStrings.next,
                onPressed: () => context.push(RouteNames.changeNumberInput),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoPoint extends StatelessWidget {
  const _InfoPoint({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.secondarySurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppColors.primary, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textPrimary,
                    height: 1.4,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
