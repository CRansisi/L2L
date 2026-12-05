import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_strings.dart';
import '../../core/router/route_names.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../providers/backend_providers.dart';
import '../../providers/chats_provider.dart';
import '../../providers/contacts_provider.dart';
import '../../shared/widgets/app_avatar.dart';
import '../../shared/widgets/primary_button.dart';

class CreateGroupScreen extends ConsumerStatefulWidget {
  const CreateGroupScreen({super.key});

  @override
  ConsumerState<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends ConsumerState<CreateGroupScreen> {
  final _nameController = TextEditingController();
  final _selected = <String>{};
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = AppStrings.requiredField);
      return;
    }
    final repo = ref.read(repositoryProvider);
    if (repo == null || _busy) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await repo.createGroup(name, _selected.toList());
      await ref.read(chatsProvider.notifier).refresh();
      if (mounted) {
        context.pushReplacement(
          RouteNames.chat.replaceFirst(':id', Uri.encodeComponent(id)),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = AppStrings.actionFailed;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final contacts = ref.watch(contactsProvider);
    return Scaffold(
      backgroundColor: AppColors.mainSurface,
      appBar: AppBar(title: const Text(AppStrings.newGroup)),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: _nameController,
                maxLength: 80,
                decoration:
                    const InputDecoration(labelText: AppStrings.groupName),
              ),
            ),
            if (_error != null)
              Text(_error!, style: AppTextStyles.errorText(context)),
            Expanded(
              child: contacts.isEmpty
                  ? const Center(child: Text(AppStrings.noContacts))
                  : ListView(
                      children: [
                        for (final contact in contacts)
                          CheckboxListTile(
                            value: _selected.contains(contact.id),
                            onChanged: (value) => setState(() {
                              if (value ?? false) {
                                _selected.add(contact.id);
                              } else {
                                _selected.remove(contact.id);
                              }
                            }),
                            secondary: AppAvatar(
                              name: contact.name,
                              photoPath: contact.photoPath,
                            ),
                            title: Text(contact.name),
                          ),
                      ],
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: PrimaryButton(
                label: AppStrings.createGroup,
                onPressed: _busy ? null : _create,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
