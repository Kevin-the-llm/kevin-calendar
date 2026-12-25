// The Dart classes against the examples in shared/api/examples, which the
// server's tests check too.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/models.dart';

Map<String, Object?> _readExample(String name) {
  final text = File('../shared/api/examples/$name.json').readAsStringSync();
  return jsonDecode(text) as Map<String, Object?>;
}

void main() {
  test('Me reads its example', () {
    final example = _readExample('Me');
    final me = Me.fromJson(example);

    expect(me.user.id, (example['user'] as Map)['id']);
    expect(me.household, hasLength((example['household'] as List).length));
  });

  test('Connection reads its example', () {
    final example = _readExample('Connection');
    final connection = Connection.fromJson(example);

    expect(connection.tlsGroup, example['tls_group']);
    expect(connection.viaVpn, example['via'] == 'vpn');
  });

  test('Settings keeps every field of its example', () {
    final example = _readExample('Settings');

    expect(Settings.fromJson(example).toJson(), example);
  });

  test('Changes reads its example', () {
    final example = _readExample('Changes');
    final changes = Changes.fromJson(example);

    expect(changes.cursor, example['cursor']);
    expect(changes.eventIds, (example['event_ids'] as List).toSet());
    expect(changes.events.single.toJson(), (example['events'] as List).single);
    expect(changes.instances.single.toJson(), (example['instances'] as List).single);
  });

  test('SearchResults reads its example', () {
    final results = SearchResults.fromJson(_readExample('SearchResults'));

    expect(results.upcoming.single.title, 'Team sync');
    expect(results.earlier.single.title, 'Christmas Day');
  });

  test('Calendar keeps every field of its examples', () {
    for (final example in _readExample('CalendarList')['calendars'] as List) {
      expect(Calendar.fromJson(example as Map<String, Object?>).toJson(), example);
    }
  });

  test('Event keeps every field of its example', () {
    final example = _readExample('Event');

    expect(Event.fromJson(example).toJson(), example);
  });

  test('Instance reads a day and a moment', () {
    final examples = _readExample('InstanceList')['instances'] as List;
    final [christmas, flight, sync] = [
      for (final example in examples) Instance.fromJson(example as Map<String, Object?>),
    ];

    expect(christmas.start, DateTime.utc(2026, 12, 25));
    expect(flight.start, DateTime.utc(2026, 12, 28, 9, 30));
    expect((sync.seriesId, sync.recurrenceId), (sync.eventId, '2026-12-28T10:00'));
  });
}
