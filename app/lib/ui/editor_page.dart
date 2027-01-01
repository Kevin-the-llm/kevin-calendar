import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'look.dart';
import 'widgets.dart';

/// The page around the fields of something that a person fills in.
class EditorPage extends StatelessWidget {
  const EditorPage({
    super.key,
    required this.title,
    required this.onSave,
    required this.onClose,
    this.takesFocus = false,
    required this.child,
  });

  final String title;

  /// Null while it can't be saved.
  final VoidCallback? onSave;

  /// Called for the button, for Esc and for a phone's way back.
  final VoidCallback onClose;

  /// True when no field starts with the cursor in it, so that the keys work.
  final bool takesFocus;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) onClose();
    },
    child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () => onSave?.call(),
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): () => onSave?.call(),
      },
      child: Focus(autofocus: takesFocus, child: _buildPage(context)),
    ),
  );

  Widget _buildPage(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          _buildBar(context),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: child,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildBar(BuildContext context) => Container(
    height: 64,
    padding: const EdgeInsets.fromLTRB(8, 0, 12, 0),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.palette.edge)),
    ),
    child: Row(
      spacing: 4,
      children: [
        IconButton(
          tooltip: 'Close without saving',
          icon: const Icon(Icons.close),
          onPressed: onClose,
        ),
        Expanded(
          child: Text(
            title,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
        AccentButton(label: 'Save', onPressed: onSave),
      ],
    ),
  );
}
