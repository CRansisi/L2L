import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_colors.dart';
import 'camera_capture_screen.dart';
import 'profile_image_crop_screen.dart';

/// Shared WhatsApp-style profile photo options sheet & camera/gallery+crop flow
/// used for both personal profiles and group profile pictures.
Future<void> showProfilePhotoOptionsSheet(
  BuildContext context, {
  required VoidCallback onCamera,
  required VoidCallback onGallery,
  required VoidCallback onDelete,
}) {
  return showModalBottomSheet<void>(
    context: context,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(
              Icons.camera_alt_outlined,
              color: AppColors.primary,
            ),
            title: const Text(AppStrings.camera),
            onTap: () {
              Navigator.pop(sheetContext);
              onCamera();
            },
          ),
          ListTile(
            leading: const Icon(
              Icons.photo_library_outlined,
              color: AppColors.primary,
            ),
            title: const Text(AppStrings.gallery),
            onTap: () {
              Navigator.pop(sheetContext);
              onGallery();
            },
          ),
          ListTile(
            leading: const Icon(
              Icons.delete_outline,
              color: AppColors.error,
            ),
            title: const Text(
              AppStrings.deletePhoto,
              style: TextStyle(color: AppColors.error),
            ),
            onTap: () {
              Navigator.pop(sheetContext);
              onDelete();
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

Uint8List? _decodeDataUriBytes(String dataUri) {
  final idx = dataUri.indexOf('base64,');
  if (idx == -1) {
    return null;
  }
  try {
    return base64Decode(dataUri.substring(idx + 7));
  } catch (_) {
    return null;
  }
}

Future<String?> _cropPhotoBytes(BuildContext context, Uint8List bytes) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute<String>(
      builder: (_) => ProfileImageCropScreen(imageBytes: bytes),
    ),
  );
}

Future<String?> pickAndCropProfilePhotoFromCamera(BuildContext context) async {
  final capturedDataUri = await Navigator.of(context).push<String>(
    MaterialPageRoute<String>(
      builder: (_) => const CameraCaptureScreen(),
    ),
  );
  if (capturedDataUri == null || !context.mounted) {
    return null;
  }
  final bytes = _decodeDataUriBytes(capturedDataUri);
  if (bytes == null) {
    return capturedDataUri;
  }
  return _cropPhotoBytes(context, bytes);
}

Future<String?> pickAndCropProfilePhotoFromGallery(
  BuildContext context, {
  ImagePicker? picker,
}) async {
  if (!kIsWeb) {
    try {
      final status = await Permission.photos.request();
      if (!status.isGranted && !status.isLimited) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(AppStrings.galleryPermissionDenied),
              action: status.isPermanentlyDenied
                  ? SnackBarAction(
                      label: AppStrings.openSettings,
                      textColor: Colors.white,
                      onPressed: openAppSettings,
                    )
                  : null,
            ),
          );
        }
        return null;
      }
    } on PlatformException {
      // Proceed to system photo picker.
    } on UnimplementedError {
      // Proceed on platforms without permission_handler support.
    }
  }

  try {
    final photo = await (picker ?? ImagePicker()).pickImage(
      source: ImageSource.gallery,
      maxWidth: 1024,
      maxHeight: 1024,
      imageQuality: 90,
    );
    if (photo == null || !context.mounted) {
      return null;
    }
    final bytes = await photo.readAsBytes();
    if (!context.mounted) {
      return null;
    }
    return _cropPhotoBytes(context, bytes);
  } on PlatformException {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(AppStrings.photoError)),
      );
    }
    return null;
  }
}
