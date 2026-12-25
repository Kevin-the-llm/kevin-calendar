// The rows of the settings screens.
import 'package:material_ui/material_ui.dart';

import 'editor_rows.dart';
import 'look.dart';

/// A setting with its value on the right.
class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.name,
    required this.value,
    required this.onTap,
    this.onClear,
  });

  final String name;
  final String value;
  final VoidCallback onTap;

  /// Takes the value away. Null when there is none.
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final onClear = this.onClear;
    return EditorRow(
      onTap: onTap,
      hasMarkSpace: false,
      trailing: onClear == null
          ? const EditorIcon(Icons.keyboard_arrow_down)
          : IconButton(tooltip: 'Remove', icon: const EditorIcon(Icons.close), onPressed: onClear),
      child: Row(
        spacing: 12,
        children: [
          Expanded(child: Text(name)),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(color: context.palette.soft),
            ),
          ),
        ],
      ),
    );
  }
}

/// A setting whose [choices] are in a menu, each value with its words.
class SettingChoice<T> extends StatelessWidget {
  const SettingChoice({
    super.key,
    required this.name,
    required this.value,
    required this.choices,
    required this.onChanged,
  });

  final String name;
  final T value;
  final Map<T, String> choices;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final MapEntry(key: choice, value: words) in choices.entries)
        MenuItemButton(
          onPressed: () => onChanged(choice),
          trailingIcon: choice == value ? const Icon(Icons.check, size: 18) : null,
          child: Text(words),
        ),
    ],
    builder: (context, menu, _) => SettingRow(
      name: name,
      value: choices[value] ?? '$value',
      onTap: () => menu.isOpen ? menu.close() : menu.open(),
    ),
  );
}

/// A small title over a card of settings.
class SettingsHeading extends StatelessWidget {
  const SettingsHeading(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      header: true,
      child: Text(
        words,
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: context.palette.soft),
      ),
    ),
  );
}
