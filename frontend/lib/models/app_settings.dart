class AppSettings {
  const AppSettings({
    this.showOriginalByDefault = false,
    this.messageNotifications = true,
    this.notificationSound = true,
    this.translatedPreview = true,
  });

  final bool showOriginalByDefault;
  final bool messageNotifications;
  final bool notificationSound;
  final bool translatedPreview;

  AppSettings copyWith({
    bool? showOriginalByDefault,
    bool? messageNotifications,
    bool? notificationSound,
    bool? translatedPreview,
  }) {
    return AppSettings(
      showOriginalByDefault:
          showOriginalByDefault ?? this.showOriginalByDefault,
      messageNotifications: messageNotifications ?? this.messageNotifications,
      notificationSound: notificationSound ?? this.notificationSound,
      translatedPreview: translatedPreview ?? this.translatedPreview,
    );
  }
}
