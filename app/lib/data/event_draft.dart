import 'dart:convert';
import 'dart:math';

import 'days.dart';
import 'kevin.dart';
import 'models.dart';
import 'repeat_rule.dart';

/// An event while the person fills it in. Nothing is saved from here.
class EventDraft {
  EventDraft({
    required this.calendarId,
    required this.start,
    required this.end,
    required this.timeZone,
    this.endTimeZone,
    this.allDay = false,
    this.title = '',
    this.description = '',
    this.location = '',
    this.videoLink = '',
    this.colour,
    this.attachments = const [],
    this.busy = true,
    this.visibility = 'default',
    String? rrule,
    this.reminders,
    this.guests = const [],
    this.kind = eventKind,
    this.birthYear,
  }) : _pickedRule = rrule,
       _pickedRuleOn = start;

  /// [ownTimeZone] is for an all-day event that becomes a timed one.
  factory EventDraft.of(Event event, {required String ownTimeZone}) {
    final end = readDayOrClockTime(event.end);
    return EventDraft(
      calendarId: event.calendarId,
      start: readDayOrClockTime(event.start),
      end: event.allDay ? addDays(end, -1) : end,
      timeZone: event.timeZone ?? ownTimeZone,
      endTimeZone: event.endTimeZone,
      allDay: event.allDay,
      title: event.title,
      description: event.description,
      location: event.location,
      videoLink: event.videoLink,
      colour: event.colour,
      attachments: event.attachments,
      busy: event.busy,
      visibility: event.visibility,
      rrule: event.rrule,
      reminders: event.reminders,
      guests: event.guests,
      kind: event.kind,
      birthYear: event.birthYear,
    );
  }

  String calendarId;
  bool allDay;

  /// Clock times in [timeZone] and [endTimeZone]. When [allDay], only their
  /// days count, and [end] is on the last day.
  DateTime start, end;
  String timeZone;

  /// Null when it is [timeZone] too.
  String? endTimeZone;
  String title;
  String description;
  String location;
  String videoLink;

  /// Null for the calendar's colour.
  String? colour;
  List<Attachment> attachments;
  bool busy;
  String visibility;

  /// The rule that the event had or the person picked, and the start at that time.
  String? _pickedRule;
  DateTime _pickedRuleOn;

  /// The person's own reminders, or null for those of the calendar.
  List<int>? reminders;

  /// Everyone who is invited.
  List<Guest> guests;

  /// [eventKind] or [birthdayKind]. birthdays.dart fills in a birthday.
  final String kind;
  int? birthYear;

  /// How it repeats, as the API writes it, or null. "Every Monday" becomes
  /// "every Tuesday" when the start moves to a Tuesday.
  String? get rrule {
    final pickedRule = _pickedRule;
    if (pickedRule == null || dayOf(start) == dayOf(_pickedRuleOn)) return pickedRule;
    final rule = RepeatRule.read(pickedRule);
    return rule?.movedWith(_pickedRuleOn, start).write() ?? pickedRule;
  }

  set rrule(String? rule) {
    _pickedRule = rule;
    _pickedRuleOn = start;
  }

  /// Whether the person picked another rule than [event] has. A rule that only
  /// moved along with the start doesn't count.
  bool picksOtherRuleThan(Event event) => _pickedRule != event.rrule;

  /// Whether the events after [event] can change like this too. One that was changed
  /// by itself before has its own times, and doesn't know the rule of its series.
  bool fitsRestOfSeries(Event event) {
    if (event.seriesId == null) return true;
    final changes = changesFrom(event);
    const times = ['all_day', 'start', 'end', 'time_zone'];
    return !times.any(changes.containsKey);
  }

  /// Whether all of the series of [event] can change like this. The service moves
  /// its first day by as much as this one moved, and that day has to fit the rule.
  bool fitsWholeSeries(Event event) {
    final newRule = rrule;
    final oldRule = event.rrule;
    if (event.seriesId != null) return newRule == null && fitsRestOfSeries(event);
    if (newRule == null || oldRule == null) return true;
    final oldStart = readDayOrClockTime(event.start);
    final isSameDay = dayOf(start) == dayOf(oldStart);
    if (isSameDay && newRule == oldRule) return true;
    final oldDays = RepeatRule.read(oldRule);
    final newDays = RepeatRule.read(newRule);
    if (oldDays == null || newDays == null) return false;
    if (isSameDay) return newDays.hasSameDaysAs(oldDays);
    // Of "every Monday and Wednesday" only one moves, and the Wednesday after the
    // second Tuesday can be the third one.
    if (oldDays.weekdays.length > 1 || oldDays.weekOfMonth != null) return false;
    if (oldDays.monthDay != null && !_staysInEveryMonth(oldStart)) return false;
    return newDays.hasSameDaysAs(oldDays.movedWith(oldStart, start));
  }

  /// Whether a move from [oldStart] gives the same day in every month. The months
  /// differ after the 28th.
  bool _staysInEveryMonth(DateTime oldStart) =>
      monthOf(start) == monthOf(oldStart) && start.day <= 28 && oldStart.day <= 28;

  /// Fills in what Kevin read in a sentence. The rest stays as it is.
  void takeFrom(KevinDraft read) {
    title = read.title;
    location = read.location;
    allDay = read.allDay;
    start = readDayOrClockTime(read.start);
    end = readDayOrClockTime(read.end);
    if (allDay) end = addDays(end, -1);
    endTimeZone = null;
    rrule = read.rrule;
  }

  /// Turns "All day" on, or off again for a draft that still has its times.
  void setAllDay(bool isOn) {
    allDay = isOn;
    // With two zones the clock times can't be compared.
    if (endTimeZone != null) return;
    if (isOn && _endsInNightAfterLastDay) end = end.subtract(oneDay);
    if (!isOn && (end == dayOf(end) || end.isBefore(start))) end = end.add(oneDay);
  }

  /// Whether the day of the end shouldn't count for an all-day event: it ends as
  /// that day starts, or it is short and only runs past midnight.
  bool get _endsInNightAfterLastDay {
    if (!dayOf(end).isAfter(dayOf(start))) return false;
    return end == dayOf(end) || end.difference(start) < oneDay;
  }

  /// Moves the start. The end moves along, so the length stays.
  void moveStart(DateTime newStart) {
    end = end.add(newStart.difference(start));
    start = newStart;
  }

  /// Turns "All day" off for a draft without times. It starts at the time of
  /// [moment], and ends [length] later on the last day.
  void takeTimesFrom(DateTime moment, Duration length) {
    allDay = false;
    final time = moment.difference(dayOf(moment));
    start = dayOf(start).add(time);
    end = dayOf(end).add(time + length);
  }

  /// Changes the day of the start, and keeps its time.
  void moveStartDay(DateTime day) => moveStart(day.add(start.difference(dayOf(start))));

  /// Changes the day of the end, and keeps its time.
  void setEndDay(DateTime day) => end = day.add(end.difference(dayOf(end)));

  /// Sets the time of the end.
  void setEndTime(Duration timeOfDay) {
    final hasTwoZones = endTimeZone != null;
    end = endAtTime(start, end, timeOfDay, canBeBeforeStart: hasTwoZones);
  }

  /// Why this can't be saved, in words to show, or null.
  String? get problem {
    if (allDay && dayOf(end).isBefore(dayOf(start))) return 'It ends before it starts.';
    // With two zones only the service can tell.
    if (!allDay && endTimeZone == null && end.isBefore(start)) return 'It ends before it starts.';
    final until = rrule == null ? null : RepeatRule.read(rrule!)?.until;
    if (until != null && until.isBefore(dayOf(start))) {
      return 'It stops repeating before it starts.';
    }
    return null;
  }

  /// The event to save. [id] is a new one from [newEventId], or the event's own.
  Event toEvent(String id) => Event(
    id: id,
    calendarId: calendarId,
    allDay: allDay,
    start: allDay ? writeDay(start) : writeClockTime(start),
    end: allDay ? writeDay(addDays(end, 1)) : writeClockTime(end),
    timeZone: allDay ? null : timeZone,
    endTimeZone: allDay ? null : endTimeZone,
    title: title.trim(),
    description: description.trim(),
    location: location.trim(),
    videoLink: videoLink,
    colour: colour,
    attachments: attachments,
    busy: busy,
    visibility: visibility,
    rrule: rrule,
    reminders: reminders,
    guests: guests,
    kind: kind,
    birthYear: birthYear,
  );

  /// The fields that differ from [event], by their API names.
  Map<String, Object?> changesFrom(Event event) {
    // The service looks after these.
    const notTyped = {
      'revision',
      'status',
      'series_id',
      'recurrence_id',
      'details_hidden',
      'organizer',
      'my_answer',
      'is_reply_due',
      'guests_to_tell',
    };
    final before = event.toJson();
    final changes = <String, Object?>{};
    toEvent(event.id).toJson().forEach((name, value) {
      if (!notTyped.contains(name) && !_isSame(before[name], value)) changes[name] = value;
    });
    return changes;
  }
}

/// Reminders, guests and attachments are lists, which are never equal by themselves.
bool _isSame(Object? before, Object? after) => jsonEncode(before) == jsonEncode(after);

/// A new random UUID (version 4). The app makes it, so that sending an event
/// twice never makes two.
String newEventId() {
  final random = Random.secure();
  final bytes = [for (var index = 0; index < 16; index++) random.nextInt(256)];
  bytes[6] = 0x40 | (bytes[6] & 0x0f);
  bytes[8] = 0x80 | (bytes[8] & 0x3f);
  final digits = [for (final byte in bytes) byte.toRadixString(16).padLeft(2, '0')].join();
  return [
    digits.substring(0, 8),
    digits.substring(8, 12),
    digits.substring(12, 16),
    digits.substring(16, 20),
    digits.substring(20),
  ].join('-');
}
