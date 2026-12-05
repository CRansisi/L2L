import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/initials.dart';

class AppAvatar extends StatelessWidget {
  const AppAvatar({
    required this.name,
    this.photoPath,
    this.radius = 24,
    this.isGroup = false,
    this.backgroundColor,
    this.foregroundColor,
    super.key,
  });

  final String name;
  final String? photoPath;
  final double radius;
  final bool isGroup;
  final Color? backgroundColor;
  final Color? foregroundColor;

  static ImageProvider? imageProviderFor(String? path) {
    if (path == null || path.trim().isEmpty) {
      return null;
    }
    final trimmed = path.trim();
    if (trimmed.startsWith('data:')) {
      final comma = trimmed.indexOf(',');
      if (comma != -1) {
        try {
          return MemoryImage(base64Decode(trimmed.substring(comma + 1)));
        } catch (_) {
          return null;
        }
      }
      return null;
    }
    if (trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('blob:')) {
      return NetworkImage(trimmed);
    }
    if (kIsWeb) {
      return NetworkImage(trimmed);
    }
    return FileImage(File(trimmed));
  }

  @override
  Widget build(BuildContext context) {
    final provider = imageProviderFor(photoPath);
    final bg = backgroundColor ?? AppColors.secondarySurface;
    final fg = foregroundColor ?? AppColors.primaryDeep;
    final initials = Initials.fromName(name);

    return Semantics(
      label: name.isEmpty ? AppStrings.profilePhoto : name,
      image: provider != null,
      child: CircleAvatar(
        radius: radius,
        backgroundColor: bg,
        foregroundColor: fg,
        backgroundImage: provider,
        child: provider == null
            ? (isGroup
                ? Icon(
                    Icons.group_outlined,
                    size: radius * 0.95,
                    color: AppColors.primary,
                  )
                : initials.isEmpty
                    ? Icon(Icons.person, size: radius * 1.05, color: fg)
                    : Text(
                        initials,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              color: fg,
                              fontWeight: FontWeight.w700,
                              fontSize: radius * 0.72,
                            ),
                      ))
            : null,
      ),
    );
  }
}
