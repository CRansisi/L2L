import 'package:flutter/material.dart';

import '../../models/contact.dart';
import '../../shared/widgets/app_avatar.dart';

class ContactTile extends StatelessWidget {
  const ContactTile({
    required this.contact,
    required this.onTap,
    super.key,
  });

  final Contact contact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      minTileHeight: 64,
      leading: AppAvatar(name: contact.name, photoPath: contact.photoPath),
      title: Text(contact.name),
      onTap: onTap,
    );
  }
}
