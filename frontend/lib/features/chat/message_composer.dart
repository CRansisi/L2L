import 'package:flutter/material.dart';

import '../../core/constants/app_limits.dart';
import '../../core/constants/app_strings.dart';

class MessageComposer extends StatefulWidget {
  const MessageComposer({
    required this.onSend,
    super.key,
  });

  final ValueChanged<String> onSend;

  @override
  State<MessageComposer> createState() => _MessageComposerState();
}

class _MessageComposerState extends State<MessageComposer> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _send() {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      return;
    }
    widget.onSend(text);
    _controller.clear();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                minLines: 1,
                maxLines: 4,
                maxLength: AppLimits.messageCharacters,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.newline,
                decoration: const InputDecoration(
                  hintText: AppStrings.messageHint,
                  counterText: '',
                ),
              ),
            ),
            const SizedBox(width: 8),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  label: AppStrings.messageCharacterCount(
                    _controller.text.length,
                    AppLimits.messageCharacters,
                  ),
                  child: Text(
                    AppStrings.messageCount(
                      _controller.text.length,
                      AppLimits.messageCharacters,
                    ),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
                IconButton(
                  tooltip: AppStrings.send,
                  onPressed: _controller.text.trim().isEmpty ? null : _send,
                  icon: const Icon(Icons.send),
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
