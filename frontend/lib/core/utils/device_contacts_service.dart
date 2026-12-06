import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:permission_handler/permission_handler.dart';

enum DeviceContactSyncResult {
  updated,
  created,
  permissionDenied,
  unsupportedPlatform,
  failed,
}

enum DeviceContactsPermission {
  granted,
  denied,
  permanentlyDenied,
  unsupported,
}

class DeviceContactsResult {
  const DeviceContactsResult({
    required this.permission,
    this.phoneToSavedName = const {},
  });

  final DeviceContactsPermission permission;

  /// Maps normalized last-9-digit phone suffix -> contact name saved on device.
  final Map<String, String> phoneToSavedName;
}

/// Reads and updates the native phone address book on mobile:
/// - `readDeviceContacts()` reads all contacts (with READ_CONTACTS permission)
///   so Link2Lanka only displays contacts present on the device, using the
///   exact name the device owner saved for each contact.
/// - `updateOrCreateContact()` syncs edited contact details back to Android.
class DeviceContactsService {
  DeviceContactsService._();

  static final DeviceContactsService instance = DeviceContactsService._();

  static const _channel =
      MethodChannel('com.bhashabridge.bhasha_bridge/device_contacts');

  Map<String, String> _cachedPhoneToName = const {};

  static bool get isSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static String phoneSuffix(String? raw) {
    if (raw == null || raw.isEmpty) {
      return '';
    }
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) {
      return '';
    }
    return digits.length > 9 ? digits.substring(digits.length - 9) : digits;
  }

  /// Returns the name saved on the device for [rawPhone], if synced.
  String? savedNameForPhone(String? rawPhone) {
    final suffix = phoneSuffix(rawPhone);
    if (suffix.isEmpty) {
      return null;
    }
    final name = _cachedPhoneToName[suffix];
    return (name != null && name.isNotEmpty) ? name : null;
  }

  Future<DeviceContactsResult> readDeviceContacts({
    bool requestPermission = true,
  }) async {
    if (!isSupported) {
      return const DeviceContactsResult(
        permission: DeviceContactsPermission.unsupported,
      );
    }

    try {
      var status = await Permission.contacts.status;
      if (!status.isGranted && !status.isLimited && requestPermission) {
        status = await Permission.contacts.request();
      }
      if (status.isPermanentlyDenied) {
        return const DeviceContactsResult(
          permission: DeviceContactsPermission.permanentlyDenied,
        );
      }
      if (!status.isGranted && !status.isLimited) {
        return const DeviceContactsResult(
          permission: DeviceContactsPermission.denied,
        );
      }

      final contacts = await FlutterContacts.getContacts(
        withProperties: true,
        withPhoto: false,
      );

      final map = <String, String>{};
      for (final c in contacts) {
        final savedName = c.displayName.trim();
        for (final phone in c.phones) {
          final suffix = phoneSuffix(phone.number);
          if (suffix.length < 7) {
            continue;
          }
          if (!map.containsKey(suffix) ||
              (map[suffix]!.isEmpty && savedName.isNotEmpty)) {
            map[suffix] = savedName;
          }
        }
      }

      _cachedPhoneToName = Map.unmodifiable(map);
      return DeviceContactsResult(
        permission: DeviceContactsPermission.granted,
        phoneToSavedName: _cachedPhoneToName,
      );
    } on PlatformException {
      return const DeviceContactsResult(
        permission: DeviceContactsPermission.denied,
      );
    } on MissingPluginException {
      return const DeviceContactsResult(
        permission: DeviceContactsPermission.unsupported,
      );
    } catch (_) {
      return const DeviceContactsResult(
        permission: DeviceContactsPermission.denied,
      );
    }
  }

  static Future<DeviceContactSyncResult> updateOrCreateContact({
    required String oldName,
    required String oldPhone,
    required String newName,
    required String newPhone,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return DeviceContactSyncResult.unsupportedPlatform;
    }

    try {
      final status = await Permission.contacts.request();
      if (!status.isGranted && !status.isLimited) {
        return DeviceContactSyncResult.permissionDenied;
      }

      final result = await _channel.invokeMethod<String>(
        'updateOrCreateContact',
        {
          'oldName': oldName,
          'oldPhone': oldPhone,
          'newName': newName,
          'newPhone': newPhone,
        },
      );
      switch (result) {
        case 'updated':
          return DeviceContactSyncResult.updated;
        case 'created':
          return DeviceContactSyncResult.created;
        case 'permission_denied':
          return DeviceContactSyncResult.permissionDenied;
        default:
          return DeviceContactSyncResult.failed;
      }
    } catch (_) {
      return DeviceContactSyncResult.failed;
    }
  }
}
