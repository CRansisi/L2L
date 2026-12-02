import 'package:flutter_riverpod/flutter_riverpod.dart';

enum ChatFilter { all, unread, favourites, groups }

class FilterNotifier extends Notifier<ChatFilter> {
  @override
  ChatFilter build() => ChatFilter.all;

  void select(ChatFilter filter) => state = filter;
}

final filterProvider =
    NotifierProvider<FilterNotifier, ChatFilter>(FilterNotifier.new);
