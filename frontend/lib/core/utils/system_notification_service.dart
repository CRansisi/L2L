import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../models/app_settings.dart';

/// Posts native Android heads-up & lock-screen message notifications.
///
/// - Screen ON (even over other apps): `Importance.max` + `Priority.high`
///   triggers an Android heads-up popup banner at the top of the display.
/// - Screen OFF: `NotificationVisibility.public` (when previews are enabled)
///   or `private` (when hidden) + `AndroidNotificationCategory.message` displays
///   the notification card on the lock screen / ambient display.
/// - Safe no-op on Web and in headless widget tests.
class SystemNotificationService {
  SystemNotificationService._();

  static final SystemNotificationService instance =
      SystemNotificationService._();

  static const _channelId = 'l2l_messages_high';
  static const _channelName = 'Link2Lanka Messages';
  static const _channelDescription =
      'Heads-up and lock-screen popups for incoming translated messages.';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  ValueChanged<String>? _onChatTap;

  /// Currently open chat id while app is foregrounded, so we avoid popping up
  /// a redundant banner for the conversation the user is actively reading.
  String? activeChatId;

  bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  Future<void> initialize({ValueChanged<String>? onChatTap}) async {
    if (onChatTap != null) {
      _onChatTap = onChatTap;
    }
    if (!_isAndroid || _initialized) {
      return;
    }
    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const settings = InitializationSettings(android: androidInit);
      await _plugin.initialize(
        settings,
        onDidReceiveNotificationResponse: (response) {
          final chatId = response.payload;
          if (chatId != null && chatId.isNotEmpty) {
            _onChatTap?.call(chatId);
          }
        },
      );

      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            _channelId,
            _channelName,
            description: _channelDescription,
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
            enableLights: true,
            showBadge: true,
          ),
        );
        // Requests POST_NOTIFICATIONS runtime permission on Android 13+.
        await androidPlugin.requestNotificationsPermission();
      }
      _initialized = true;
    } catch (_) {
      // Ignore in headless tests or unsupported runtimes.
    }
  }

  void setOnChatTap(ValueChanged<String>? handler) {
    _onChatTap = handler;
  }

  /// Displays a heads-up + lock-screen popup notification for an incoming chat.
  Future<void> showMessageNotification({
    required String chatId,
    required String title,
    required String body,
    required AppSettings settings,
  }) async {
    if (!_isAndroid || !settings.messageNotifications) {
      return;
    }
    if (!_initialized) {
      await initialize();
      if (!_initialized) {
        return;
      }
    }

    final displayTitle = title.trim().isEmpty ? 'Link2Lanka' : title.trim();
    final displayBody = settings.translatedPreview && body.trim().isNotEmpty
        ? body.trim()
        : 'New message';

    final ledColor = settings.notificationLight.color;
    final enableVibration = settings.vibrateMode != VibrateMode.off;

    final androidDetails = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDescription,
      importance: Importance.max,
      priority: Priority.high,
      category: AndroidNotificationCategory.message,
      visibility: settings.translatedPreview
          ? NotificationVisibility.public
          : NotificationVisibility.private,
      playSound: settings.notificationSound,
      enableVibration: enableVibration,
      enableLights: ledColor != null,
      ledColor: ledColor,
      ledOnMs: ledColor != null ? 600 : null,
      ledOffMs: ledColor != null ? 1000 : null,
      ticker: '$displayTitle: $displayBody',
      styleInformation: BigTextStyleInformation(
        displayBody,
        contentTitle: displayTitle,
      ),
      autoCancel: true,
    );

    try {
      await _plugin.show(
        chatId.hashCode & 0x7fffffff,
        displayTitle,
        displayBody,
        NotificationDetails(android: androidDetails),
        payload: chatId,
      );
    } catch (_) {
      // Never break messaging if OS notification posting fails.
    }
  }

  /// Cancels any active notification for [chatId] once the user opens that chat.
  Future<void> clearChatNotification(String chatId) async {
    if (!_isAndroid || !_initialized) {
      return;
    }
    try {
      await _plugin.cancel(chatId.hashCode & 0x7fffffff);
    } catch (_) {}
  }
}
