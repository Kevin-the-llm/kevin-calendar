// What goes on paper: the days on the screen, as a web page that the browser or
// Android prints.
import 'dart:convert';

import '../data/calendar_data.dart';
import '../data/days.dart';
import 'calendar_view.dart';
import 'dates.dart';
import 'event_colours.dart';

/// A page to print. [html] stands alone: it loads nothing and runs nothing.
class PrintPage {
  const PrintPage({required this.title, required this.html, required this.isWide});

  final String title;
  final String html;

  /// True for a page that lies on its long side.
  final bool isWide;
}

const _styles = '''
body { font: 10pt sans-serif; color: #000; margin: 0; print-color-adjust: exact; -webkit-print-color-adjust: exact; }
h1 { font-size: 18pt; margin: 0 0 10pt; }
h2 { font-size: 11pt; margin: 12pt 0 4pt; break-after: avoid; }
table { width: 100%; border-collapse: collapse; table-layout: fixed; }
tr { break-inside: avoid; }
th { font-size: 9pt; text-align: left; padding: 2pt 4pt; }
td { border: 1px solid #999; vertical-align: top; padding: 3pt; overflow-wrap: anywhere; }
.weeks td { height: 66pt; }
.other { color: #777; }
.number { font-weight: bold; margin-bottom: 2pt; }
.event { border-left: 4pt solid; padding-left: 4pt; margin-bottom: 3pt; break-inside: avoid; }
.time, .more { color: #444; }
.months { display: grid; grid-template-columns: repeat(4, 1fr); gap: 8pt 16pt; }
.months section { break-inside: avoid; }
.months th, .months td { border: 0; text-align: center; padding: 2pt 0; font-size: 8pt; }
.months td { color: #666; }
.months .busy { color: #000; font-weight: bold; text-decoration: underline; }
''';

/// Writes the [days] that [view] shows when it is on [day].
PrintPage writePrintPage(
  CalendarData data,
  CalendarView view,
  List<DateTime> days, {
  required DateTime day,
}) {
  final writer = _PageWriter(data, view, days, day);
  final isWide = view != CalendarView.day && view != CalendarView.schedule;
  final title = writer.writeTitle();
  final side = isWide ? 'landscape' : 'portrait';
  final html =
      '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">'
      '<title>${_escape(title)}</title>'
      '<style>@page { size: $side; margin: 12mm; } $_styles</style></head>'
      '<body><h1>${_escape(title)}</h1>${writer.writeDays()}</body></html>';
  return PrintPage(title: title, html: html, isWide: isWide);
}

/// Titles and places come from other people and other calendars, so they must
/// never become part of the page's own code.
String _escape(String words) => const HtmlEscape().convert(words);

class _PageWriter {
  _PageWriter(this.data, this.view, this.days, this.day)
    : _entries = data.entriesBetween(days.first, addDays(days.last, 1)),
      _timeWords = TimeWords.of(data.settings.timeFormat);

  final CalendarData data;
  final CalendarView view;
  final List<DateTime> days;
  final DateTime day;
  final List<CalendarEntry> _entries;
  final TimeWords _timeWords;

  String writeTitle() => switch (view) {
    CalendarView.year => '${day.year}',
    CalendarView.month => monthAndYear(day),
    CalendarView.day => fullDay(day),
    _ => monthsOf(days.first, addDays(days.last, 1)),
  };

  String writeDays() => switch (view) {
    CalendarView.year => _writeYear(),
    CalendarView.day || CalendarView.schedule => _writeList(),
    _ => _writeWeeks(),
  };

  /// An event of some days is on each of them, and one over midnight only on
  /// the day that it starts.
  List<CalendarEntry> _entriesOn(DateTime day) {
    final entries = <CalendarEntry>[];
    for (final entry in _entries) {
      final isOnDay = entry.isLong ? entry.isOn(day) : entry.startsOn(day);
      if (isOnDay) entries.add(entry);
    }
    return entries;
  }

  String _writeList() {
    final page = StringBuffer();
    for (final day in days) {
      final entries = _entriesOn(day);
      if (entries.isEmpty) continue;
      // A single day is the title already.
      if (days.length > 1) page.write('<h2>${fullDay(day)}</h2>');
      for (final entry in entries) {
        page.write(_writeEntry(entry, _timeWords.entryTime(entry), _whereAndWhose(entry)));
      }
    }
    return page.isEmpty ? '<p>Nothing planned</p>' : page.toString();
  }

  String _whereAndWhose(CalendarEntry entry) {
    final location = entry.instance.location;
    if (location.isEmpty) return entry.calendar.name;
    return '$location, ${entry.calendar.name}';
  }

  /// One row for each week, or one row in all for a few days.
  String _writeWeeks() {
    final isOneRow = days.length <= DateTime.daysPerWeek;
    final table = StringBuffer('<table class="${isOneRow ? 'days' : 'weeks'}"><tr>');
    for (final day in days) {
      if (day != days.first && day.weekday == days.first.weekday) break;
      table.write('<th>${weekdayName(day)}</th>');
    }
    for (final day in days) {
      if (day.weekday == days.first.weekday) table.write('</tr><tr>');
      table.write(_writeDayCell(day));
    }
    table.write('</tr></table>');
    return table.toString();
  }

  String _writeDayCell(DateTime day) {
    final isOtherMonth = view == CalendarView.month && monthOf(day) != monthOf(this.day);
    final cell = StringBuffer(isOtherMonth ? '<td class="other">' : '<td>');
    final isMonthStart = day.day == 1 || day == days.first;
    final number = isMonthStart ? '${day.day} ${shortMonthName(day)}' : '${day.day}';
    cell.write('<div class="number">$number</div>');
    for (final entry in _entriesOn(day)) {
      final time = entry.isLong ? '' : _timeWords.time(entry.start);
      cell.write(_writeEntry(entry, time, ''));
    }
    cell.write('</td>');
    return cell.toString();
  }

  String _writeEntry(CalendarEntry entry, String time, String more) {
    final colour = _writeColour(entry.colour);
    final block = StringBuffer('<div class="event" style="border-left-color: $colour">');
    if (time.isNotEmpty) block.write('<span class="time">${_escape(time)}</span> ');
    block.write('<b>${_escape(entry.title)}</b>');
    if (more.isNotEmpty) block.write('<div class="more">${_escape(more)}</div>');
    block.write('</div>');
    return block.toString();
  }

  /// Paper is white, whatever theme the app has.
  String _writeColour(String name) {
    if (isOwnColour(name)) return name;
    final colours = lightEventColours[name] ?? lightEventColours['grey']!;
    final rgb = colours.fill.toARGB32() & 0xFFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0')}';
  }

  /// Twelve small months. Days with events are underlined.
  String _writeYear() {
    final page = StringBuffer('<div class="months">');
    for (var month = 1; month <= DateTime.monthsPerYear; month++) {
      page.write(_writeSmallMonth(DateTime.utc(day.year, month)));
    }
    page.write('</div>');
    return page.toString();
  }

  String _writeSmallMonth(DateTime month) {
    final rowDays = daysOfMonthRows(month, data.settings.weekStart);
    final table = StringBuffer('<section><h2>${monthName(month)}</h2><table><tr>');
    for (final day in rowDays.take(DateTime.daysPerWeek)) {
      table.write('<th>${weekdayName(day)[0]}</th>');
    }
    for (final day in rowDays) {
      if (day.weekday == rowDays.first.weekday) table.write('</tr><tr>');
      table.write(_writeSmallDay(day, isInMonth: monthOf(day) == month));
    }
    table.write('</tr></table></section>');
    return table.toString();
  }

  String _writeSmallDay(DateTime day, {required bool isInMonth}) {
    if (!isInMonth) return '<td></td>';
    if (_entriesOn(day).isEmpty) return '<td>${day.day}</td>';
    return '<td class="busy">${day.day}</td>';
  }
}
