import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/contact.dart';

final contactsProvider = Provider<List<Contact>>((ref) => const []);
