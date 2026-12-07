import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// A selectable `@mention` target shown when typing `@` in a group chat.
class MentionCandidate {
  const MentionCandidate({
    required this.id,
    required this.name,
    this.subtitle,
    this.photoPath,
    this.isAll = false,
  });

  final String id;
  final String name;
  final String? subtitle;
  final String? photoPath;
  final bool isAll;
}

typedef _MentionMatch = ({int start, int end, String display, bool isHighlightPill});

/// Renders message text with WhatsApp-style `@mention` highlighting in group chats.
///
/// Mentions matching [currentUserName] (the signed-in reader) or `@all` are
/// emphasized with a rounded pill background, while other mentioned members
/// use bold teal text.
class MentionRichText extends StatelessWidget {
  const MentionRichText({
    required this.text,
    required this.style,
    this.mentionNames = const [],
    this.currentUserName,
    this.enableMentions = false,
    this.selectable = false,
    super.key,
  });

  final String text;
  final TextStyle? style;
  final List<String> mentionNames;
  final String? currentUserName;
  final bool enableMentions;
  final bool selectable;

  static List<_MentionMatch> _findMatches(
    String text,
    List<String> mentionNames,
    String? currentUserName,
  ) {
    if (!text.contains('@')) {
      return const [];
    }

    final myName = (currentUserName ?? '').trim().toLowerCase();
    final sortedNames = <String>{
      'all',
      if (myName.isNotEmpty) (currentUserName ?? '').trim(),
      for (final n in mentionNames)
        if (n.trim().isNotEmpty) n.trim(),
    }.toList()
      ..sort((a, b) => b.length.compareTo(a.length));

    final matches = <_MentionMatch>[];
    var i = 0;
    while (i < text.length) {
      final at = text.indexOf('@', i);
      if (at == -1) {
        break;
      }
      // Avoid matching inside email addresses such as user@domain.com.
      if (at > 0 && RegExp(r'[A-Za-z0-9._]').hasMatch(text[at - 1])) {
        i = at + 1;
        continue;
      }

      String? matchedName;
      final rest = text.substring(at + 1);
      final restLower = rest.toLowerCase();

      for (final candidate in sortedNames) {
        final candLower = candidate.toLowerCase();
        if (restLower.startsWith(candLower)) {
          final afterIdx = candLower.length;
          final boundaryOk = afterIdx >= rest.length ||
              RegExp(r'[\s,.\!?\:\;\)\]]').hasMatch(rest[afterIdx]);
          if (boundaryOk) {
            matchedName = rest.substring(0, candidate.length);
            break;
          }
        }
      }

      if (matchedName == null) {
        final tokenMatch = RegExp(
          r'^([A-Za-z0-9_.\u0D80-\u0DFF\u0B80-\u0BFF-]+)',
        ).firstMatch(rest);
        if (tokenMatch != null) {
          matchedName = tokenMatch.group(1);
        }
      }

      if (matchedName == null) {
        i = at + 1;
        continue;
      }

      final lower = matchedName.toLowerCase();
      final isSelfOrAll =
          lower == 'all' || (myName.isNotEmpty && lower == myName);
      final end = at + 1 + matchedName.length;
      matches.add((
        start: at,
        end: end,
        display: matchedName,
        isHighlightPill: isSelfOrAll,
      ));
      i = end;
    }
    return matches;
  }

  @override
  Widget build(BuildContext context) {
    final matches = enableMentions
        ? _findMatches(text, mentionNames, currentUserName)
        : const <_MentionMatch>[];

    if (matches.isEmpty) {
      return selectable
          ? SelectableText(text, style: style)
          : Text(text, style: style);
    }

    final baseStyle = style ?? DefaultTextStyle.of(context).style;
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in matches) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start)));
      }
      if (m.isHighlightPill) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '@${m.display}',
                style: baseStyle.copyWith(
                  color: AppColors.primaryDeep,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        );
      } else {
        spans.add(
          TextSpan(
            text: '@${m.display}',
            style: baseStyle.copyWith(
              color: AppColors.primaryDeep,
              fontWeight: FontWeight.w700,
            ),
          ),
        );
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }

    final rich = Text.rich(
      TextSpan(style: baseStyle, children: spans),
    );
    return selectable ? SelectionArea(child: rich) : rich;
  }
}
