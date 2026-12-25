// Questions to Kevin about the calendar: one question and one answer, not a chat.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import '../data/demo_kevin.dart';
import 'dates.dart';
import 'event_block.dart';
import 'event_colours.dart';
import 'kevin_help.dart';
import 'kevin_mark.dart';
import 'look.dart';
import 'widgets.dart';

const _readyQuestions = [sumUpMyDay, sumUpMyWeek, whenAmIFree];

/// More than these are behind a button.
const _chipsAtFirst = 4;

/// Opens the questions over the lower part of a phone.
Future<void> openAskKevin(BuildContext context, CalendarData data, OpenEntry onOpen) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      backgroundColor: context.palette.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => Padding(
        // Stays above the keyboard.
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: FractionallySizedBox(
          heightFactor: 0.84,
          child: AskKevin(
            data: data,
            isWide: false,
            onOpen: onOpen,
            onClose: () => Navigator.of(context).pop(),
          ),
        ),
      ),
    );

/// The question, Kevin's answer, and questions to pick from.
class AskKevin extends StatefulWidget {
  const AskKevin({
    super.key,
    required this.data,
    required this.isWide,
    required this.onOpen,
    required this.onClose,
  });

  final CalendarData data;

  /// Whether it is beside the days, and not over them.
  final bool isWide;
  final OpenEntry onOpen;
  final VoidCallback onClose;

  @override
  State<AskKevin> createState() => _AskKevinState();
}

class _AskKevinState extends State<AskKevin> {
  final _question = TextEditingController();
  bool _isWaiting = false;

  /// What Kevin said, with the question he said it to. Null before that.
  ({String question, String words, List<CalendarEntry> entries})? _answer;

  bool _showsAllEntries = false;

  @override
  void dispose() {
    _question.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    final question = _question.text.trim();
    if (question.isEmpty || _isWaiting) return;
    setState(() {
      _isWaiting = true;
      _answer = null;
      _showsAllEntries = false;
    });
    final answer = await callHome(context, () => widget.data.askKevin(question));
    if (!mounted) return;
    setState(() {
      _isWaiting = false;
      if (answer != null) _answer = (question: question, words: answer.$1, entries: answer.$2);
    });
  }

  void _askReady(String question) {
    _question.text = question;
    _ask();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      padding: widget.isWide ? const EdgeInsets.all(20) : const EdgeInsets.fromLTRB(16, 0, 16, 20),
      child: ConstrainedBox(
        // Keeps the last words at the bottom when there is room.
        constraints: BoxConstraints(minHeight: constraints.maxHeight - (widget.isWide ? 40 : 20)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                _buildHead(),
                _buildQuestion(),
                if (_isWaiting) const _Waiting(),
                if (_answer != null) _buildAnswer(),
                _buildReadyQuestions(),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                'Kevin runs on your own server. He reads your calendar to answer and cannot '
                'change it.',
                style: TextStyle(fontSize: 12, height: 17 / 12, color: context.palette.soft),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildHead() => Row(
    spacing: 10,
    children: [
      KevinMark(size: widget.isWide ? 34 : 36),
      Expanded(
        child: Text(
          'Ask Kevin',
          style: TextStyle(fontSize: widget.isWide ? 18 : 20, fontWeight: FontWeight.w800),
        ),
      ),
      IconButton(
        tooltip: 'Close Ask Kevin',
        icon: const Icon(Icons.close),
        onPressed: widget.onClose,
      ),
    ],
  );

  Widget _buildQuestion() {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        ExcludeSemantics(
          child: Text(
            'Your question',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: palette.soft),
          ),
        ),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: Semantics(
                label: 'Your question',
                child: TextField(
                  controller: _question,
                  autofocus: widget.isWide,
                  maxLength: longestForKevin,
                  textInputAction: TextInputAction.send,
                  textCapitalization: TextCapitalization.sentences,
                  onSubmitted: (_) => _ask(),
                  decoration: InputDecoration(
                    counterText: '',
                    filled: true,
                    fillColor: palette.card,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    enabledBorder: _border(palette.edge, 1),
                    focusedBorder: _border(palette.accent, 2),
                  ),
                ),
              ),
            ),
            IconButton.filled(
              tooltip: 'Ask',
              style: IconButton.styleFrom(
                fixedSize: const Size(48, 48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              icon: const Icon(Icons.arrow_forward),
              onPressed: _isWaiting ? null : _ask,
            ),
          ],
        ),
      ],
    );
  }

  OutlineInputBorder _border(Color color, double width) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: color, width: width),
  );

  Widget _buildAnswer() {
    final answer = _answer!;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: context.palette.card,
          border: Border.all(color: context.palette.edge),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            _AnswerWords(answer.words),
            if (answer.entries.isNotEmpty) ...[
              const _SmallHead('Kevin looked at'),
              _buildChips(answer.entries),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildChips(List<CalendarEntry> entries) {
    final shown = _showsAllEntries ? entries : entries.take(_chipsAtFirst).toList();
    final hiddenCount = entries.length - shown.length;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final entry in shown)
          _Chip(
            colour: eventColours(context, entry.colour).fill,
            words: widget.isWide ? '${entry.title}, ${_when(entry)}' : entry.title,
            isLow: widget.isWide,
            onTap: (place) => widget.onOpen(entry, place),
          ),
        if (hiddenCount > 0)
          _Chip(
            words: '$hiddenCount more',
            isLow: widget.isWide,
            onTap: (_) => setState(() => _showsAllEntries = true),
          ),
      ],
    );
  }

  /// Like "Fri 2:00 pm", with the date when that is not this week.
  String _when(CalendarEntry entry) {
    final daysAway = dayOf(entry.start).difference(widget.data.today).inDays;
    final isNear = daysAway >= 0 && daysAway < 7;
    var day = weekdayName(entry.start).substring(0, 3);
    if (!isNear) day = '${entry.start.day} ${shortMonthName(entry.start)}';
    if (entry.instance.allDay) return day;
    return '$day ${TimeWords.of(widget.data.settings.timeFormat).time(entry.start)}';
  }

  Widget _buildReadyQuestions() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      const _SmallHead('Or ask'),
      for (final question in _readyQuestions)
        if (question != _answer?.question)
          OutlinedButton(
            onPressed: _isWaiting ? null : () => _askReady(question),
            style: OutlinedButton.styleFrom(
              alignment: Alignment.centerLeft,
              backgroundColor: context.palette.card,
              foregroundColor: context.palette.ink,
              minimumSize: const Size(0, 48),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              textStyle: const TextStyle(
                fontFamily: calendarFont,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ).copyWith(side: buttonEdge(context.palette, context.palette.edge)),
            child: Text(question),
          ),
    ],
  );
}

class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: const Row(
      spacing: 12,
      children: [
        SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        Expanded(child: SmallText('Kevin is reading your calendar…')),
      ],
    ),
  );
}

/// Kevin's lines. Those that start with "- " are points of a list.
class _AnswerWords extends StatelessWidget {
  const _AnswerWords(this.words);

  final String words;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 15, height: 22 / 15);
    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          for (final line in words.split('\n'))
            if (line.startsWith('- '))
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  const Text('•', style: style),
                  Expanded(child: Text(line.substring(2), style: style)),
                ],
              )
            else if (line.trim().isNotEmpty)
              Text(line, style: style),
        ],
      ),
    );
  }
}

class _SmallHead extends StatelessWidget {
  const _SmallHead(this.words);

  final String words;

  @override
  Widget build(BuildContext context) => Text(
    words,
    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: context.palette.soft),
  );
}

/// An event that Kevin used. A tap opens it.
class _Chip extends StatelessWidget {
  const _Chip({this.colour, required this.words, required this.isLow, required this.onTap});

  final Color? colour;
  final String words;

  /// True for a mouse, which can hit something smaller than a finger can.
  final bool isLow;
  final ValueChanged<Rect> onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: () => onTap(placeOf(context)),
    style: OutlinedButton.styleFrom(
      foregroundColor: context.palette.ink,
      minimumSize: Size(0, isLow ? 32 : 44),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      textStyle: const TextStyle(
        fontFamily: calendarFont,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ).copyWith(side: buttonEdge(context.palette, context.palette.edge)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        if (colour != null)
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: colour, borderRadius: BorderRadius.circular(3)),
          ),
        Flexible(child: Text(words)),
      ],
    ),
  );
}
