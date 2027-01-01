// The rows of a card that a person fills in: a sign on the left, then a value.
import 'package:material_ui/material_ui.dart';

import 'event_colours.dart';
import 'look.dart';

/// A white card with a line between its rows.
class EditorCard extends StatelessWidget {
  const EditorCard({super.key, required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final edge = context.palette.edge;
    return Material(
      color: context.palette.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: edge),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, row) in rows.indexed) ...[
            if (index > 0) Divider(height: 1, color: edge),
            row,
          ],
        ],
      ),
    );
  }
}

/// One row. With [onTap] all of it can be tapped.
class EditorRow extends StatelessWidget {
  const EditorRow({
    super.key,
    this.icon,
    this.mark,
    this.label,
    this.onTap,
    this.trailing,
    this.hasMarkSpace = true,
    required this.child,
  });

  /// The sign on the left, or [mark] for something else than an icon.
  final IconData? icon;
  final Widget? mark;

  /// What the value is, for a screen reader.
  final String? label;
  final VoidCallback? onTap;
  final Widget? trailing;

  /// Keeps the space of the sign when there is none, under a row that has one.
  final bool hasMarkSpace;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final icon = this.icon, trailing = this.trailing;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              if (hasMarkSpace) ...[
                SizedBox(width: 20, child: icon == null ? mark : EditorIcon(icon)),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Semantics(
                  label: label,
                  button: onTap != null,
                  child: DefaultTextStyle.merge(style: const TextStyle(fontSize: 15), child: child),
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class EditorIcon extends StatelessWidget {
  const EditorIcon(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) => Icon(icon, size: 20, color: context.palette.soft);
}

/// A small square in a colour of the API.
class ColourMark extends StatelessWidget {
  const ColourMark({super.key, required this.colour});

  final String colour;

  @override
  Widget build(BuildContext context) => Center(
    widthFactor: 1,
    heightFactor: 1,
    child: Container(
      width: 16,
      height: 16,
      decoration: BoxDecoration(
        color: eventColours(context, colour).fill,
        borderRadius: BorderRadius.circular(4),
      ),
    ),
  );
}

class EditorSwitch extends StatelessWidget {
  const EditorSwitch({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.hasMarkSpace = true,
  });

  final String label;
  final bool hasMarkSpace;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: EditorRow(
      onTap: () => onChanged(!value),
      hasMarkSpace: hasMarkSpace,
      trailing: Switch(value: value, onChanged: onChanged),
      child: Text(label),
    ),
  );
}

/// Text that is typed right in the row.
class EditorText extends StatelessWidget {
  const EditorText({
    super.key,
    required this.icon,
    required this.hint,
    required this.controller,
    this.isLong = false,
    this.below,
    this.onChanged,
  });

  final IconData icon;
  final String hint;
  final TextEditingController controller;

  /// True for text of several lines.
  final bool isLong;

  /// A note under the text.
  final Widget? below;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => EditorRow(
    icon: icon,
    child: TextField(
      controller: controller,
      minLines: 1,
      maxLines: isLong ? 8 : 1,
      onChanged: (_) => onChanged?.call(),
      textCapitalization: TextCapitalization.sentences,
      style: const TextStyle(fontSize: 15),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: context.palette.soft),
        helper: below,
        border: InputBorder.none,
      ),
    ),
  );
}

/// The title, in large letters at the top of a card.
class TitleField extends StatelessWidget {
  const TitleField({
    super.key,
    required this.controller,
    required this.startsHere,
    this.below,
    this.onChanged,
    required this.onSubmitted,
  });

  final TextEditingController controller;

  /// True puts the cursor here when the page opens.
  final bool startsHere;

  /// A note under the title.
  final Widget? below;
  final VoidCallback? onChanged;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
    child: TextField(
      controller: controller,
      autofocus: startsHere,
      textCapitalization: TextCapitalization.sentences,
      onChanged: (_) => onChanged?.call(),
      onSubmitted: (_) => onSubmitted(),
      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
      decoration: InputDecoration(
        labelText: 'Title',
        floatingLabelBehavior: FloatingLabelBehavior.always,
        labelStyle: TextStyle(fontWeight: FontWeight.w700, color: context.palette.soft),
        helper: below,
        border: InputBorder.none,
        isDense: true,
      ),
    ),
  );
}

/// A row that opens a menu of [choices], each value with its words.
class EditorChoice<T> extends StatelessWidget {
  const EditorChoice({
    super.key,
    this.mark,
    required this.label,
    required this.value,
    required this.choices,
    required this.onChanged,
    this.hasMarkSpace = true,
  });

  final Widget? mark;
  final bool hasMarkSpace;
  final String label;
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
    builder: (context, menu, _) => EditorRow(
      mark: mark,
      hasMarkSpace: hasMarkSpace,
      label: label,
      onTap: () => menu.isOpen ? menu.close() : menu.open(),
      trailing: const EditorIcon(Icons.keyboard_arrow_down),
      child: Text(choices[value] ?? ''),
    ),
  );
}
