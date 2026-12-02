import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/constants/app_strings.dart';
import '../../core/utils/initials.dart';

class AppAvatar extends StatelessWidget {
  const AppAvatar({
    required this.name,
    this.photoPath,
    this.radius = 24,
    super.key,
  });

  final String name;
  final String? photoPath;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final path = photoPath;
    return Semantics(
      label: name.isEmpty ? AppStrings.profilePhoto : name,
      image: path != null,
      child: CircleAvatar(
        radius: radius,
        backgroundImage: path == null ? null : FileImage(File(path)),
        child: path == null
            ? Text(
                Initials.fromName(name),
                style: Theme.of(context).textTheme.titleMedium,
              )
            : null,
      ),
    );
  }
}
