import 'package:flutter/material.dart';
import '../../../app/destination_category.dart';
import '../../../app/widgets.dart';
import '../../../models/destination.dart';

/// Searchable list of the places on a floor.
class DestinationList extends StatefulWidget {
  final List<Destination> destinations;
  final ValueChanged<Destination> onSelected;

  const DestinationList({super.key, required this.destinations, required this.onSelected});

  @override
  State<DestinationList> createState() => _DestinationListState();
}

class _DestinationListState extends State<DestinationList> {
  final _search = TextEditingController();
  String? _category;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final categories = {for (final d in widget.destinations) d.category}.toList()..sort();
    final matches = [
      for (final d in widget.destinations)
        if ((_category == null || d.category == _category) &&
            (d.name.toLowerCase().contains(query) || d.category.toLowerCase().contains(query)))
          d,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SearchBar(
            controller: _search,
            hintText: 'Search for a room',
            elevation: const WidgetStatePropertyAll(0),
            leading: const Icon(Icons.search),
            trailing: [
              if (query.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.clear),
                  tooltip: 'Clear search',
                  onPressed: () => setState(_search.clear),
                ),
            ],
            onChanged: (_) => setState(() {}),
          ),
        ),
        if (categories.length > 1)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(children: [
              for (final category in categories)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(category),
                    selected: category == _category,
                    onSelected: (selected) => setState(() => _category = selected ? category : null),
                  ),
                ),
            ]),
          ),
        const SizedBox(height: 8),
        Expanded(
          child: matches.isEmpty
              ? const SingleChildScrollView(
                  child: EmptyState(
                    icon: Icons.search_off,
                    title: 'No match',
                    text: 'Try another name, or clear the filter.',
                  ),
                )
              : ListView.builder(
                  itemCount: matches.length,
                  itemBuilder: (context, index) {
                    final destination = matches[index];
                    return ListTile(
                      leading: CircleAvatar(child: Icon(categoryIcon(destination.category))),
                      title: Text(destination.name),
                      subtitle: Text(destination.category),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => widget.onSelected(destination),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
