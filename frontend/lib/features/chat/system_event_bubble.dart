import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../models/message.dart';

/// Centered WhatsApp-style pill for group membership and metadata activity.
class SystemEventBubble extends StatelessWidget {
  const SystemEventBubble({
    required this.message,
    this.currentUserId,
    this.compactMode = false,
    super.key,
  });

  final Message message;
  final String? currentUserId;
  final bool compactMode;

  @override
  Widget build(BuildContext context) {
    final text = message.formatSystemEvent(currentUserId: currentUserId);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 20,
        vertical: compactMode ? 4 : 6,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Semantics(
            container: true,
            label: text,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.darkSurface
                    : AppColors.secondarySurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isDark ? Colors.white12 : AppColors.border,
                ),
              ),
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: isDark ? Colors.white70 : AppColors.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
