import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vibration/vibration.dart';

import '../../models/app_settings.dart';

class NotificationFeedbackService {
  NotificationFeedbackService._();

  static final NotificationFeedbackService instance =
      NotificationFeedbackService._();

  AudioPlayer? _player;
  Timer? _ledTimer;

  /// Emits the currently blinking LED colour when a notification light fires,
  /// providing a visual cue where supported alongside device LED metadata.
  final ValueNotifier<Color?> activeLedBlink = ValueNotifier<Color?>(null);

  AudioPlayer _getPlayer() {
    return _player ??= AudioPlayer();
  }

  Future<void> playTonePreview(NotificationTone tone) async {
    await _playAsset(tone.assetPath);
  }

  Future<void> previewVibration(VibrateMode mode) async {
    await triggerVibration(mode);
  }

  void previewLight(NotificationLight light) {
    triggerLedBlink(light);
  }

  Future<void> playConversationTone(AppSettings settings) async {
    if (!settings.conversationTones) {
      return;
    }
    await _playAsset('sounds/conversation_tone.wav');
  }

  Future<void> playIncomingMessageAlert(AppSettings settings) async {
    if (!settings.messageNotifications) {
      return;
    }
    if (settings.notificationSound) {
      await _playAsset(settings.notificationTone.assetPath);
    }
    await triggerVibration(settings.vibrateMode);
    triggerLedBlink(settings.notificationLight);
  }

  Future<void> _playAsset(String assetPath) async {
    try {
      final player = _getPlayer();
      await player.stop();
      await player.play(AssetSource(assetPath));
    } catch (_) {
      // Ignore in headless tests or environments without audio output.
    }
  }

  Future<void> triggerVibration(VibrateMode mode) async {
    if (mode == VibrateMode.off) {
      return;
    }
    try {
      final hasVibrator = await Vibration.hasVibrator();
      if (hasVibrator == true) {
        final hasAmp = await Vibration.hasAmplitudeControl() == true;
        switch (mode) {
          case VibrateMode.off:
            return;
          case VibrateMode.short:
            await Vibration.vibrate(
              duration: 100,
              amplitude: hasAmp ? 128 : -1,
            );
          case VibrateMode.defaultMode:
            await Vibration.vibrate(
              pattern: [0, 220, 120, 220],
              intensities: hasAmp ? [0, 180, 0, 180] : const [],
            );
          case VibrateMode.long:
            await Vibration.vibrate(
              duration: 700,
              amplitude: hasAmp ? 255 : -1,
            );
        }
        return;
      }
    } catch (_) {
      // Fall back to HapticFeedback below if Vibration plugin is unavailable.
    }

    try {
      switch (mode) {
        case VibrateMode.off:
          return;
        case VibrateMode.short:
          await HapticFeedback.lightImpact();
        case VibrateMode.defaultMode:
          await HapticFeedback.mediumImpact();
        case VibrateMode.long:
          await HapticFeedback.heavyImpact();
      }
    } catch (_) {}
  }

  void clearActiveLed() {
    _ledTimer?.cancel();
    _ledTimer = null;
    activeLedBlink.value = null;
  }

  void triggerLedBlink(NotificationLight light) {
    _ledTimer?.cancel();
    final color = light.color;
    if (color == null) {
      activeLedBlink.value = null;
      return;
    }
    var step = 0;
    activeLedBlink.value = color;
    _ledTimer = Timer.periodic(const Duration(milliseconds: 280), (timer) {
      step += 1;
      if (step >= 5) {
        timer.cancel();
        activeLedBlink.value = null;
      } else {
        activeLedBlink.value = step.isEven ? color : null;
      }
    });
  }
}
