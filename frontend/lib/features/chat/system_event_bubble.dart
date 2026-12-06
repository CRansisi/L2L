import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../models/message.dart';

/// Centered WhatsApp-style pill for group membership, phone change, and metadata activity.
class SystemEventBubble extends StatelessWidget {
  const SystemEventBubble({
    required this.message,
    this.currentUserId,
    this.compactMode = false,
    this.onTap,
    super.key,
  });

  final Message message;
  final String? currentUserId;
  final bool compactMode;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = message.formatSystemEvent(currentUserId: currentUserId);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lines = text.split('\n');
    final hasActionLine = onTap != null && lines.length > 1;
    final baseStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: isDark ? Colors.white70 : AppColors.textSecondary,
          fontWeight: FontWeight.w500,
        );

    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.secondarySurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? Colors.white12 : AppColors.border,
        ),
      ),
      child: hasActionLine
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  lines.first,
                  textAlign: TextAlign.center,
                  style: baseStyle,
                ),
                const SizedBox(height: 2),
                Text(
                  lines.sublist(1).join('\n'),
                  textAlign: TextAlign.center,
                  style: baseStyle?.copyWith(
                    color: isDark ? Colors.white : AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            )
          : Text(
              text,
              textAlign: TextAlign.center,
              style: baseStyle,
            ),
    );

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
            button: onTap != null,
            label: text,
            child: onTap != null
                ? Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: onTap,
                      child: content,
                    ),
                  )
                : content,
          ),
        ),
      ),
    );
  }
}
