import 'package:flutter/material.dart';

class PatientFilterBar extends StatelessWidget {
  final String searchQuery;
  final String? wardFilter;
  final ValueChanged<String> onSearch;
  final ValueChanged<String?> onWardFilter;

  const PatientFilterBar({
    super.key,
    required this.searchQuery,
    required this.wardFilter,
    required this.onSearch,
    required this.onWardFilter,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Column(
        children: [
          SearchBar(
            hintText: 'Search by name or ID',
            leading: const Icon(Icons.search),
            onChanged: onSearch,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _FilterChip(
                label: 'All',
                selected: wardFilter == null,
                onSelected: (_) => onWardFilter(null),
              ),
              const SizedBox(width: 8),
              _FilterChip(
                label: 'Ward 1',
                selected: wardFilter == 'Ward 1',
                onSelected: (_) => onWardFilter('Ward 1'),
              ),
              const SizedBox(width: 8),
              _FilterChip(
                label: 'ICU',
                selected: wardFilter == 'ICU',
                onSelected: (_) => onWardFilter('ICU'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;

  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: onSelected,
    );
  }
}