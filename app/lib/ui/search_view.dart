// The search: in place of the days on a wide screen, and a screen of its own on
// a phone.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/days.dart';
import 'dates.dart';
import 'event_block.dart';
import 'look.dart';
import 'schedule_list.dart';
import 'top_bar.dart';
import 'widgets.dart';

/// How long to wait for the next letter.
const _waitForMoreLetters = Duration(milliseconds: 250);

class SearchView extends StatefulWidget {
  const SearchView({super.key, required this.data, required this.onOpen, required this.onClose});

  final CalendarData data;
  final OpenEntry onOpen;
  final VoidCallback onClose;

  @override
  State<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends State<SearchView> {
  final _words = TextEditingController();
  final _focus = FocusNode();
  Timer? _timer;

  /// Counts the searches. The answer to an old one comes too late.
  int _searchCount = 0;

  /// Null until there is an answer.
  FoundEntries? _found;

  /// Null for all calendars.
  String? _calendarId;

  /// The first and the last day to search. Null for any day.
  DateTimeRange? _days;

  @override
  void initState() {
    super.initState();
    // Not autofocus: that does nothing while the search button has the focus.
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _focus.dispose();
    _words.dispose();
    super.dispose();
  }

  void _searchSoon() {
    _timer?.cancel();
    _timer = Timer(_waitForMoreLetters, _search);
  }

  Future<void> _search() async {
    final search = ++_searchCount;
    final words = _words.text.trim();
    if (words.isEmpty) {
      setState(() => _found = null);
      return;
    }
    final days = _days;
    final found = await callHome(
      context,
      () => widget.data.search(
        words,
        calendarId: _calendarId,
        firstDay: days?.start,
        dayAfter: days == null ? null : addDays(days.end, 1),
      ),
    );
    if (mounted && found != null && search == _searchCount) setState(() => _found = found);
  }

  Future<void> _pickDays() async {
    final today = widget.data.today;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(today.year - 20),
      lastDate: DateTime(today.year + 20),
      currentDate: today,
      initialDateRange: _days,
    );
    if (picked == null || !mounted) return;
    final start = picked.start, end = picked.end;
    setState(() {
      _days = DateTimeRange(
        start: DateTime.utc(start.year, start.month, start.day),
        end: DateTime.utc(end.year, end.month, end.day),
      );
    });
    await _search();
  }

  void _pickCalendar(String? calendarId) {
    setState(() => _calendarId = calendarId);
    _search();
  }

  void _clearDays() {
    setState(() => _days = null);
    _search();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 16, 8),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Close the search',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: widget.onClose,
                ),
                Expanded(child: _buildField(context)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _CalendarFilter(
                  data: widget.data,
                  calendarId: _calendarId,
                  onChanged: _pickCalendar,
                ),
                OutlinePill(onPressed: _pickDays, child: Text(_daysInWords())),
                if (_days != null)
                  IconButton(
                    tooltip: 'Any day',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: _clearDays,
                  ),
              ],
            ),
          ),
          Expanded(child: _buildResults(context)),
        ],
      ),
    ),
  );

  Widget _buildField(BuildContext context) {
    final edge = OutlineInputBorder(
      borderRadius: BorderRadius.circular(24),
      borderSide: BorderSide(color: context.palette.edge),
    );
    return TextField(
      controller: _words,
      focusNode: _focus,
      textInputAction: TextInputAction.search,
      onChanged: (_) => _searchSoon(),
      onSubmitted: (_) => _search(),
      decoration: InputDecoration(
        hintText: 'Search your calendars',
        prefixIcon: const Icon(Icons.search),
        filled: true,
        fillColor: context.palette.card,
        enabledBorder: edge,
        focusedBorder: edge.copyWith(
          borderSide: BorderSide(color: context.palette.accent, width: 2),
        ),
      ),
    );
  }

  String _daysInWords() {
    final days = _days;
    if (days == null) return 'Any day';
    return '${_shortDay(days.start)} to ${_shortDay(days.end)}';
  }

  String _shortDay(DateTime day) => '${day.day} ${shortMonthName(day)} ${day.year}';

  Widget _buildResults(BuildContext context) {
    final found = _found;
    if (found == null) return const SizedBox.shrink();
    final isEmpty = found.upcoming.isEmpty && found.earlier.isEmpty;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        if (!found.isFromHome)
          const _Note(
            "Can't reach home, so this searched only titles and places of about the last "
            'year and the next two.',
          ),
        if (isEmpty) const _Note('Nothing found.'),
        ..._buildDays(found.upcoming),
        if (found.earlier.isNotEmpty) const _Heading('Earlier'),
        ..._buildDays(found.earlier),
      ],
    );
  }

  /// The entries, with the day over the first one of each day.
  List<Widget> _buildDays(List<CalendarEntry> entries) {
    final rows = <Widget>[];
    DateTime? dayAbove;
    for (final entry in entries) {
      final day = dayOf(entry.start);
      if (day != dayAbove) rows.add(_DayName(day: day, isToday: day == widget.data.today));
      dayAbove = day;
      rows.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: EntryCard(
            entry: entry,
            timeWords: TimeWords.of(widget.data.settings.timeFormat),
            onOpen: widget.onOpen,
          ),
        ),
      );
    }
    return rows;
  }
}

class _CalendarFilter extends StatelessWidget {
  const _CalendarFilter({required this.data, required this.calendarId, required this.onChanged});

  final CalendarData data;

  /// Null for all calendars.
  final String? calendarId;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final calendarId = this.calendarId;
    final picked = calendarId == null ? null : data.findCalendar(calendarId);
    return MenuAnchor(
      menuChildren: [
        MenuItemButton(onPressed: () => onChanged(null), child: const Text('All calendars')),
        for (final calendar in data.calendars)
          MenuItemButton(onPressed: () => onChanged(calendar.id), child: Text(calendar.name)),
      ],
      builder: (context, menu, _) => OutlinePill(
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Text(picked?.name ?? 'All calendars'),
            const Icon(Icons.keyboard_arrow_down, size: 18),
          ],
        ),
      ),
    );
  }
}

class _DayName extends StatelessWidget {
  const _DayName({required this.day, required this.isToday});

  final DateTime day;
  final bool isToday;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 6),
    child: Text(
      isToday ? 'Today, ${fullDay(day)}' : fullDay(day),
      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.palette.soft),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.words);

  final String words;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24),
    child: Text(words, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
  );
}

class _Note extends StatelessWidget {
  const _Note(this.words);

  final String words;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(words, style: TextStyle(color: context.palette.soft)),
  );
}
