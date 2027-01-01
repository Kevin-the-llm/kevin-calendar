// The phone's own copy of the calendar, so that it opens at once and away from
// home. It is the API's JSON in sealed files. The web app has none.
import 'dart:convert';

import 'days.dart';
import 'models.dart';
import 'pending_change.dart';
import 'sealed_box.dart';

/// How many opened events are kept in full.
const _mostEvents = 500;

/// Everything but the months and events.
class CacheState {
  const CacheState({
    required this.cursor,
    required this.settings,
    required this.calendars,
    required this.offsets,
    required this.otherOffsets,
    required this.months,
  });

  factory CacheState.fromJson(Map<String, Object?> json) => CacheState(
    cursor: json['cursor'] as String,
    settings: Settings.fromJson(json['settings'] as Map<String, Object?>),
    calendars: readList(json['calendars'], Calendar.fromJson),
    offsets: readList(json['offsets'], ZoneOffset.fromJson),
    otherOffsets: _readOtherOffsets(json['other_offsets']),
    months: [for (final month in json['months'] as List) readDayOrClockTime(month as String)],
  );

  /// A copy from an older version of the app doesn't have them.
  static Map<String, List<ZoneOffset>> _readOtherOffsets(Object? json) {
    final offsets = <String, List<ZoneOffset>>{};
    (json as Map<String, Object?>? ?? const {}).forEach((zone, zoneOffsets) {
      offsets[zone] = readList(zoneOffsets, ZoneOffset.fromJson);
    });
    return offsets;
  }

  /// What the copy has seen. See /v1/sync.
  final String cursor;
  final Settings settings;
  final List<Calendar> calendars;

  /// The offsets of the person's zone.
  final List<ZoneOffset> offsets;

  /// Those of the other zones in the settings, by their names.
  final Map<String, List<ZoneOffset>> otherOffsets;

  /// The months that have a file.
  final List<DateTime> months;

  Map<String, Object?> toJson() => {
    'cursor': cursor,
    'settings': settings.toJson(),
    'calendars': [for (final calendar in calendars) calendar.toJson()],
    'offsets': [for (final offset in offsets) offset.toJson()],
    'other_offsets': {
      for (final MapEntry(key: zone, value: zoneOffsets) in otherOffsets.entries)
        zone: [for (final offset in zoneOffsets) offset.toJson()],
    },
    'months': [for (final month in months) writeDay(month)],
  };
}

class CalendarCache {
  CalendarCache(this.box);

  final SealedBox box;

  static const _ownerName = 'owner';
  static const _stateName = 'state';
  static const _eventListName = 'events';
  static const _outboxName = 'outbox';

  /// The ids of the kept events, the newest last. Null until it is needed.
  List<String>? _eventIds;

  /// True after the copy could not be written, as on a full phone. It then stays
  /// as it is, with its old cursor, so the next start catches up from there.
  bool _isStuck = false;

  /// Writes a part of the copy. Failing is no reason to not show the calendar.
  Future<void> _update(Future<void> Function() write) async {
    if (_isStuck) return;
    try {
      await write();
    } on Exception {
      _isStuck = true;
    }
  }

  /// Makes sure that the copy is [owner]'s, and empties it when it is someone
  /// else's.
  Future<void> openFor(String owner) async {
    if (await box.read(_ownerName) == owner) return;
    await clear();
    await box.write(_ownerName, owner);
  }

  Future<CacheState?> readState() => _read(_stateName, CacheState.fromJson);

  /// Write the months first: the state says what they have seen.
  Future<void> writeState(CacheState state) =>
      _update(() => box.write(_stateName, jsonEncode(state.toJson())));

  /// What happens in [month], or null when it has to come from home.
  Future<List<Instance>?> readMonth(DateTime month) =>
      _read(_monthName(month), (json) => readList(json['instances'], Instance.fromJson));

  /// Null deletes the month.
  Future<void> writeMonth(DateTime month, List<Instance>? instances) => _update(() {
    if (instances == null) return box.write(_monthName(month), null);
    final json = {
      'instances': [for (final instance in instances) instance.toJson()],
    };
    return box.write(_monthName(month), jsonEncode(json));
  });

  Future<Event?> readEvent(String eventId) => _read(_eventName(eventId), Event.fromJson);

  /// Keeps an event that was opened or changed, and lets go of the one that was
  /// opened the longest ago.
  Future<void> writeEvent(Event event) async {
    final eventIds = await _listEvents();
    eventIds
      ..remove(event.id)
      ..add(event.id);
    if (eventIds.length > _mostEvents) await box.write(_eventName(eventIds.removeAt(0)), null);
    await box.write(_eventName(event.id), jsonEncode(event.toJson()));
    await box.write(_eventListName, jsonEncode({'ids': eventIds}));
  }

  /// Brings the kept events up to date with what came from home. A changed
  /// event that is not in [events] was deleted.
  Future<void> updateEvents(Set<String> changedIds, List<Event> events) => _update(() async {
    final eventsById = {for (final event in events) event.id: event};
    for (final eventId in await _listEvents()) {
      if (!changedIds.contains(eventId)) continue;
      final event = eventsById[eventId];
      await box.write(_eventName(eventId), event == null ? null : jsonEncode(event.toJson()));
    }
  });

  Future<void> forgetEvents() => _update(() async {
    for (final eventId in await _listEvents()) {
      await box.write(_eventName(eventId), null);
    }
    _eventIds = [];
    await box.write(_eventListName, null);
  });

  /// The changes that home doesn't have yet.
  Future<List<PendingChange>?> readOutbox() =>
      _read(_outboxName, (json) => readList(json['changes'], PendingChange.fromJson));

  Future<void> writeOutbox(List<PendingChange> changes) {
    if (changes.isEmpty) return box.write(_outboxName, null);
    final json = {
      'changes': [for (final change in changes) change.toJson()],
    };
    return box.write(_outboxName, jsonEncode(json));
  }

  Future<void> clear() async {
    _eventIds = [];
    await box.clear();
  }

  Future<List<String>> _listEvents() async => _eventIds ??=
      await _read(_eventListName, (json) => (json['ids'] as List).cast<String>().toList()) ?? [];

  /// Reads one file. A file that can't be read, like one from an older version
  /// of the app, counts as missing.
  Future<T?> _read<T>(String name, T Function(Map<String, Object?>) read) async {
    try {
      final text = await box.read(name);
      return text == null ? null : read(jsonDecode(text) as Map<String, Object?>);
    } on Exception {
      return null;
    } on TypeError {
      return null;
    }
  }

  String _monthName(DateTime month) => 'month-${writeDay(month)}';

  String _eventName(String eventId) => 'event-$eventId';
}
