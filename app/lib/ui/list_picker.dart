// A long list to pick from, with a field to search in it.
import 'package:material_ui/material_ui.dart';

import 'look.dart';
import 'widgets.dart';

class ListChoice<T> {
  const ListChoice({required this.value, required this.title, this.subtitle});

  final T value;
  final String title;
  final String? subtitle;

  /// Whether every one of [words] is in it. They are in lower case.
  bool hasAll(List<String> words) {
    final ownWords = '$title ${subtitle ?? ''}'.toLowerCase().replaceAll('_', ' ');
    return words.every(ownWords.contains);
  }
}

/// Shows what [load] brings. Returns null when the person goes back.
Future<T?> pickFromList<T>(
  BuildContext context, {
  required String label,
  required Future<List<ListChoice<T>>> Function() load,
}) => showDialog<T>(
  context: context,
  builder: (_) => Dialog(
    backgroundColor: context.palette.bg,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420, maxHeight: 560),
      child: _SearchedList<T>(label: label, load: load),
    ),
  ),
);

class _SearchedList<T> extends StatefulWidget {
  const _SearchedList({required this.label, required this.load});

  final String label;
  final Future<List<ListChoice<T>>> Function() load;

  @override
  State<_SearchedList<T>> createState() => _SearchedListState<T>();
}

class _SearchedListState<T> extends State<_SearchedList<T>> {
  List<ListChoice<T>> _choices = const [];
  String _search = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final choices = await callHome(context, widget.load);
    if (choices != null && mounted) setState(() => _choices = choices);
  }

  @override
  Widget build(BuildContext context) {
    final words = _search.toLowerCase().split(' ');
    final found = _choices.where((choice) => choice.hasAll(words)).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            autofocus: true,
            onChanged: (words) => setState(() => _search = words),
            decoration: InputDecoration(
              labelText: widget.label,
              prefixIcon: const Icon(Icons.search),
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: found.length,
            itemBuilder: (context, index) {
              final choice = found[index];
              final subtitle = choice.subtitle;
              return ListTile(
                title: Text(choice.title),
                subtitle: subtitle == null ? null : Text(subtitle),
                onTap: () => Navigator.of(context).pop(choice.value),
              );
            },
          ),
        ),
      ],
    );
  }
}
