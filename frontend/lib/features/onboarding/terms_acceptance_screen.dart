import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../shared/widgets/primary_button.dart';

/// WhatsApp-style first-time Terms & Privacy acknowledgment screen.
/// Shown once during initial registration before completing setup.
class TermsAcceptanceScreen extends ConsumerStatefulWidget {
  const TermsAcceptanceScreen({super.key});

  static const String acceptedPrefKey = 'l2l_terms_accepted_v1';

  @override
  ConsumerState<TermsAcceptanceScreen> createState() =>
      _TermsAcceptanceScreenState();
}

class _TermsAcceptanceScreenState extends ConsumerState<TermsAcceptanceScreen> {
  bool _saving = false;

  Future<void> _agreeAndContinue() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(TermsAcceptanceScreen.acceptedPrefKey, true);
    } catch (_) {}
    if (!mounted) return;
    context.go(RouteNames.contactsPermission);
  }

  void _showFullPolicyDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Terms & Privacy Policy'),
        content: const SingleChildScrollView(
          child: Text(
            'Link2Lanka Terms of Service & Privacy Policy\n\n'
            '1. Multilingual AI Translation: Messages, voice snippets, and photos you choose to translate are processed using Google Gemini to provide Sinhala, Tamil, English, Singlish, and Tanglish translations.\n\n'
            '2. Data Protection & E2EE: Conversations are protected with TLS in transit and Supabase Row-Level Security so only chat participants can access them. You may enable optional on-device End-to-End Encrypted Mode (X25519 + AES-256-GCM) anytime in Settings.\n\n'
            '3. Private Contact Matching: When you grant contacts access, only phone numbers saved on your device are matched to find friends already on Link2Lanka.\n\n'
            '4. Community Standards: You agree to use Link2Lanka respectfully and not send spam, harassment, or unlawful content.',
            style: TextStyle(fontSize: 13.5, height: 1.45),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.mainSurface,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      Container(
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          color: AppColors.secondarySurface,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.border),
                        ),
                        child: const Icon(
                          Icons.verified_user_outlined,
                          size: 42,
                          color: AppColors.primaryDeep,
                        ),
                      ),
                      const SizedBox(height: 22),
                      Text(
                        'Welcome to ${AppStrings.appName}',
                        textAlign: TextAlign.center,
                        style:
                            Theme.of(context).textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Review and accept how Link2Lanka keeps your conversations connected and private.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AppColors.textSecondary,
                              height: 1.4,
                            ),
                      ),
                      const SizedBox(height: 28),
                      const _AcknowledgmentItem(
                        icon: Icons.translate,
                        title: 'AI Multilingual Translation',
                        description:
                            'Messages, voice snippets, and photo banners are translated across Sinhala, Tamil, English, Singlish, and Tanglish.',
                      ),
                      const SizedBox(height: 16),
                      const _AcknowledgmentItem(
                        icon: Icons.lock_outline,
                        title: 'Privacy & Optional E2EE',
                        description:
                            'Your chats are protected by Row-Level Security, with optional on-device End-to-End Encrypted Mode in Settings.',
                      ),
                      const SizedBox(height: 16),
                      const _AcknowledgmentItem(
                        icon: Icons.people_outline,
                        title: 'Private Contacts & Respectful Use',
                        description:
                            'Only contacts saved in your device address book are matched, and you agree to communicate respectfully.',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Read our ',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                  ),
                  GestureDetector(
                    onTap: _showFullPolicyDialog,
                    child: Text(
                      'Terms of Service & Privacy Policy',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.primaryDeep,
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.underline,
                            decorationColor: AppColors.primaryDeep,
                          ),
                    ),
                  ),
                  Text(
                    '. Tap "Agree and continue" to accept.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              PrimaryButton(
                label: 'Agree and continue',
                onPressed: _saving ? null : _agreeAndContinue,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AcknowledgmentItem extends StatelessWidget {
  const _AcknowledgmentItem({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.secondarySurface,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 20, color: AppColors.primaryDeep),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
              ),
              const SizedBox(height: 3),
              Text(
                description,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                      height: 1.38,
                    ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
