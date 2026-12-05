import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';
import '../../providers/filter_provider.dart';

/// Filter-specific illustrated empty states for HomeScreen (Unread, Favourites,
/// Groups) matching Link2Lanka's flat-pastel + dark-outline visual style.
class ChatFilterEmptyState extends StatelessWidget {
  const ChatFilterEmptyState({
    required this.filter,
    required this.onViewAllChats,
    required this.onAddToFavourites,
    required this.onCreateGroup,
    super.key,
  });

  final ChatFilter filter;
  final VoidCallback onViewAllChats;
  final VoidCallback onAddToFavourites;
  final VoidCallback onCreateGroup;

  @override
  Widget build(BuildContext context) {
    final (
      CustomPainter painter,
      String title,
      String subtitle,
      String? actionLabel,
      VoidCallback? onAction,
    ) = switch (filter) {
      ChatFilter.unread => (
          const _UnreadIllustrationPainter(),
          AppStrings.noUnreadChatsTitle,
          AppStrings.noUnreadChatsSubtitle,
          AppStrings.viewAllChats,
          onViewAllChats,
        ),
      ChatFilter.favourites => (
          const _FavouritesIllustrationPainter(),
          AppStrings.addToFavouritesTitle,
          AppStrings.addToFavouritesSubtitle,
          AppStrings.addToFavourites,
          onAddToFavourites,
        ),
      ChatFilter.groups => (
          const _GroupsIllustrationPainter(),
          AppStrings.noGroupsTitle,
          AppStrings.noGroupsSubtitle,
          AppStrings.createGroup,
          onCreateGroup,
        ),
      ChatFilter.all => (
          const _UnreadIllustrationPainter(),
          AppStrings.noChats,
          AppStrings.tagline,
          null,
          null,
        ),
    };

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 120,
                height: 104,
                child: CustomPaint(painter: painter),
              ),
              const SizedBox(height: 18),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontSize: 14.5,
                      height: 1.4,
                      color: AppColors.textSecondary,
                    ),
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 16),
                TextButton(
                  onPressed: onAction,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: Text(actionLabel),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Paint _strokePaint(double width) => Paint()
  ..color = AppColors.textPrimary
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

void _drawSparkle(Canvas canvas, Offset center, double radius) {
  final path = Path();
  const points = 4;
  for (var i = 0; i < points * 2; i++) {
    final angle = (i * math.pi) / points - math.pi / 2;
    final r = i.isEven ? radius : radius * 0.36;
    final p = Offset(
      center.dx + math.cos(angle) * r,
      center.dy + math.sin(angle) * r,
    );
    if (i == 0) {
      path.moveTo(p.dx, p.dy);
    } else {
      path.lineTo(p.dx, p.dy);
    }
  }
  path.close();
  canvas.drawPath(path, Paint()..color = Colors.white);
  canvas.drawPath(path, _strokePaint(1.8));
}

class _UnreadIllustrationPainter extends CustomPainter {
  const _UnreadIllustrationPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Bold teal checkmark tucked behind the chat bubble.
    final checkPath = Path()
      ..moveTo(w * 0.23, h * 0.57)
      ..quadraticBezierTo(w * 0.19, h * 0.62, w * 0.24, h * 0.67)
      ..lineTo(w * 0.43, h * 0.86)
      ..quadraticBezierTo(w * 0.47, h * 0.90, w * 0.52, h * 0.85)
      ..lineTo(w * 0.82, h * 0.42)
      ..quadraticBezierTo(w * 0.86, h * 0.36, w * 0.80, h * 0.32)
      ..quadraticBezierTo(w * 0.74, h * 0.29, w * 0.70, h * 0.35)
      ..lineTo(w * 0.46, h * 0.70)
      ..lineTo(w * 0.33, h * 0.56)
      ..quadraticBezierTo(w * 0.28, h * 0.52, w * 0.23, h * 0.57)
      ..close();

    canvas.drawPath(checkPath, Paint()..color = AppColors.accent);
    canvas.drawPath(checkPath, _strokePaint(2.2));

    // Tilted light-aqua speech bubble with two dark ink lines.
    canvas.save();
    canvas.translate(w * 0.47, h * 0.35);
    canvas.rotate(0.14);

    final bubble = Path()
      ..moveTo(-26, -24)
      ..lineTo(14, -20)
      ..quadraticBezierTo(28, -18, 28, -4)
      ..lineTo(28, 6)
      ..quadraticBezierTo(28, 20, 14, 20)
      ..lineTo(-14, 20)
      ..quadraticBezierTo(-26, 20, -26, 8)
      ..lineTo(-26, -12)
      ..lineTo(-33, -20)
      ..quadraticBezierTo(-34, -24, -26, -24)
      ..close();

    canvas.drawPath(bubble, Paint()..color = const Color(0xFFD8F3F6));
    canvas.drawPath(bubble, _strokePaint(2.2));

    final linePaint = _strokePaint(2.0);
    canvas.drawLine(const Offset(-14, -5), const Offset(15, -3), linePaint);
    canvas.drawLine(const Offset(-14, 5), const Offset(7, 6.5), linePaint);
    canvas.restore();

    _drawSparkle(canvas, Offset(w * 0.79, h * 0.16), 8.5);
    _drawSparkle(canvas, Offset(w * 0.13, h * 0.47), 6.5);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _FavouritesIllustrationPainter extends CustomPainter {
  const _FavouritesIllustrationPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Cream page tilted slightly clockwise behind the contact card.
    canvas.save();
    canvas.translate(w * 0.55, h * 0.50);
    canvas.rotate(0.16);
    final backRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-28, -36, 56, 70),
      const Radius.circular(11),
    );
    canvas.drawRRect(backRect, Paint()..color = const Color(0xFFF6F0E6));
    canvas.drawRRect(backRect, _strokePaint(2.1));
    canvas.restore();

    // Soft-aqua contact notebook tilted slightly counter-clockwise in front.
    canvas.save();
    canvas.translate(w * 0.49, h * 0.50);
    canvas.rotate(-0.14);

    final frontRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-28, -36, 56, 72),
      const Radius.circular(11),
    );
    canvas.drawRRect(frontRect, Paint()..color = const Color(0xFFD8F3F6));
    canvas.drawRRect(frontRect, _strokePaint(2.2));

    // Spiral binding rings along the left spine.
    for (final y in [-16.0, -3.0, 10.0]) {
      final ring = RRect.fromRectAndRadius(
        Rect.fromLTWH(-34, y, 12, 5.5),
        const Radius.circular(3),
      );
      canvas.drawRRect(ring, Paint()..color = Colors.white);
      canvas.drawRRect(ring, _strokePaint(2.0));
    }

    // Profile badge circle & silhouette inside the card.
    const avatarCenter = Offset(2, -13);
    canvas.drawCircle(
      avatarCenter,
      13.5,
      Paint()..color = AppColors.accent.withValues(alpha: 0.35),
    );
    canvas.drawCircle(avatarCenter, 13.5, _strokePaint(2.0));
    canvas.drawCircle(
      const Offset(2, -16.5),
      4.3,
      Paint()..color = AppColors.primary,
    );
    canvas.drawCircle(const Offset(2, -16.5), 4.3, _strokePaint(1.8));

    final shoulders = Path()
      ..moveTo(-5.5, -4)
      ..quadraticBezierTo(2, -10.5, 9.5, -4)
      ..close();
    canvas.drawPath(shoulders, Paint()..color = AppColors.primary);
    canvas.drawPath(shoulders, _strokePaint(1.8));

    // Three bio text lines under the badge.
    final linePaint = _strokePaint(2.0);
    canvas.drawLine(const Offset(-11, 10), const Offset(15, 10), linePaint);
    canvas.drawLine(const Offset(-11, 17), const Offset(15, 17), linePaint);
    canvas.drawLine(const Offset(-4, 24), const Offset(8, 24), linePaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _GroupsIllustrationPainter extends CustomPainter {
  const _GroupsIllustrationPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Warm cream chat card tucked behind on the right.
    canvas.save();
    canvas.translate(w * 0.61, h * 0.49);
    canvas.rotate(0.14);
    final backCard = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-27, -27, 54, 54),
      const Radius.circular(14),
    );
    canvas.drawRRect(backCard, Paint()..color = const Color(0xFFF6F0E6));
    canvas.drawRRect(backCard, _strokePaint(2.1));
    canvas.restore();

    // Main aqua group speech card in front.
    canvas.save();
    canvas.translate(w * 0.45, h * 0.50);
    canvas.rotate(-0.07);

    final mainCard = Path()
      ..moveTo(-30, -28)
      ..lineTo(22, -28)
      ..quadraticBezierTo(34, -28, 34, -16)
      ..lineTo(34, 14)
      ..quadraticBezierTo(34, 26, 22, 26)
      ..lineTo(-18, 26)
      ..lineTo(-32, 34)
      ..lineTo(-30, 18)
      ..lineTo(-30, -16)
      ..quadraticBezierTo(-30, -28, -30, -28)
      ..close();

    canvas.drawPath(mainCard, Paint()..color = const Color(0xFFD8F3F6));
    canvas.drawPath(mainCard, _strokePaint(2.2));

    // Left member avatar.
    _drawMemberBadge(
      canvas,
      center: const Offset(-9, -4),
      fill: AppColors.accent,
    );
    // Right overlapping member avatar.
    _drawMemberBadge(
      canvas,
      center: const Offset(12, -1),
      fill: AppColors.primary,
    );

    // Subtle group line below the avatars.
    canvas.drawLine(const Offset(-16, 15), const Offset(19, 15), _strokePaint(2.0));
    canvas.restore();

    _drawSparkle(canvas, Offset(w * 0.84, h * 0.21), 7.5);
  }

  void _drawMemberBadge(
    Canvas canvas, {
    required Offset center,
    required Color fill,
  }) {
    canvas.drawCircle(center, 11.5, Paint()..color = Colors.white);
    canvas.drawCircle(center, 11.5, Paint()..color = fill.withValues(alpha: 0.28));
    canvas.drawCircle(center, 11.5, _strokePaint(2.0));
    canvas.drawCircle(
      Offset(center.dx, center.dy - 2.8),
      3.5,
      Paint()..color = fill,
    );
    canvas.drawCircle(Offset(center.dx, center.dy - 2.8), 3.5, _strokePaint(1.7));

    final shoulders = Path()
      ..moveTo(center.dx - 6, center.dy + 7.2)
      ..quadraticBezierTo(center.dx, center.dy + 1.8, center.dx + 6, center.dy + 7.2)
      ..close();
    canvas.drawPath(shoulders, Paint()..color = fill);
    canvas.drawPath(shoulders, _strokePaint(1.7));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
