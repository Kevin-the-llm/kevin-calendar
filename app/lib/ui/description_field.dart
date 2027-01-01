// The description in the editor: a text whose marks show what they do, with
// buttons for them while it is being typed.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/text_marks.dart';
import '../data/web_links.dart';
import 'editor_rows.dart';
import 'look.dart';
import 'mark_edits.dart';

/// Shows **bold** in bold, with the marks faint.
class DescriptionController extends TextEditingController {
  DescriptionController({super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final composing = withComposing && value.isComposingRangeValid
        ? value.composing
        : TextRange.empty;
    final spans = <TextSpan>[];
    var runStart = 0;
    for (final run in readMarks(text)) {
      final runEnd = runStart + run.text.length;
      // The keyboard underlines the word that it may still change.
      final from = composing.start.clamp(runStart, runEnd);
      final to = composing.end.clamp(runStart, runEnd);
      final look = _styleOf(run, context.palette);
      spans.add(TextSpan(text: text.substring(runStart, from), style: look));
      spans.add(
        TextSpan(
          text: text.substring(from, to),
          style: look.copyWith(decoration: TextDecoration.underline),
        ),
      );
      spans.add(TextSpan(text: text.substring(to, runEnd), style: look));
      runStart = runEnd;
    }
    return TextSpan(style: style, children: spans);
  }

  TextStyle _styleOf(TextRun run, CalPalette palette) {
    if (run.isMark) return TextStyle(color: palette.soft);
    return TextStyle(
      fontWeight: run.isBold ? FontWeight.w800 : null,
      fontStyle: run.isItalic ? FontStyle.italic : null,
      color: run.link == null ? null : palette.accent,
    );
  }
}

/// The row of the editor for the description.
class DescriptionField extends StatefulWidget {
  const DescriptionField({super.key, required this.controller});

  final DescriptionController controller;

  @override
  State<DescriptionField> createState() => _DescriptionFieldState();
}

class _DescriptionFieldState extends State<DescriptionField> {
  final _textFocus = FocusNode();
  bool _isInUse = false;

  @override
  void dispose() {
    _textFocus.dispose();
    super.dispose();
  }

  void _toggle(String mark) => widget.controller.value = toggleMark(widget.controller.value, mark);

  void _toggleList({required bool isNumbered}) =>
      widget.controller.value = toggleList(widget.controller.value, isNumbered: isNumbered);

  void _press(VoidCallback change) {
    change();
    _returnToText();
  }

  /// Lets the person type on after a button or the dialog.
  Future<void> _returnToText() async {
    if (kIsWeb) {
      // The browser gave its own focus to the button, and the field only takes
      // it back when it was without focus here too.
      _textFocus.unfocus();
      await Future<void>.delayed(Duration.zero);
      if (!mounted) return;
    }
    _textFocus.requestFocus();
  }

  Future<void> _addLink() async {
    // The dialog takes the focus, and some browsers drop the selection then.
    final value = widget.controller.value;
    final selection = value.selection;
    final link = await showDialog<_NewLink>(
      context: context,
      builder: (_) => _LinkDialog(words: selection.isValid ? selection.textInside(value.text) : ''),
    );
    if (link == null || !mounted) return;
    widget.controller.value = insertLink(value, words: link.words, address: link.address);
    await _returnToText();
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (isInUse) => setState(() => _isInUse = isInUse),
    child: CallbackShortcuts(
      bindings: {
        for (final isMac in const [false, true]) ...{
          SingleActivator(LogicalKeyboardKey.keyB, control: !isMac, meta: isMac): () =>
              _toggle(boldMark),
          SingleActivator(LogicalKeyboardKey.keyI, control: !isMac, meta: isMac): () =>
              _toggle(italicMark),
        },
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EditorText(
            icon: Icons.notes,
            hint: 'Add a description',
            controller: widget.controller,
            focusNode: _textFocus,
            formatters: [ListContinuer()],
            isLong: true,
          ),
          if (_isInUse) _buildButtons(),
        ],
      ),
    ),
  );

  // Inside a TextFieldTapRegion, a click doesn't count as leaving the text.
  Widget _buildButtons() => TextFieldTapRegion(
    child: Padding(
      padding: const EdgeInsets.only(left: 36, bottom: 4),
      child: Wrap(
        children: [
          _buildButton('Bold', Icons.format_bold, () => _press(() => _toggle(boldMark))),
          _buildButton('Italic', Icons.format_italic, () => _press(() => _toggle(italicMark))),
          _buildButton(
            'List',
            Icons.format_list_bulleted,
            () => _press(() => _toggleList(isNumbered: false)),
          ),
          _buildButton(
            'Numbered list',
            Icons.format_list_numbered,
            () => _press(() => _toggleList(isNumbered: true)),
          ),
          _buildButton('Link', Icons.link, _addLink),
        ],
      ),
    ),
  );

  Widget _buildButton(String tooltip, IconData icon, VoidCallback onPressed) => IconButton(
    tooltip: tooltip,
    icon: Icon(icon, size: 20, color: context.palette.soft),
    onPressed: onPressed,
  );
}

typedef _NewLink = ({String words, Uri address});

/// Asks for a link and the words to show for it.
class _LinkDialog extends StatefulWidget {
  const _LinkDialog({required this.words});

  final String words;

  @override
  State<_LinkDialog> createState() => _LinkDialogState();
}

class _LinkDialogState extends State<_LinkDialog> {
  late final _words = TextEditingController(text: widget.words);
  final _address = TextEditingController();
  bool _isWrong = false;

  @override
  void dispose() {
    _words.dispose();
    _address.dispose();
    super.dispose();
  }

  void _finish() {
    final address = readTypedWebAddress(_address.text);
    if (address == null) {
      setState(() => _isWrong = true);
      return;
    }
    Navigator.pop(context, (words: _words.text, address: address));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add a link'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _words,
            decoration: const InputDecoration(labelText: 'Words to show'),
          ),
          TextField(
            controller: _address,
            autofocus: true,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(
              labelText: 'Web address',
              errorText: _isWrong ? 'This is not a web address' : null,
            ),
            onSubmitted: (_) => _finish(),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _finish, child: const Text('Add')),
    ],
  );
}
