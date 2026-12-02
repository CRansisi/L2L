import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../providers/filter_provider.dart';

class FilterChips extends ConsumerWidget {
  const FilterChips({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(filterProvider);
    final notifier = ref.read(filterProvider.notifier);
    final labels = {
      ChatFilter.all: AppStrings.all,
      ChatFilter.unread: AppStrings.unread,
      ChatFilter.favourites: AppStrings.favourites,
      ChatFilter.groups: AppStrings.groups,
    };
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: ChatFilter.values.map((filter) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: FilterChip(
              label: Text(labels[filter]!),
              selected: selected == filter,
              onSelected: (_) => notifier.select(filter),
              showCheckmark: false,
              materialTapTargetSize: MaterialTapTargetSize.padded,
            ),
          );
        }).toList(),
      ),
    );
  }
}
