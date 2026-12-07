import 'package:flutter/material.dart';

enum MessageFontSize {
  small('Small', 13.0),
  medium('Medium', 15.0),
  large('Large', 17.5),
  extraLarge('Extra Large', 20.0);

  const MessageFontSize(this.label, this.fontSize);

  final String label;
  final double fontSize;

  static MessageFontSize fromName(String? value) {
    for (final item in values) {
      if (item.name == value) {
        return item;
      }
    }
    return MessageFontSize.medium;
  }
}

enum TranslationStyle {
  natural('Natural', 'natural'),
  formal('Formal', 'formal'),
  casual('Casual', 'casual');

  const TranslationStyle(this.label, this.apiValue);

  final String label;
  final String apiValue;

  static TranslationStyle fromApi(String? value) {
    for (final item in values) {
      if (item.apiValue == value || item.name == value) {
        return item;
      }
    }
    return TranslationStyle.natural;
  }
}

enum NotificationTone {
  tone1('Tone 1', 'sounds/tone_1.wav'),
  tone2('Tone 2', 'sounds/tone_2.wav'),
  tone3('Tone 3', 'sounds/tone_3.wav');

  const NotificationTone(this.label, this.assetPath);

  final String label;
  final String assetPath;

  static NotificationTone fromName(String? value) {
    for (final item in values) {
      if (item.name == value) {
        return item;
      }
    }
    return NotificationTone.tone1;
  }
}

enum VibrateMode {
  off('Off', 'No vibration (good for meetings or sleeping)', 0),
  defaultMode(
    'Default',
    'Standard vibration pattern matching other apps',
    250,
  ),
  short('Short', 'One quick subtle buzz for quiet places', 100),
  long('Long', 'Longer, stronger buzz so you never miss alerts', 700);

  const VibrateMode(this.label, this.description, this.durationMs);

  final String label;
  final String description;
  final int durationMs;

  static VibrateMode fromName(String? value) {
    for (final item in values) {
      if (item.name == value) {
        return item;
      }
    }
    return VibrateMode.defaultMode;
  }
}

enum NotificationLight {
  none('None', 'No blinking light', null),
  white('White', 'Neutral, easy-to-see alert light', Color(0xFFFFFFFF)),
  red('Red', 'Eye-catching alert for important chats', Color(0xFFEF4444)),
  yellow('Yellow', 'Softer alert for non-urgent messages', Color(0xFFFACC15)),
  green('Green', 'Classic messaging alert colour', Color(0xFF22C55E)),
  cyan('Cyan', 'Light blue-green that stands out in the dark', Color(0xFF06B6D4)),
  blue('Blue', 'Calm colour distinct from SMS or email', Color(0xFF3B82F6)),
  purple('Purple', 'Uncommon colour easy to tell apart', Color(0xFFA855F7));

  const NotificationLight(this.label, this.description, this.color);

  final String label;
  final String description;
  final Color? color;

  static NotificationLight fromName(String? value) {
    for (final item in values) {
      if (item.name == value) {
        return item;
      }
    }
    return NotificationLight.none;
  }
}

class AppSettings {
  const AppSettings({
    this.showOriginalByDefault = false,
    this.messageNotifications = true,
    this.notificationSound = true,
    this.translatedPreview = true,
    this.conversationTones = true,
    this.notificationTone = NotificationTone.tone1,
    this.vibrateMode = VibrateMode.defaultMode,
    this.notificationLight = NotificationLight.none,
    this.fontSize = MessageFontSize.medium,
    this.showTimestamps = true,
    this.showTranslationLabels = true,
    this.compactMode = false,
    this.translationStyle = TranslationStyle.natural,
    this.e2eeEnabled = false,
  });

  final bool showOriginalByDefault;
  final bool messageNotifications;
  final bool notificationSound;
  final bool translatedPreview;
  final bool conversationTones;
  final NotificationTone notificationTone;
  final VibrateMode vibrateMode;
  final NotificationLight notificationLight;
  final MessageFontSize fontSize;
  final bool showTimestamps;
  final bool showTranslationLabels;
  final bool compactMode;
  final TranslationStyle translationStyle;
  final bool e2eeEnabled;

  AppSettings copyWith({
    bool? showOriginalByDefault,
    bool? messageNotifications,
    bool? notificationSound,
    bool? translatedPreview,
    bool? conversationTones,
    NotificationTone? notificationTone,
    VibrateMode? vibrateMode,
    NotificationLight? notificationLight,
    MessageFontSize? fontSize,
    bool? showTimestamps,
    bool? showTranslationLabels,
    bool? compactMode,
    TranslationStyle? translationStyle,
    bool? e2eeEnabled,
  }) {
    return AppSettings(
      showOriginalByDefault:
          showOriginalByDefault ?? this.showOriginalByDefault,
      messageNotifications: messageNotifications ?? this.messageNotifications,
      notificationSound: notificationSound ?? this.notificationSound,
      translatedPreview: translatedPreview ?? this.translatedPreview,
      conversationTones: conversationTones ?? this.conversationTones,
      notificationTone: notificationTone ?? this.notificationTone,
      vibrateMode: vibrateMode ?? this.vibrateMode,
      notificationLight: notificationLight ?? this.notificationLight,
      fontSize: fontSize ?? this.fontSize,
      showTimestamps: showTimestamps ?? this.showTimestamps,
      showTranslationLabels:
          showTranslationLabels ?? this.showTranslationLabels,
      compactMode: compactMode ?? this.compactMode,
      translationStyle: translationStyle ?? this.translationStyle,
      e2eeEnabled: e2eeEnabled ?? this.e2eeEnabled,
    );
  }

  Map<String, dynamic> toJson() => {
        'show_original': showOriginalByDefault,
        'message_notifications': messageNotifications,
        'notification_sound': notificationSound,
        'translated_preview': translatedPreview,
        'conversation_tones': conversationTones,
        'notification_tone': notificationTone.name,
        'vibrate_mode': vibrateMode.name,
        'notification_light': notificationLight.name,
        'notification_light_argb': notificationLight.color?.toARGB32(),
        'message_font_size': fontSize.name,
        'show_timestamps': showTimestamps,
        'show_translation_labels': showTranslationLabels,
        'compact_mode': compactMode,
        'translation_style': translationStyle.apiValue,
        'e2ee_enabled': e2eeEnabled,
      };

  factory AppSettings.fromJson(
    Map<String, dynamic> json, {
    String? preferredStyle,
  }) {
    return AppSettings(
      showOriginalByDefault: json['show_original'] as bool? ?? false,
      messageNotifications: json['message_notifications'] as bool? ?? true,
      notificationSound: json['notification_sound'] as bool? ?? true,
      translatedPreview: json['translated_preview'] as bool? ?? true,
      conversationTones: json['conversation_tones'] as bool? ?? true,
      notificationTone: NotificationTone.fromName(
        json['notification_tone'] as String?,
      ),
      vibrateMode: VibrateMode.fromName(json['vibrate_mode'] as String?),
      notificationLight: NotificationLight.fromName(
        json['notification_light'] as String?,
      ),
      fontSize: MessageFontSize.fromName(json['message_font_size'] as String?),
      showTimestamps: json['show_timestamps'] as bool? ?? true,
      showTranslationLabels: json['show_translation_labels'] as bool? ?? true,
      compactMode: json['compact_mode'] as bool? ?? false,
      translationStyle: TranslationStyle.fromApi(
        preferredStyle ?? (json['translation_style'] as String?),
      ),
      e2eeEnabled: json['e2ee_enabled'] as bool? ?? false,
    );
  }
}
