// Calendar files in the demo. It reads and writes simple events only: the real
// work is done at home, in server/kevincal/ical.
import 'dart:convert';

import 'calendar_api.dart';
import 'calendar_file.dart';
import 'days.dart';
import 'event_draft.dart';
import 'models.dart';

const _demoCanNotRead = CalendarRefused('The demo can only read simple .ics files.');

/// A calendar in a file, with its events.
class DemoFile {
  DemoFile(this.name, this.events);

  /// Throws [CalendarRefused] when there is no calendar in it.
  factory DemoFile.read(CalendarFile file, String timeZone) {
    final lines = const LineSplitter().convert(utf8.decode(file.bytes, allowMalformed: true));
    if (!lines.contains('BEGIN:VCALENDAR')) throw _demoCanNotRead;
    var name = file.name;
    final events = <Event>[];
    var fields = <String, String>{};
    for (final line in lines) {
      final colon = line.indexOf(':');
      if (colon < 0) continue;
      final property = line.substring(0, colon).split(';').first;
      final value = line.substring(colon + 1);
      if (property == 'X-WR-CALNAME') name = value;
      if (line == 'BEGIN:VEVENT') fields = {};
      fields[property] = value;
      if (line == 'END:VEVENT') events.add(_readEvent(fields, timeZone));
    }
    return DemoFile(name, events);
  }

  final String name;

  /// Without a calendar.
  final List<Event> events;
}

Event _readEvent(Map<String, String> fields, String timeZone) {
  final start = DateTime.tryParse(fields['DTSTART'] ?? '');
  if (start == null) throw _demoCanNotRead;
  final isAllDay = !fields['DTSTART']!.contains('T');
  final end = DateTime.tryParse(fields['DTEND'] ?? '') ?? start;
  return Event(
    id: newEventId(),
    calendarId: '',
    title: fields['SUMMARY'] ?? '',
    allDay: isAllDay,
    start: isAllDay ? writeDay(start) : writeClockTime(start),
    end: isAllDay ? writeDay(end) : writeClockTime(end),
    timeZone: isAllDay ? null : timeZone,
  );
}

/// Writes the title and the times of each event.
CalendarFile writeDemoFile(Calendar calendar, Iterable<Event> events) {
  final lines = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'X-WR-CALNAME:${calendar.name}'];
  for (final event in events) {
    lines.addAll([
      'BEGIN:VEVENT',
      'UID:${event.id}',
      'SUMMARY:${event.title}',
      'DTSTART:${_fileTime(event.start)}',
      'DTEND:${_fileTime(event.end)}',
      'END:VEVENT',
    ]);
  }
  lines.addAll(['END:VCALENDAR', '']);
  return CalendarFile('${calendar.name}.ics', utf8.encode(lines.join('\r\n')));
}

/// Makes 2026-12-25T14:00 into 20261225T140000, and leaves a day a day.
String _fileTime(String time) {
  final digits = time.replaceAll('-', '').replaceAll(':', '');
  return time.contains('T') ? '${digits}00' : digits;
}
