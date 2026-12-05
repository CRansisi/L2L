import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bhasha_bridge/app.dart';
import 'package:bhasha_bridge/core/constants/app_strings.dart';
import 'package:bhasha_bridge/features/chat/voice_snippet_panel.dart';
import 'package:bhasha_bridge/models/voice_snippet.dart';
import 'package:bhasha_bridge/providers/voice_snippet_provider.dart';

class _FakeVoiceNotifier extends VoiceSnippetNotifier {
  _FakeVoiceNotifier(this._initial);

  final VoiceSnippetState _initial;

  @override
  VoiceSnippetState build() => _initial;
}

void main() {
  testWidgets('App starts on the splash screen and moves to account creation',
      (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: BhashaBridgeApp()));
    expect(find.text(AppStrings.appName), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.createAccountTitle), findsOneWidget);
  });

  testWidgets(
      'VoiceSnippetPanel renders dual-layer transcription + meaning check and confirms',
      (WidgetTester tester) async {
    String? confirmedText;
    const sample = VoiceSnippetResult(
      detectedLanguage: 'si-Latn',
      literalTranscription: 'mokada wune meeting eka, hodata karagaththadha?',
      nativeTranscription: 'මොකද වුණේ meeting එක, හොඳට කරගත්තද?',
      meaningConfirmation:
          'What happened to the meeting? Did you pull it off well?',
      preferredTranslation:
          'What happened to the meeting? Did you pull it off well?',
      audioUnclear: false,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          voiceSnippetProvider.overrideWith(
            () => _FakeVoiceNotifier(
              VoiceSnippetState(
                status: VoiceSnippetStatus.verifying,
                result: sample,
                editedText: sample.defaultSendText,
              ),
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: VoiceSnippetPanel(
              conversationId: 'c1',
              onConfirmSend: (text) => confirmedText = text,
            ),
          ),
        ),
      ),
    );

    expect(
      find.text('mokada wune meeting eka, hodata karagaththadha?'),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'What happened to the meeting? Did you pull it off well?',
      ),
      findsWidgets,
    );
    expect(find.text(AppStrings.voiceConfirmExact), findsOneWidget);
    expect(find.text(AppStrings.voiceCheckAgain), findsOneWidget);

    await tester.tap(find.text(AppStrings.voiceConfirmExact));
    await tester.pump();
    expect(
      confirmedText,
      'What happened to the meeting? Did you pull it off well?',
    );
  });

  testWidgets('VoiceSnippetPanel shows Check again retry on unclear audio',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          voiceSnippetProvider.overrideWith(
            () => _FakeVoiceNotifier(
              const VoiceSnippetState(
                status: VoiceSnippetStatus.unclear,
                errorMessage: 'Background noise was too loud.',
              ),
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: VoiceSnippetPanel(
              conversationId: 'c1',
              onConfirmSend: (_) {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('Background noise was too loud.'), findsOneWidget);
    expect(find.text(AppStrings.voiceCheckAgain), findsOneWidget);
  });
}
