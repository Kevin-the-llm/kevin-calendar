// The questions about repeating: how an event repeats, and what a change to a
// repeating event covers.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/calendar_api.dart';
import '../data/calendar_data.dart';
import '../data/days.dart';
import '../data/repeat_rule.dart';
import 'dates.dart';
import 'editor_rows.dart';
import 'look.dart';
import 'pickers.dart';
import 'repeat_words.dart';
import 'widgets.dart';

const _weekStartCodes = {'monday': 'MO', 'saturday': 'SA', 'sunday': 'SU'};

/// The most that the service takes.
const _highestInterval = 999;
const _highestCount = 9999;

/// The rules that most events need, for an event that starts on [start].
List<RepeatRule> listCommonRules(DateTime start) => [
  const RepeatRule(unit: RepeatUnit.day),
  RepeatRule(unit: RepeatUnit.week, weekdays: {start.weekday}),
  if (workdays.contains(start.weekday)) const RepeatRule(unit: RepeatUnit.week, weekdays: workdays),
  ...listMonthlyRules(start),
  const RepeatRule(unit: RepeatUnit.year),
];

/// The ways to repeat every month on the day of [start].
List<RepeatRule> listMonthlyRules(DateTime start) => [
  RepeatRule(unit: RepeatUnit.month, monthDay: start.day),
  if (isLastDay(start)) const RepeatRule(unit: RepeatUnit.month, monthDay: last),
  // A fifth Friday isn't in every month, so "the last" is what people mean.
  if (weekOfMonthOf(start) < 5)
    RepeatRule(
      unit: RepeatUnit.month,
      weekdays: {start.weekday},
      weekOfMonth: weekOfMonthOf(start),
    ),
  if (isInLastWeek(start))
    RepeatRule(unit: RepeatUnit.month, weekdays: {start.weekday}, weekOfMonth: last),
];

/// Asks for a rule of the person's own making. Returns null when they go back.
Future<RepeatRule?> pickRepeatRule(
  BuildContext context,
  CalendarData data,
  DateTime start,
  RepeatRule? rule,
) {
  final picker = _RepeatPicker(
    data: data,
    start: start,
    rule: rule ?? RepeatRule(unit: RepeatUnit.week, weekdays: {start.weekday}),
  );
  final isPhone = MediaQuery.sizeOf(context).width < 600;
  return showDialog<RepeatRule>(
    context: context,
    builder: (context) => isPhone
        ? Dialog.fullscreen(
            backgroundColor: context.palette.bg,
            child: SafeArea(child: picker),
          )
        : Dialog(
            backgroundColor: context.palette.bg,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: picker),
          ),
  );
}

/// When a rule stops.
enum _End { never, onDay, afterCount }

class _RepeatPicker extends StatefulWidget {
  const _RepeatPicker({required this.data, required this.start, required this.rule});

  final CalendarData data;
  final DateTime start;

  /// What it starts with.
  final RepeatRule rule;

  @override
  State<_RepeatPicker> createState() => _RepeatPickerState();
}

class _RepeatPickerState extends State<_RepeatPicker> {
  late RepeatUnit _unit = widget.rule.unit;
  late final _interval = TextEditingController(text: '${widget.rule.interval}');
  late final _count = TextEditingController(text: '${widget.rule.count ?? 10}');
  late Set<int> _weekdays = _firstWeekdays();
  late final _monthlyRules = listMonthlyRules(widget.start);
  late int _monthlyChoice = _firstMonthlyChoice();
  late _End _end = _firstEnd();
  late DateTime _until = widget.rule.until ?? addMonths(widget.start, 3);

  Set<int> _firstWeekdays() {
    final isWeekly = widget.rule.unit == RepeatUnit.week && widget.rule.weekdays.isNotEmpty;
    return isWeekly ? widget.rule.weekdays : {widget.start.weekday};
  }

  int _firstMonthlyChoice() {
    final words = monthDayWords(widget.rule, widget.start);
    if (widget.rule.unit != RepeatUnit.month) return 0;
    final index = _monthlyRules.indexWhere((rule) => monthDayWords(rule, widget.start) == words);
    return index == -1 ? 0 : index;
  }

  _End _firstEnd() {
    if (widget.rule.until != null) return _End.onDay;
    return widget.rule.count == null ? _End.never : _End.afterCount;
  }

  @override
  void dispose() {
    _interval.dispose();
    _count.dispose();
    super.dispose();
  }

  /// The rule as it is filled in. Null when a number is missing.
  RepeatRule? _makeRule() {
    final interval = int.tryParse(_interval.text) ?? 0;
    final count = int.tryParse(_count.text) ?? 0;
    if (interval < 1 || interval > _highestInterval) return null;
    if (_end == _End.afterCount && (count < 1 || count > _highestCount)) return null;
    final monthlyRule = _unit == RepeatUnit.month ? _monthlyRules[_monthlyChoice] : null;
    return RepeatRule(
      unit: _unit,
      interval: interval,
      weekdays: _unit == RepeatUnit.week ? _weekdays : monthlyRule?.weekdays ?? const {},
      monthDay: monthlyRule?.monthDay,
      weekOfMonth: monthlyRule?.weekOfMonth,
      until: _end == _End.onDay ? _until : null,
      count: _end == _End.afterCount ? count : null,
      weekStart: _weekStartCodes[widget.data.settings.weekStart],
    );
  }

  void _finish() {
    final rule = _makeRule();
    if (rule == null) {
      showMessage(context, 'Type a number of 1 or more.');
      return;
    }
    Navigator.of(context).pop(rule);
  }

  /// Ticks a weekday, or takes it away. One always stays.
  void _toggleWeekday(int weekday) => setState(() {
    final weekdays = {..._weekdays};
    if (!weekdays.remove(weekday)) weekdays.add(weekday);
    if (weekdays.isNotEmpty) _weekdays = weekdays;
  });

  @override
  Widget build(BuildContext context) {
    final rule = _makeRule();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          const Text('Repeat', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          EditorCard(
            rows: [
              _buildInterval(),
              if (_unit == RepeatUnit.week) _buildWeekdays(),
              if (_unit == RepeatUnit.month) _buildMonthDay(),
              ..._buildEnd(),
            ],
          ),
          Text(
            rule == null ? '' : repeatWords(rule.write(), widget.start),
            style: TextStyle(color: context.palette.soft),
          ),
          OverflowBar(
            alignment: MainAxisAlignment.end,
            spacing: 8,
            children: [
              TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
              AccentButton(label: 'Done', onPressed: _finish),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInterval() => EditorRow(
    hasMarkSpace: false,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text('Every'),
          _NumberField(label: 'How many', controller: _interval, onChanged: () => setState(() {})),
          DropdownButton<RepeatUnit>(
            value: _unit,
            underline: const SizedBox(),
            items: [
              for (final unit in RepeatUnit.values)
                DropdownMenuItem(
                  value: unit,
                  child: Text(_interval.text == '1' ? unit.name : '${unit.name}s'),
                ),
            ],
            onChanged: (unit) => setState(() => _unit = unit!),
          ),
        ],
      ),
    ),
  );

  Widget _buildWeekdays() {
    final firstDay = weekOf(widget.start, widget.data.settings.weekStart);
    return EditorRow(
      hasMarkSpace: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            for (var column = 0; column < DateTime.daysPerWeek; column++)
              Expanded(
                child: _WeekdayButton(
                  weekday: addDays(firstDay, column).weekday,
                  isPicked: _weekdays.contains(addDays(firstDay, column).weekday),
                  onPressed: _toggleWeekday,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMonthDay() => EditorChoice<int>(
    hasMarkSpace: false,
    label: 'Day of the month',
    value: _monthlyChoice,
    choices: {
      for (final (index, rule) in _monthlyRules.indexed)
        index: 'On ${monthDayWords(rule, widget.start)}',
    },
    onChanged: (index) => setState(() => _monthlyChoice = index),
  );

  List<Widget> _buildEnd() => [
    EditorChoice<_End>(
      hasMarkSpace: false,
      label: 'Ends',
      value: _end,
      choices: const {
        _End.never: 'Never ends',
        _End.onDay: 'Ends on a day',
        _End.afterCount: 'Ends after some times',
      },
      onChanged: (end) => setState(() => _end = end),
    ),
    if (_end == _End.onDay)
      EditorRow(
        hasMarkSpace: false,
        label: 'Last day',
        onTap: () async {
          final day = await pickDay(context, _until, widget.data);
          if (day != null) setState(() => _until = day);
        },
        child: Text('until ${fullDay(_until)}'),
      ),
    if (_end == _End.afterCount)
      EditorRow(
        hasMarkSpace: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            spacing: 12,
            children: [
              const Text('after'),
              _NumberField(
                label: 'How many times',
                controller: _count,
                onChanged: () => setState(() {}),
              ),
              const Text('times'),
            ],
          ),
        ),
      ),
  ];
}

class _NumberField extends StatelessWidget {
  const _NumberField({required this.label, required this.controller, required this.onChanged});

  /// What a screen reader says.
  final String label;
  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: SizedBox(
      width: 72,
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(4),
        ],
        onChanged: (_) => onChanged(),
        decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
      ),
    ),
  );
}

class _WeekdayButton extends StatelessWidget {
  const _WeekdayButton({required this.weekday, required this.isPicked, required this.onPressed});

  final int weekday;
  final bool isPicked;
  final ValueChanged<int> onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final name = weekdayOf(weekday);
    return IconButton(
      tooltip: name,
      isSelected: isPicked,
      onPressed: () => onPressed(weekday),
      padding: EdgeInsets.zero,
      icon: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: isPicked ? palette.accent : palette.bg,
          border: Border.all(color: isPicked ? palette.accent : palette.edge),
          shape: BoxShape.circle,
        ),
        child: Text(
          name[0],
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: isPicked ? palette.onAccent : palette.ink,
          ),
        ),
      ),
    );
  }
}

const _scopeWords = {
  RepeatScope.one: 'This event',
  RepeatScope.following: 'This and following events',
  RepeatScope.all: 'All events',
};

/// Asks what a change to a repeating event covers. Returns null when the person
/// goes back.
Future<RepeatScope?> askRepeatScope(
  BuildContext context, {
  required String title,
  required String action,
  List<RepeatScope> choices = RepeatScope.values,
}) => showDialog<RepeatScope>(
  context: context,
  builder: (_) => _ScopeQuestion(title: title, action: action, choices: choices),
);

class _ScopeQuestion extends StatefulWidget {
  const _ScopeQuestion({required this.title, required this.action, required this.choices});

  final String title;

  /// The word on the button, like "Delete".
  final String action;
  final List<RepeatScope> choices;

  @override
  State<_ScopeQuestion> createState() => _ScopeQuestionState();
}

class _ScopeQuestionState extends State<_ScopeQuestion> {
  late RepeatScope _picked = widget.choices.first;

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: context.palette.bg,
    title: Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
    content: SingleChildScrollView(
      child: RadioGroup<RepeatScope>(
        groupValue: _picked,
        onChanged: (scope) => setState(() => _picked = scope!),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final scope in widget.choices)
              RadioListTile(value: scope, title: Text(_scopeWords[scope]!)),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      AccentButton(label: widget.action, onPressed: () => Navigator.of(context).pop(_picked)),
    ],
  );
}
