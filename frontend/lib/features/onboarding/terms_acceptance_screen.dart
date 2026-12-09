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
      builder: (ctx) => Dialog(
        backgroundColor: AppColors.mainSurface,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 420,
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.78,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: AppColors.secondarySurface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: const Icon(
                        Icons.verified_user_outlined,
                        color: AppColors.primary,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Terms & Privacy Policy',
                            style: Theme.of(ctx)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Link2Lanka Terms of Service & Privacy Policy',
                            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                                  color: AppColors.textSecondary,
                                  fontSize: 12,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              const Flexible(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(18, 14, 18, 8),
                  child: Column(
                    children: [
                      _PolicySectionCard(
                        icon: Icons.translate,
                        title: '1. Multilingual AI Translation',
                        body:
                            'Messages, voice snippets, and photos you choose to translate are processed using Google Gemini to provide Sinhala, Tamil, English, Singlish, and Tanglish translations.',
                      ),
                      SizedBox(height: 10),
                      _PolicySectionCard(
                        icon: Icons.lock_outline,
                        title: '2. Data Protection & E2EE',
                        body:
                            'Conversations are protected with TLS in transit and Supabase Row-Level Security so only chat participants can access them. You may enable optional on-device End-to-End Encrypted Mode (X25519 + AES-256-GCM) anytime in Settings.',
                      ),
                      SizedBox(height: 10),
                      _PolicySectionCard(
                        icon: Icons.contacts_outlined,
                        title: '3. Private Contact Matching',
                        body:
                            'When you grant contacts access, only phone numbers saved on your device are matched to find friends already on Link2Lanka.',
                      ),
                      SizedBox(height: 10),
                      _PolicySectionCard(
                        icon: Icons.handshake_outlined,
                        title: '4. Community Standards',
                        body:
                            'You agree to use Link2Lanka respectfully and not send spam, harassment, or unlawful content.',
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 18, 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                      ),
                      child: const Text(
                        'Close',
                        style: TextStyle(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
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

class _PolicySectionCard extends StatelessWidget {
  const _PolicySectionCard({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: AppColors.secondarySurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AppColors.mainSurface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: Icon(icon, size: 17, color: AppColors.primaryDeep),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  body,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 12.8,
                        color: AppColors.textSecondary,
                        height: 1.42,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
