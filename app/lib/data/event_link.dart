// An event that another Kevin app found, such as a flight in an email. It comes
// as an address: kevincalendar:add?title=… on a phone, and the calendar's own
// address with #add?title=… in a browser. The part after the # never reaches a
// server, so no log there gets the words of an email.
import 'days.dart';

/// Anyone can make such an address, so nothing of it is saved by itself: it only
/// fills in the editor.
class EventLink {
  const EventLink({
    required this.title,
    required this.start,
    this.end,
    this.allDay = false,
    this.timeZone,
    this.endTimeZone,
    this.location = '',
    this.description = '',
    this.emailSubject = '',
    this.isReadByKevin = false,
  });

  static const _prefix = 'add?';
  static const _longestTitle = 300;
  static const _longestText = 2000;
  static final _zoneShape = RegExp(r'^[A-Za-z0-9_+/-]{1,64}$');
  static final _clockTimeShape = RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d$');
  static final _dayShape = RegExp(r'^\d{4}-\d\d-\d\d$');

  /// Reads what comes after "kevincalendar:" or "#". Returns null when that is
  /// no event.
  static EventLink? read(String text) {
    if (!text.startsWith(_prefix)) return null;
    final Map<String, String> fields;
    try {
      fields = Uri.splitQueryString(text.substring(_prefix.length));
    } on ArgumentError {
      return null;
    } on FormatException {
      return null;
    }
    final allDay = fields['all_day'] == 'true';
    final start = _readTime(fields['start'], allDay: allDay);
    final title = _cut(fields['title'], _longestTitle);
    if (start == null || title.isEmpty) return null;
    return EventLink(
      title: title,
      start: start,
      end: _readEnd(fields['end'], start, allDay: allDay),
      allDay: allDay,
      timeZone: _readZone(fields['zone']),
      endTimeZone: _readZone(fields['end_zone']),
      location: _cut(fields['place'], _longestText),
      description: _cut(fields['notes'], _longestText),
      emailSubject: _cut(fields['email'], _longestTitle),
      isReadByKevin: fields['by'] == 'kevin',
    );
  }

  final String title;

  /// A day when [allDay], and else a clock time in [timeZone].
  final DateTime start;

  /// The day after the last one when [allDay], and else a clock time in
  /// [endTimeZone]. Null when the email doesn't say.
  final DateTime? end;
  final bool allDay;

  /// Null for the person's own. So is [endTimeZone] for [timeZone].
  final String? timeZone;
  final String? endTimeZone;
  final String location;
  final String description;
  final String emailSubject;

  /// True when Kevin read the event in the words of the email. False when the
  /// sender had put it there for calendars to read.
  final bool isReadByKevin;

  static DateTime? _readTime(String? text, {required bool allDay}) {
    final shape = allDay ? _dayShape : _clockTimeShape;
    if (text == null || !shape.hasMatch(text)) return null;
    final time = readDayOrClockTime(text);
    // Dart reads February 30 as March 2.
    final written = allDay ? writeDay(time) : writeClockTime(time);
    return written == text ? time : null;
  }

  static DateTime? _readEnd(String? text, DateTime start, {required bool allDay}) {
    final end = _readTime(text, allDay: allDay);
    if (end == null) return null;
    if (allDay) return end.isAfter(start) ? end : null;
    // A flight to the west can land at an earlier clock time than it leaves.
    return end.isBefore(start.subtract(oneDay)) ? null : end;
  }

  static String? _readZone(String? text) {
    if (text == null || !_zoneShape.hasMatch(text)) return null;
    return text;
  }

  static String _cut(String? text, int longest) {
    final trimmed = (text ?? '').trim();
    return trimmed.length <= longest ? trimmed : trimmed.substring(0, longest);
  }
}
