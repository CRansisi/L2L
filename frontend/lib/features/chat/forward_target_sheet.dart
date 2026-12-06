import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/constants/app_strings.dart';
import '../../providers/backend_providers.dart';
import '../../providers/chats_provider.dart';
import '../../providers/contacts_provider.dart';
import '../../shared/widgets/app_avatar.dart';

/// Prompts the user to pick an existing chat or contact to forward items to.
Future<String?> pickForwardTargetChat(
  BuildContext context,
  WidgetRef ref, {
  String title = 'Forward to',
}) async {
  final chats = ref.read(chatsProvider);
  final contacts = ref.read(contactsProvider);
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
            child: Text(
              title,
              style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
          if (chats.isEmpty && contacts.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(AppStrings.noChats),
            )
          else
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final chat in chats)
                    ListTile(
                      leading: AppAvatar(
                        name: chat.name,
                        photoPath: chat.photoPath,
                        radius: 20,
                        isGroup: chat.isGroup,
                      ),
                      title: Text(chat.name),
                      subtitle: Text(
                        chat.isGroup
                            ? AppStrings.groupChatSubtitle
                            : AppStrings.directChatSubtitle,
                      ),
                      onTap: () => Navigator.pop(sheetContext, chat.id),
                    ),
                  for (final contact in contacts)
                    if (!chats.any((c) => c.otherUserId == contact.id))
                      ListTile(
                        leading: AppAvatar(
                          name: contact.name,
                          photoPath: contact.photoPath,
                          radius: 20,
                        ),
                        title: Text(contact.name),
                        onTap: () async {
                          final repo = ref.read(repositoryProvider);
                          if (repo == null) {
                            return;
                          }
                          final id = await repo.createDirect(contact.id);
                          if (sheetContext.mounted) {
                            Navigator.pop(sheetContext, id);
                          }
                        },
                      ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

/// Decodes a `data:` URI or downloads bytes for an image URL.
Future<Uint8List?> fetchImageBytesFromUrl(String url) async {
  final trimmed = url.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  if (trimmed.startsWith('data:')) {
    final comma = trimmed.indexOf(',');
    if (comma == -1) {
      return null;
    }
    try {
      return base64Decode(trimmed.substring(comma + 1));
    } catch (_) {
      return null;
    }
  }
  try {
    final res = await http.get(Uri.parse(trimmed));
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return res.bodyBytes;
    }
  } catch (_) {}
  return null;
}
