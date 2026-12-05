import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import '../core/constants/app_strings.dart';
import '../models/voice_snippet.dart';
import 'backend_providers.dart';
import 'profile_provider.dart';

/// Manages short-form voice snippet capture, low-latency Gemini multimodal
/// transcription + translation, and dual-layer user verification state.
class VoiceSnippetNotifier extends AutoDisposeNotifier<VoiceSnippetState> {
  static const maxDurationSeconds = 20;

  AudioRecorder? _recorder;
  Timer? _timer;
  String? _currentPath;
  String _currentMimeType = 'audio/mp4';
  String? _conversationId;

  @override
  VoiceSnippetState build() {
    ref.onDispose(() {
      _timer?.cancel();
      _cleanupTempFile();
      _recorder?.dispose();
    });
    return const VoiceSnippetState();
  }

  AudioRecorder get _audioRecorder => _recorder ??= AudioRecorder();

  Future<bool> _ensureMicPermission() async {
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      final status = await Permission.microphone.request();
      if (!status.isGranted) {
        return false;
      }
    }
    return _audioRecorder.hasPermission();
  }

  Future<void> startRecording({String? conversationId}) async {
    if (state.status == VoiceSnippetStatus.recording ||
        state.status == VoiceSnippetStatus.processing) {
      return;
    }
    _conversationId = conversationId;
    try {
      final granted = await _ensureMicPermission();
      if (!granted) {
        state = const VoiceSnippetState(
          status: VoiceSnippetStatus.error,
          errorMessage: AppStrings.voiceMicDenied,
        );
        return;
      }

      if (kIsWeb) {
        _currentPath = '';
        _currentMimeType = 'audio/webm';
        await _audioRecorder.start(
          const RecordConfig(
            encoder: AudioEncoder.opus,
            bitRate: 64000,
            sampleRate: 16000,
          ),
          path: '',
        );
      } else {
        final dir = await getTemporaryDirectory();
        final filePath =
            '${dir.path}${Platform.pathSeparator}l2l_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
        _currentPath = filePath;
        _currentMimeType = 'audio/mp4';
        await _audioRecorder.start(
          const RecordConfig(
            encoder: AudioEncoder.aacLc,
            bitRate: 64000,
            sampleRate: 16000,
            numChannels: 1,
          ),
          path: filePath,
        );
      }

      state = const VoiceSnippetState(
        status: VoiceSnippetStatus.recording,
        elapsedSeconds: 0,
      );
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        final next = state.elapsedSeconds + 1;
        if (next >= maxDurationSeconds) {
          stopAndProcess();
        } else {
          state = state.copyWith(elapsedSeconds: next);
        }
      });
    } catch (_) {
      _timer?.cancel();
      state = const VoiceSnippetState(
        status: VoiceSnippetStatus.error,
        errorMessage: AppStrings.voiceUnclearDefault,
      );
    }
  }

  Future<void> stopAndProcess() async {
    if (state.status != VoiceSnippetStatus.recording) {
      return;
    }
    _timer?.cancel();
    state = state.copyWith(status: VoiceSnippetStatus.processing, clearError: true);

    try {
      final recordedPath = await _audioRecorder.stop();
      if (recordedPath == null || recordedPath.isEmpty) {
        state = const VoiceSnippetState(
          status: VoiceSnippetStatus.unclear,
          errorMessage: AppStrings.voiceUnclearDefault,
        );
        return;
      }

      final bytes = await _readAudioBytes(recordedPath);
      _cleanupTempFile();
      if (bytes.length < 400) {
        state = const VoiceSnippetState(
          status: VoiceSnippetStatus.unclear,
          errorMessage: AppStrings.voiceUnclearDefault,
        );
        return;
      }

      final repo = ref.read(repositoryProvider);
      if (repo == null || !repo.isSignedIn) {
        state = const VoiceSnippetState(
          status: VoiceSnippetStatus.error,
          errorMessage: AppStrings.actionFailed,
        );
        return;
      }

      var targetLanguage =
          ref.read(profileProvider)?.preferredLanguage?.code ?? 'en';
      if (_conversationId != null && _conversationId!.isNotEmpty) {
        final chatOverride =
            await repo.getConversationLanguage(_conversationId!);
        if (chatOverride != null && chatOverride.isNotEmpty) {
          targetLanguage = chatOverride;
        }
      }
      final result = await repo.transcribeVoice(
        audioBytes: bytes,
        mimeType: _currentMimeType,
        targetLanguage: targetLanguage,
        conversationId: _conversationId,
      );

      if (result.audioUnclear ||
          (result.literalTranscription.isEmpty &&
              result.nativeTranscription.isEmpty)) {
        state = VoiceSnippetState(
          status: VoiceSnippetStatus.unclear,
          result: result,
          errorMessage: result.unclearReason?.isNotEmpty == true
              ? result.unclearReason
              : AppStrings.voiceUnclearDefault,
        );
        return;
      }

      state = VoiceSnippetState(
        status: VoiceSnippetStatus.verifying,
        result: result,
        editedText: result.defaultSendText,
        isEditing: false,
      );
    } catch (_) {
      _cleanupTempFile();
      state = const VoiceSnippetState(
        status: VoiceSnippetStatus.unclear,
        errorMessage: AppStrings.voiceUnclearDefault,
      );
    }
  }

  Future<Uint8List> _readAudioBytes(String path) async {
    if (kIsWeb) {
      final response = await http.get(Uri.parse(path));
      return response.bodyBytes;
    }
    return File(path).readAsBytes();
  }

  void _cleanupTempFile() {
    final path = _currentPath;
    _currentPath = null;
    if (!kIsWeb && path != null && path.isNotEmpty) {
      try {
        final f = File(path);
        if (f.existsSync()) {
          f.deleteSync();
        }
      } catch (_) {
        // Best-effort temp cleanup.
      }
    }
  }

  void toggleEditing() {
    state = state.copyWith(isEditing: !state.isEditing);
  }

  void updateEditedText(String value) {
    state = state.copyWith(editedText: value);
  }

  Future<void> cancel() async {
    _timer?.cancel();
    if (state.status == VoiceSnippetStatus.recording) {
      try {
        await _audioRecorder.stop();
      } catch (_) {}
    }
    _cleanupTempFile();
    state = const VoiceSnippetState();
  }
}

final voiceSnippetProvider =
    AutoDisposeNotifierProvider<VoiceSnippetNotifier, VoiceSnippetState>(
  VoiceSnippetNotifier.new,
);
