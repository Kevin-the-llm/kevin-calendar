// The schedule: a list of the days that something happens on.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import 'dates.dart';
import 'event_block.dart';
import 'look.dart';
import 'time_grid.dart';

/// How many months each look further loads.
const _monthsPerLoad = 2;

/// The service writes repeating events out three years ahead.
const _mostMonths = 36;

/// Loads more when the end of the list is this near.
const _nearTheEnd = 600.0;

class ScheduleList extends StatefulWidget {
  const ScheduleList({
    super.key,
    required this.data,
    required this.firstDay,
    required this.onOpen,
    required this.onTopDay,
  });

  final CalendarData data;

  /// The day at the top at first. Earlier days are above it.
  final DateTime firstDay;
  final OpenEntry onOpen;

  /// Called with the day at the top after scrolling.
  final ValueChanged<DateTime> onTopDay;

  @override
  State<ScheduleList> createState() => _ScheduleListState();
}

class _ScheduleListState extends State<ScheduleList> {
  /// Days in this sliver and after it stay in place when earlier ones load.
  final _centerKey = GlobalKey();

  /// To find which day is at the top.
  final _dayKeys = <DateTime, GlobalKey>{};
  int _monthsBefore = 0;
  int _monthsAfter = _monthsPerLoad;
  bool _isLoading = false;

  DateTime get _earliestDay => addMonths(widget.firstDay, -_monthsBefore);

  DateTime get _dayAfterLast => addMonths(widget.firstDay, _monthsAfter);

  Future<void> _loadMore({required bool isLater}) async {
    final months = isLater ? _monthsAfter : _monthsBefore;
    if (_isLoading || months >= _mostMonths) return;
    _isLoading = true;
    setState(() {
      if (isLater) _monthsAfter += _monthsPerLoad;
      if (!isLater) _monthsBefore += _monthsPerLoad;
    });
    await widget.data.show(_earliestDay, _dayAfterLast);
    _isLoading = false;
  }

  bool _onScroll(ScrollNotification notification) {
    final metrics = notification.metrics;
    final isScrolling = notification is ScrollUpdateNotification;
    if (isScrolling && metrics.extentAfter < _nearTheEnd) _loadMore(isLater: true);
    if (notification is ScrollEndNotification) _tellTopDay();
    return false;
  }

  void _tellTopDay() {
    final listBox = context.findRenderObject()! as RenderBox;
    final topOfList = listBox.localToGlobal(Offset.zero).dy;
    DateTime? topDay;
    for (final MapEntry(key: day, value: key) in _dayKeys.entries) {
      final dayBox = key.currentContext?.findRenderObject() as RenderBox?;
      if (dayBox == null) continue;
      final bottomOfDay = dayBox.localToGlobal(Offset(0, dayBox.size.height)).dy;
      final isAboveTopDay = topDay == null || day.isBefore(topDay);
      if (bottomOfDay > topOfList && isAboveTopDay) topDay = day;
    }
    if (topDay != null) widget.onTopDay(topDay);
  }

  /// The days from [firstDay] until before [dayAfter] that have events. Today
  /// is always there, to say that it is empty.
  List<(DateTime, List<CalendarEntry>)> _findDays(DateTime firstDay, DateTime dayAfter) {
    final entries = widget.data.entriesBetween(firstDay, dayAfter);
    final today = widget.data.today;
    final entriesByDay = <DateTime, List<CalendarEntry>>{};
    if (!today.isBefore(firstDay) && today.isBefore(dayAfter)) entriesByDay[today] = [];
    for (final entry in entries) {
      var day = dayOf(entry.start);
      if (day.isBefore(firstDay)) day = firstDay;
      do {
        entriesByDay.putIfAbsent(day, () => []).add(entry);
        day = addDays(day, 1);
      } while (entry.isLong && day.isBefore(dayAfter) && entry.isOn(day));
    }
    final days = entriesByDay.keys.toList()..sort();
    return [for (final day in days) (day, _longFirst(entriesByDay[day]!))];
  }

  List<CalendarEntry> _longFirst(List<CalendarEntry> entries) => [
    ...entries.where((entry) => entry.isLong),
    ...entries.where((entry) => !entry.isLong),
  ];

  @override
  Widget build(BuildContext context) {
    // The list above the first day grows upwards, so its latest day is first.
    final earlierDays = _findDays(_earliestDay, widget.firstDay).reversed.toList();
    final laterDays = _findDays(widget.firstDay, _dayAfterLast);
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: CustomScrollView(
            center: _centerKey,
            slivers: [
              SliverToBoxAdapter(
                child: _LookFurther(
                  words: 'Show earlier events',
                  onPressed: _monthsBefore < _mostMonths ? () => _loadMore(isLater: false) : null,
                ),
              ),
              _buildDays(earlierDays),
              SliverPadding(
                key: _centerKey,
                padding: const EdgeInsets.only(top: 16),
                sliver: _buildDays(laterDays),
              ),
              SliverToBoxAdapter(
                child: _LookFurther(
                  words: 'Nothing else until ${fullDay(_dayAfterLast)}. Look further',
                  onPressed: _monthsAfter < _mostMonths ? () => _loadMore(isLater: true) : null,
                ),
              ),
              // Keeps the last event clear of the create button.
              const SliverToBoxAdapter(child: SizedBox(height: 88)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDays(List<(DateTime, List<CalendarEntry>)> days) => SliverList.builder(
    itemCount: days.length,
    itemBuilder: (context, index) {
      final (day, entries) = days[index];
      return Padding(
        key: _dayKeys.putIfAbsent(day, GlobalKey.new),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
        child: _ScheduleDay(
          day: day,
          entries: entries,
          isToday: day == widget.data.today,
          timeWords: TimeWords.of(widget.data.settings.timeFormat),
          dimBefore: widget.data.settings.dimPastEvents ? widget.data.clockNow : null,
          onOpen: widget.onOpen,
        ),
      );
    },
  );
}

/// A button at an end of the list. The list also loads by itself, but not when
/// it is too short to scroll.
class _LookFurther extends StatelessWidget {
  const _LookFurther({required this.words, required this.onPressed});

  final String words;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(8),
    child: Center(
      child: TextButton(
        onPressed: onPressed,
        child: Text(words, textAlign: TextAlign.center),
      ),
    ),
  );
}

/// A day beside the cards of what happens on it.
class _ScheduleDay extends StatelessWidget {
  const _ScheduleDay({
    required this.day,
    required this.entries,
    required this.isToday,
    required this.timeWords,
    required this.dimBefore,
    required this.onOpen,
  });

  final DateTime day;
  final List<CalendarEntry> entries;
  final bool isToday;
  final TimeWords timeWords;

  /// Events that ended before this are paler. Null dims none.
  final DateTime? dimBefore;
  final OpenEntry onOpen;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 12,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: SizedBox(
          width: 44,
          child: DayHead(day: day, isToday: isToday, numberSize: 18),
        ),
      ),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            if (entries.isEmpty)
              Container(
                constraints: const BoxConstraints(minHeight: 60),
                alignment: Alignment.centerLeft,
                child: Text('Nothing today', style: TextStyle(color: context.palette.soft)),
              ),
            for (final entry in entries)
              EntryCard(
                entry: entry,
                timeWords: timeWords,
                isDimmed: dimBefore != null && !entry.end.isAfter(dimBefore!),
                onOpen: onOpen,
              ),
          ],
        ),
      ),
    ],
  );
}

/// An event with its title, time and place, for lists.
class EntryCard extends StatelessWidget {
  const EntryCard({
    super.key,
    required this.entry,
    required this.timeWords,
    required this.onOpen,
    this.isDimmed = false,
  });

  final CalendarEntry entry;
  final TimeWords timeWords;
  final bool isDimmed;
  final OpenEntry onOpen;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 52),
    child: EventBlock(
      entry: entry,
      timeWords: timeWords,
      onOpen: onOpen,
      isDimmed: isDimmed,
      radius: 12,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            entry.title,
            style: const TextStyle(fontSize: 15, height: 20 / 15, fontWeight: FontWeight.w700),
          ),
          Text(_timeAndMore(), style: const TextStyle(fontSize: 13, height: 17 / 13)),
        ],
      ),
    ),
  );

  /// The time with the place, or with the calendar for a whole day.
  String _timeAndMore() {
    final time = timeWords.entryTime(entry);
    if (entry.instance.location.isNotEmpty) return '$time, ${entry.instance.location}';
    return entry.instance.allDay ? '$time, ${entry.calendar.name}' : time;
  }
}
