// Small pieces that several screens share.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_api.dart';
import '../data/calendar_data.dart';
import '../data/home_http.dart';
import 'look.dart';

/// Shows a short message at the bottom of the screen.
void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Says where a change is now.
void showSaved(BuildContext context, Saved saved) {
  switch (saved) {
    case Saved.atHome:
      showMessage(context, 'Saved');
    case Saved.onPhone:
      showMessage(context, "Saved on this phone. It's sent when home can be reached.");
    case Saved.asksFirst:
      // The question says enough.
      break;
  }
}

/// Says that something was done, with a button that undoes it. Takes the
/// messenger, because the screen that did it may be closed by now.
void showUndo(ScaffoldMessengerState messenger, String message, VoidCallback onUndo) {
  messenger.hideCurrentSnackBar();
  final snackBar = messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      duration: const Duration(seconds: 10),
      persist: false,
      action: SnackBarAction(label: 'Undo', onPressed: onUndo),
    ),
  );
  void undoByKey() {
    snackBar.close();
    onUndo();
  }

  _shownUndo = undoByKey;
  snackBar.closed.then((_) {
    if (_shownUndo == undoByKey) _shownUndo = null;
  });
}

/// Null while there is no Undo button on the screen.
VoidCallback? _shownUndo;

/// Does what the Undo button on the screen does, for a key.
void pressUndo() {
  final undo = _shownUndo;
  _shownUndo = null;
  undo?.call();
}

/// Tells screens how to go back to sign-in when the login has expired.
class SignInNeeded extends InheritedWidget {
  const SignInNeeded({super.key, required this.onSignInNeeded, required super.child});

  final VoidCallback onSignInNeeded;

  static void tell(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SignInNeeded>()?.onSignInNeeded();

  @override
  bool updateShouldNotify(SignInNeeded oldWidget) => false;
}

/// Makes a call home. When it fails, tells the person and returns null, so
/// each screen doesn't repeat the same catches.
Future<T?> callHome<T>(BuildContext context, Future<T> Function() call) async {
  try {
    return await call();
  } on SignInAgain {
    if (context.mounted) SignInNeeded.tell(context);
  } on CalendarRefused catch (refusal) {
    if (context.mounted) showMessage(context, refusal.message);
  } on NotHome {
    if (context.mounted) showMessage(context, "Can't reach home right now. Try again in a moment.");
  }
  return null;
}

/// A second, quieter line under another text.
class SmallText extends StatelessWidget {
  const SmallText(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) =>
      Text(words, style: TextStyle(fontSize: 13, color: context.palette.soft));
}

/// A row's text with a quieter one under it.
class TwoLines extends StatelessWidget {
  const TwoLines({super.key, required this.title, required this.details});

  final String title, details;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Text(title), SmallText(details)],
    ),
  );
}

/// A labelled text field on a card.
class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    required this.controller,
    this.hint,
    this.isPassword = false,
    this.keyboardType,
    this.autofillHints,
    this.onSubmitted,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final bool isPassword;
  final TextInputType? keyboardType;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return TextField(
      controller: controller,
      obscureText: isPassword,
      keyboardType: keyboardType,
      autofillHints: autofillHints,
      onSubmitted: onSubmitted,
      autocorrect: false,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        filled: true,
        fillColor: palette.card,
        labelStyle: TextStyle(color: palette.soft, fontWeight: FontWeight.w700),
        enabledBorder: _border(palette.edge, 1),
        focusedBorder: _border(palette.accent, 2),
      ),
    );
  }

  OutlineInputBorder _border(Color color, double width) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: color, width: width),
  );
}

/// The filled indigo button for a screen's main action.
class AccentButton extends StatelessWidget {
  const AccentButton({super.key, required this.label, required this.onPressed});

  final String label;

  /// Null while the action can't be used.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      minimumSize: const Size(48, 48),
      textStyle: const TextStyle(
        fontFamily: calendarFont,
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
    ),
    child: Text(label),
  );
}
