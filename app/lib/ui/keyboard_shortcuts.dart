// The keys of the calendar screen. They are the same as in Google Calendar,
// where it has them.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'look.dart';

/// Calls [actions] when a person presses a key by itself, unless another screen
/// is on top. While they type, only Esc counts.
class KeyboardShortcuts extends StatefulWidget {
  const KeyboardShortcuts({
    super.key,
    required this.actions,
    required this.onUndo,
    required this.onPrint,
    required this.child,
  });

  final Map<LogicalKeyboardKey, VoidCallback> actions;

  /// For Ctrl+Z too, or Cmd+Z on a Mac.
  final VoidCallback onUndo;

  /// For Ctrl+P, or Cmd+P on a Mac. The browser would print only what it sees.
  final VoidCallback onPrint;
  final Widget child;

  @override
  State<KeyboardShortcuts> createState() => _KeyboardShortcutsState();
}

class _KeyboardShortcutsState extends State<KeyboardShortcuts> {
  @override
  void initState() {
    super.initState();
    // Not a Focus widget: a click on an empty place would take the focus away.
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  /// Returns true when the key did something, so the browser leaves it alone.
  bool _onKey(KeyEvent event) {
    final isOnTop = ModalRoute.of(context)?.isCurrent ?? true;
    if (event is! KeyDownEvent || !isOnTop) return false;
    if (_isTyping() && event.logicalKey != LogicalKeyboardKey.escape) return false;
    final keyboard = HardwareKeyboard.instance;
    final hasControl = keyboard.isControlPressed || keyboard.isMetaPressed;
    if (keyboard.isAltPressed) return false;
    var key = event.logicalKey;
    if (hasControl) {
      if (key == LogicalKeyboardKey.keyP) {
        widget.onPrint();
        return true;
      }
      if (key != LogicalKeyboardKey.keyZ) return false;
      widget.onUndo();
      return true;
    }
    // Android names the key and not the character.
    final isSlash = key == LogicalKeyboardKey.slash;
    if (isSlash && keyboard.isShiftPressed) key = LogicalKeyboardKey.question;
    final action = key == LogicalKeyboardKey.keyZ ? widget.onUndo : widget.actions[key];
    if (action == null) return false;
    action();
    return true;
  }

  bool _isTyping() {
    final focused = FocusManager.instance.primaryFocus?.context;
    return focused?.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

const _quickAddHelp = ('q', 'Type an event, and let Kevin fill it in');

const _help = [
  ('d, w, m, y', 'Day, week, month or year'),
  ('a, x', 'Schedule, or the custom view'),
  ('t', 'Today'),
  ('j or n, k or p', 'Forward, or back'),
  ('g', 'Go to a date'),
  ('Arrows, Enter', 'Walk over the events, and open one'),
  ('/', 'Search'),
  ('c', 'Create an event'),
  _quickAddHelp,
  ('e', 'Edit the open event'),
  ('Delete', 'Delete the open event'),
  ('Ctrl+S', 'Save the event'),
  ('z or Ctrl+Z', 'Undo, while it is offered'),
  ('Ctrl+P', 'Print the days on the screen'),
  ('r', 'Load again'),
  ('s', 'Settings'),
  ('+', 'Add a calendar'),
  ('Esc', 'Close'),
  ('?', 'This list'),
];

/// Lists what each key does.
Future<void> showKeyboardHelp(BuildContext context, {required bool hasKevin}) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Keyboard shortcuts'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          for (final (keys, action) in _help)
            if (hasKevin || (keys, action) != _quickAddHelp)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 128,
                    child: Text(keys, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  SizedBox(
                    width: 200,
                    child: Text(action, style: TextStyle(color: context.palette.soft)),
                  ),
                ],
              ),
        ],
      ),
    ),
    actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
  ),
);
