import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import 'editor_rows.dart';

/// Shows titles from past events under a title field, while the person types
/// in it. A tap fills the title in.
class TitleSuggestions extends StatefulWidget {
  const TitleSuggestions({
    super.key,
    required this.data,
    required this.controller,
    required this.field,
    this.isOn = true,
  });

  final CalendarData data;

  /// Of [field].
  final TextEditingController controller;
  final Widget field;

  /// Without it there is only the field.
  final bool isOn;

  @override
  State<TitleSuggestions> createState() => _TitleSuggestionsState();
}

class _TitleSuggestionsState extends State<TitleSuggestions> {
  /// The title when it was last looked at. The cursor tells its moves too.
  late String _title = widget.controller.text;
  List<String> _titles = const [];

  /// True while the person is in the field or on a suggestion.
  bool _hasFocus = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_suggest);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_suggest);
    super.dispose();
  }

  void _suggest() {
    final title = widget.controller.text;
    if (title == _title) return;
    _title = title;
    setState(() => _titles = widget.data.suggestTitlesFor(title));
  }

  void _pick(String title) {
    widget.controller.value = TextEditingValue(
      text: title,
      selection: TextSelection.collapsed(offset: title.length),
    );
    setState(() => _titles = const []);
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    // In a browser the field would get another parent when the first suggestion
    // comes, and lose the focus and what was typed.
    includeSemantics: false,
    onFocusChange: (hasFocus) => setState(() => _hasFocus = hasFocus),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.field,
        if (widget.isOn && _hasFocus)
          for (final title in _titles) _buildSuggestion(title),
      ],
    ),
  );

  /// Counts as a part of the field, or a click would first take the focus away
  /// and with it the suggestion.
  Widget _buildSuggestion(String title) => TextFieldTapRegion(
    child: EditorRow(
      icon: Icons.history,
      onTap: () => _pick(title),
      child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
    ),
  );
}
