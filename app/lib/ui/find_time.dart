// The page that finds a time at which every guest can come.
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import '../data/free_times.dart';
import '../data/models.dart';
import 'dates.dart';
import 'look.dart';
import 'widgets.dart';

/// How many days are looked at for free times.
const _dayCount = 14;

const _hourHeight = 44.0;
const _hoursWidth = 64.0;
const _narrowestColumn = 88.0;

/// A tap on the grid picks the half hour that it is in.
const _minutesPerTap = 30;

/// Shows when [guests] are busy around [start], on the person's own clock. Returns
/// the start that the person picks, or null when they go back.
Future<DateTime?> findTime(
  BuildContext context,
  CalendarData data, {
  required List<Guest> guests,
  required DateTime start,
  required Duration length,
  String? withoutEventId,
}) => Navigator.of(context).push(
  MaterialPageRoute<DateTime>(
    fullscreenDialog: true,
    builder: (_) => FindTimePage(
      data: data,
      guests: guests,
      start: start,
      length: length,
      withoutEventId: withoutEventId,
    ),
  ),
);

class FindTimePage extends StatefulWidget {
  const FindTimePage({
    super.key,
    required this.data,
    required this.guests,
    required this.start,
    required this.length,
    required this.withoutEventId,
  });

  final CalendarData data;
  final List<Guest> guests;
  final DateTime start;
  final Duration length;
  final String? withoutEventId;

  @override
  State<FindTimePage> createState() => _FindTimePageState();
}

class _FindTimePageState extends State<FindTimePage> {
  late DateTime _start = widget.start;

  /// The first of the days that [_busyGuests] is about.
  late DateTime _firstDay = dayOf(widget.start);

  /// Null until it is loaded.
  List<BusyGuest>? _busyGuests;

  late final _scroll = ScrollController(
    initialScrollOffset: max(0, _heightOf(widget.start) - 2 * _hourHeight),
  );

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final firstDay = _firstDay;
    final busyGuests = await callHome(
      context,
      () => widget.data.listBusyGuests(
        widget.guests,
        firstDay,
        addDays(firstDay, _dayCount),
        withoutEventId: widget.withoutEventId,
      ),
    );
    // Another day can have been picked since.
    if (mounted && firstDay == _firstDay) setState(() => _busyGuests = busyGuests);
  }

  void _pick(DateTime start) {
    final day = dayOf(start);
    final isLoaded = !day.isBefore(_firstDay) && day.isBefore(addDays(_firstDay, _dayCount));
    setState(() {
      _start = start;
      if (isLoaded) return;
      _firstDay = day;
      _busyGuests = null;
    });
    if (!isLoaded) _load();
  }

  List<BusyTime> get _allBusyTimes => [
    for (final busyGuest in _busyGuests ?? const <BusyGuest>[]) ...busyGuest.times,
  ];

  /// Says who can't come at the picked time.
  String _whoCanCome(List<BusyGuest> busyGuests) {
    final busyNames = <String>[];
    final unknownNames = <String>[];
    for (final busyGuest in busyGuests) {
      final name = busyGuest.guest.shownName;
      if (!busyGuest.isKnown) unknownNames.add(name);
      if (!isFree(_start, widget.length, busyGuest.times)) busyNames.add(name);
    }
    final known = busyNames.isEmpty
        ? 'Nobody is busy then.'
        : 'Busy then: ${busyNames.join(', ')}.';
    if (unknownNames.isEmpty) return known;
    return '$known Not known: ${unknownNames.join(', ')}.';
  }

  @override
  Widget build(BuildContext context) {
    final busyGuests = _busyGuests;
    final timeWords = TimeWords.of(widget.data.settings.timeFormat);
    final end = _start.add(widget.length);
    return Scaffold(
      appBar: AppBar(title: const Text('Find a time')),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildDayRow(),
            if (busyGuests == null)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else ...[
              _buildSuggestions(timeWords),
              Expanded(
                child: _BusyGrid(
                  busyGuests: busyGuests,
                  day: dayOf(_start),
                  start: _start,
                  end: end,
                  timeWords: timeWords,
                  scroll: _scroll,
                  onPick: _pick,
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(
                    timeWords.dayAndTime(_start, end, allDay: false),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (busyGuests != null) SmallText(_whoCanCome(busyGuests)),
                  const SizedBox(height: 4),
                  AccentButton(
                    label: 'Use this time',
                    onPressed: () => Navigator.of(context).pop(_start),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDayRow() => Row(
    children: [
      IconButton(
        tooltip: 'Previous day',
        icon: const Icon(Icons.chevron_left),
        onPressed: () => _pick(_start.subtract(oneDay)),
      ),
      Expanded(
        child: Text(
          fullDay(_start),
          textAlign: TextAlign.center,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      IconButton(
        tooltip: 'Next day',
        icon: const Icon(Icons.chevron_right),
        onPressed: () => _pick(_start.add(oneDay)),
      ),
    ],
  );

  Widget _buildSuggestions(TimeWords timeWords) {
    final starts = suggestStarts(
      firstDay: _firstDay,
      dayCount: _dayCount,
      wanted: widget.start,
      length: widget.length,
      now: widget.data.clockNow,
      busyTimes: _allBusyTimes,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          SmallText(starts.isEmpty ? 'There is no time for everyone in these weeks.' : 'Suggested'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final start in starts)
                ChoiceChip(
                  label: Text(
                    '${weekdayName(start).substring(0, 3)} ${timeWords.shortDayAndTime(start)}',
                  ),
                  selected: start == _start,
                  onSelected: (_) => _pick(start),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// How far down the grid a time of day is.
double _heightOf(DateTime clockTime) =>
    clockTime.difference(dayOf(clockTime)).inMinutes / Duration.minutesPerHour * _hourHeight;

/// One day with a column for each guest.
class _BusyGrid extends StatelessWidget {
  const _BusyGrid({
    required this.busyGuests,
    required this.day,
    required this.start,
    required this.end,
    required this.timeWords,
    required this.scroll,
    required this.onPick,
  });

  final List<BusyGuest> busyGuests;
  final DateTime day;

  /// The picked time.
  final DateTime start, end;
  final TimeWords timeWords;
  final ScrollController scroll;
  final ValueChanged<DateTime> onPick;

  static const _dayHeight = Duration.hoursPerDay * _hourHeight;

  void _pickAt(Offset place) {
    final minutes = place.dy / _hourHeight * Duration.minutesPerHour;
    final steps = minutes ~/ _minutesPerTap;
    onPick(day.add(Duration(minutes: steps * _minutesPerTap)));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = (constraints.maxWidth - _hoursWidth) / busyGuests.length;
      final columnWidth = max(width, _narrowestColumn);
      // More guests than fit are to the side.
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: _hoursWidth + columnWidth * busyGuests.length,
          child: Column(
            children: [
              _buildHeads(columnWidth),
              Expanded(
                child: SingleChildScrollView(
                  controller: scroll,
                  child: SizedBox(height: _dayHeight, child: _buildHours(context, columnWidth)),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _buildHeads(double columnWidth) => Row(
    children: [
      const SizedBox(width: _hoursWidth),
      for (final busyGuest in busyGuests)
        SizedBox(
          width: columnWidth,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(
              children: [
                Text(
                  busyGuest.guest.shownName,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (!busyGuest.isKnown) const SmallText('not known'),
              ],
            ),
          ),
        ),
    ],
  );

  Widget _buildHours(BuildContext context, double columnWidth) {
    final palette = context.palette;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) => _pickAt(details.localPosition),
      child: Stack(
        children: [
          for (var hour = 0; hour < Duration.hoursPerDay; hour++) ...[
            Positioned(
              top: hour * _hourHeight,
              left: _hoursWidth,
              right: 0,
              child: Divider(height: 1, color: palette.hourLine),
            ),
            Positioned(
              top: hour * _hourHeight + 2,
              width: _hoursWidth - 8,
              child: Text(
                timeWords.hour(hour),
                textAlign: TextAlign.end,
                style: TextStyle(fontSize: 12, color: palette.soft),
              ),
            ),
          ],
          for (final (index, busyGuest) in busyGuests.indexed)
            for (final busyTime in busyGuest.times)
              if (busyTime.overlaps(day, addDays(day, 1)))
                _buildBusyTime(context, index, columnWidth, busyGuest, busyTime),
          _buildPickedTime(palette),
        ],
      ),
    );
  }

  Widget _buildBusyTime(
    BuildContext context,
    int index,
    double columnWidth,
    BusyGuest busyGuest,
    BusyTime busyTime,
  ) {
    final top = _topOf(busyTime.start);
    return Positioned(
      top: top,
      left: _hoursWidth + index * columnWidth + 2,
      width: columnWidth - 4,
      height: _bottomOf(busyTime.end) - top,
      child: Semantics(
        label:
            '${busyGuest.guest.shownName}, busy '
            '${timeWords.range(busyTime.start, busyTime.end)}',
        child: Container(
          decoration: BoxDecoration(
            color: context.palette.soft.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(6),
          ),
        ),
      ),
    );
  }

  Widget _buildPickedTime(CalPalette palette) {
    final top = _topOf(start);
    return Positioned(
      top: top,
      left: _hoursWidth,
      right: 0,
      height: max(4, _bottomOf(end) - top),
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            color: palette.accent.withValues(alpha: 0.18),
            border: Border.all(color: palette.accent, width: 2),
            borderRadius: BorderRadius.circular(6),
          ),
        ),
      ),
    );
  }

  /// Where something that starts at [time] starts on this day.
  double _topOf(DateTime time) => time.isBefore(day) ? 0 : _heightOf(time);

  /// Where something that ends at [time] ends on this day.
  double _bottomOf(DateTime time) => time.isBefore(addDays(day, 1)) ? _heightOf(time) : _dayHeight;
}
