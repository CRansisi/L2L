import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

enum DeviceContactSyncResult {
  updated,
  created,
  permissionDenied,
  unsupportedPlatform,
  failed,
}

/// Syncs edited contact details to the native phone address book on mobile.
abstract final class DeviceContactsService {
  static const _channel =
      MethodChannel('com.bhashabridge.bhasha_bridge/device_contacts');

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
