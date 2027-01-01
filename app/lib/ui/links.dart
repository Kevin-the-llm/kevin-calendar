// Text with parts that can be tapped. A link never opens straight away: the
// person first sees where it goes, because anyone can write in an event.
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../data/text_marks.dart';
import '../platform/link_opener.dart';
import 'look.dart';
import 'widgets.dart';

/// Shows where a link goes, and opens it if the person says so.
Future<void> askAndOpenLink(BuildContext context, Uri address) async {
  final wantsToOpen = await showDialog<bool>(
    context: context,
    builder: (_) => _LinkQuestion(address),
  );
  if (wantsToOpen != true) return;
  final isOpened = await openInBrowser(address);
  if (!isOpened && context.mounted) showMessage(context, 'No app could open this link.');
}

Future<void> _openPlace(BuildContext context, String place) async {
  final isOpened = await openOnMap(place);
  if (!isOpened && context.mounted) showMessage(context, 'There is no app with maps here.');
}

class _LinkQuestion extends StatelessWidget {
  const _LinkQuestion(this.address);

  final Uri address;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Open this link?'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          const Text('It goes to:'),
          SelectableText(
            address.host,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          SmallText('$address'),
          if (address.scheme == 'http')
            Text(
              "This site isn't secure. Don't type a password there.",
              style: TextStyle(color: context.palette.dangerInk, fontWeight: FontWeight.w700),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
      FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Open link')),
    ],
  );
}

/// Text whose links can be tapped, and whose marks for bold and the like are
/// shown as what they mean. With [isPlace] there are no marks, and text without
/// a link is a place as a whole, which opens on a map.
class LinkedText extends StatefulWidget {
  const LinkedText(this.text, {super.key, this.isPlace = false});

  final String text;
  final bool isPlace;

  @override
  State<LinkedText> createState() => _LinkedTextState();
}

class _LinkedTextState extends State<LinkedText> {
  /// They have to be disposed of, so they are not made in build.
  final _taps = <TapGestureRecognizer>[];
  List<TextSpan> _spans = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _makeSpans();
  }

  @override
  void didUpdateWidget(LinkedText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) _makeSpans();
  }

  @override
  void dispose() {
    _dropTaps();
    super.dispose();
  }

  void _dropTaps() {
    for (final tap in _taps) {
      tap.dispose();
    }
    _taps.clear();
  }

  /// Splits the text into plain parts and parts to tap.
  void _makeSpans() {
    _dropTaps();
    final text = widget.text;
    final runs = widget.isPlace ? readLinks(text) : readMarks(text);
    final hasLink = runs.any((run) => run.link != null);
    if (!hasLink && widget.isPlace) {
      _spans = [_makeTapSpan(text, () => _openPlace(context, text))];
      return;
    }
    final spans = <TextSpan>[];
    for (final run in runs) {
      if (run.words.isNotEmpty) spans.add(_makeRunSpan(run));
    }
    _spans = spans;
  }

  TextSpan _makeRunSpan(TextRun run) {
    final link = run.link;
    final words = link == null
        ? TextSpan(text: run.words)
        : _makeTapSpan(run.words, () => askAndOpenLink(context, link));
    if (!run.isBold && !run.isItalic) return words;
    return TextSpan(
      style: TextStyle(
        fontWeight: run.isBold ? FontWeight.w800 : null,
        fontStyle: run.isItalic ? FontStyle.italic : null,
      ),
      children: [words],
    );
  }

  TextSpan _makeTapSpan(String words, VoidCallback onTap) {
    final tap = TapGestureRecognizer()..onTap = onTap;
    _taps.add(tap);
    final colour = context.palette.accent;
    return TextSpan(
      text: words,
      recognizer: tap,
      style: TextStyle(
        color: colour,
        decoration: TextDecoration.underline,
        decorationColor: colour,
      ),
    );
  }

  @override
  // Not SelectableText, whose links leave a screen reader with a nameless part.
  Widget build(BuildContext context) => SelectionArea(child: Text.rich(TextSpan(children: _spans)));
}
