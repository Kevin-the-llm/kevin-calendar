// Files of calendars, and what home says about bringing one in.
import 'dart:typed_data';

import 'days.dart';
import 'models.dart';

/// A file that the person chose, or that home made for them.
class CalendarFile {
  const CalendarFile(this.name, this.bytes);

  final String name;
  final Uint8List bytes;
}

/// A calendar inside a file, before its events come in.
class FoundCalendar {
  const FoundCalendar({
    required this.name,
    required this.eventCount,
    this.description = '',
    this.timeZone,
    this.colour,
  });

  factory FoundCalendar.fromJson(Map<String, Object?> json) => FoundCalendar(
    name: json['name'] as String,
    description: json['description'] as String,
    timeZone: json['time_zone'] as String?,
    colour: json['colour'] as String?,
    eventCount: json['event_count'] as int,
  );

  final String name;
  final String description;

  /// Null when the file has none. So is [colour].
  final String? timeZone;
  final String? colour;

  /// A repeating event counts once.
  final int eventCount;
}

/// Why an event was skipped, or what is different about it now.
class ImportNote {
  const ImportNote({
    required this.title,
    required this.day,
    required this.skipped,
    required this.text,
  });

  factory ImportNote.fromJson(Map<String, Object?> json) {
    final day = json['day'] as String?;
    return ImportNote(
      title: json['title'] as String,
      day: day == null ? null : readDayOrClockTime(day),
      skipped: json['skipped'] as bool,
      text: json['text'] as String,
    );
  }

  final String title;
  final DateTime? day;
  final bool skipped;
  final String text;
}

/// What an import did. A large file takes several calls, whose reports add up.
class ImportReport {
  const ImportReport({
    this.done = 0,
    this.total = 0,
    this.added = 0,
    this.updated = 0,
    this.unchanged = 0,
    this.skipped = 0,
    this.notes = const [],
  });

  factory ImportReport.fromJson(Map<String, Object?> json) => ImportReport(
    done: json['done'] as int,
    total: json['total'] as int,
    added: json['added'] as int,
    updated: json['updated'] as int,
    unchanged: json['unchanged'] as int,
    skipped: json['skipped'] as int,
    notes: readList(json['notes'], ImportNote.fromJson),
  );

  /// How many events are done, of [total].
  final int done;
  final int total;

  final int added;
  final int updated;

  /// The calendar already had these.
  final int unchanged;
  final int skipped;
  final List<ImportNote> notes;

  bool get isFinished => done >= total;

  ImportReport followedBy(ImportReport next) => ImportReport(
    done: next.done,
    total: next.total,
    added: added + next.added,
    updated: updated + next.updated,
    unchanged: unchanged + next.unchanged,
    skipped: skipped + next.skipped,
    notes: [...notes, ...next.notes],
  );
}
