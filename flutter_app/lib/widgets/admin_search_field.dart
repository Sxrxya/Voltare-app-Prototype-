import 'package:material_ui/material_ui.dart';

/// The search box shown on every admin page. [onSearch] runs from the button,
/// the keyboard and the clear icon; [onChanged] also filters while typing.
class AdminSearchField extends StatelessWidget {
  const AdminSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onSearch,
    this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final VoidCallback onSearch;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) => Row(children: [
        Expanded(
          child: TextField(
            controller: controller,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => onSearch(),
            onChanged: (_) => onChanged?.call(),
            decoration: InputDecoration(
              hintText: hint,
              prefixIcon: constraints.maxWidth < 320
                  ? null
                  : const Icon(Icons.search_rounded),
              suffixIcon: ValueListenableBuilder(
                valueListenable: controller,
                builder: (_, value, __) => value.text.isEmpty
                    ? const SizedBox.shrink()
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          controller.clear();
                          onSearch();
                        },
                      ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (constraints.maxWidth < 320)
          IconButton.filled(
            tooltip: 'Search',
            onPressed: onSearch,
            icon: const Icon(Icons.search_rounded),
          )
        else
          FilledButton(onPressed: onSearch, child: const Text('Search')),
      ]));
}

/// Whether any of [values] contains what the administrator typed.
bool matchesSearch(TextEditingController search, Iterable<Object?> values) {
  final query = search.text.trim().toLowerCase();
  return query.isEmpty ||
      values.any((value) => '${value ?? ''}'.toLowerCase().contains(query));
}
