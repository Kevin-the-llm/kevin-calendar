// The Dart classes against the examples in shared/api/examples, which the
// server's tests check too.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/app_password.dart';
import 'package:kevincalendar/data/calendar_file.dart';
import 'package:kevincalendar/data/debug_report.dart';
import 'package:kevincalendar/data/google_calendar.dart';
import 'package:kevincalendar/data/kevin.dart';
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

  test('DayTasks reads its example', () {
    final answer = DayTasks.fromJson(_readExample('DayTasks'));

    expect((answer.isOn, answer.canChange), (true, true));
    expect(answer.website, 'https://tasks.example.com');
    expect((answer.tasks.first.day, answer.tasks.first.time), (DateTime.utc(2027, 1, 4), null));
    expect(answer.tasks.last.time, '18:00');
  });

  test('KevinMemory reads its example', () {
    final memory = KevinMemory.fromJson(_readExample('KevinMemory'));

    expect((memory.isAvailable, memory.isOn), (true, true));
  });

  test('AppPassword reads its examples', () {
    final list = _readExample('AppPasswordList')['app_passwords'] as List;
    final appPasswords = readList(list, AppPassword.fromJson);
    final newPassword = NewAppPassword.fromJson(_readExample('NewAppPassword'));

    expect(appPasswords.first.lastUsedAt, DateTime.utc(2026, 12, 26, 8));
    expect(appPasswords.last.lastUsedAt, null);
    expect(newPassword.appPassword.name, 'Thunderbird');
    expect(newPassword.password, startsWith('abcd-'));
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

  test('the trash reads its example', () {
    final items = readList(_readExample('Trash')['items'], DeletedEvent.fromJson);

    expect(items.first.deletedAt, DateTime.utc(2026, 12, 28, 18, 5));
    expect((items.first.recurrenceId, items.first.isWholeSeries), (null, false));
    expect((items.last.recurrenceId, items.last.isWholeSeries), ('2027-01-04T09:00', false));
  });

  test('ImportPreview reads its example', () {
    final calendars = _readExample('ImportPreview')['calendars'] as List;
    final found = [for (final it in calendars) FoundCalendar.fromJson(it as Map<String, Object?>)];

    expect(found.first.name, 'Work');
    expect(found.first.timeZone, 'Europe/Paris');
    expect(found.last.colour, 'teal');
    expect(found.last.eventCount, 31);
  });

  test('ImportReport reads its example', () {
    final report = ImportReport.fromJson(_readExample('ImportReport'));

    expect(report.isFinished, isTrue);
    expect((report.added, report.updated, report.unchanged, report.skipped), (240, 2, 1, 2));
    expect(report.notes.first.skipped, isTrue);
    expect(report.notes.first.day, DateTime.utc(2019, 5, 6));
  });

  test('Me says which client home has at Google', () {
    final me = Me.fromJson(_readExample('Me'));

    expect(me.googleClientId, '1234-made-up.apps.googleusercontent.com');
  });

  test('GoogleCalendarList reads its example', () {
    final answer = _readExample('GoogleCalendarList');
    final calendars = readList(answer['calendars'], GoogleCalendar.fromJson);

    expect(calendars.first.name, 'Alex');
    expect(calendars.first.calendarId, isNotNull);
    expect((calendars.last.colour, calendars.last.calendarId), ('green', null));
  });

  test('GoogleImportReport reads its example', () {
    final step = GoogleImportStep.fromJson(_readExample('GoogleImportReport'));

    expect((step.report.done, step.report.total, step.report.skipped), (1200, 3100, 1));
    expect(step.nextEvent, '4f0ab7c2@google.com');
  });

  test('Calendar keeps every field of its examples', () {
    for (final example in _readExample('CalendarList')['calendars'] as List) {
      expect(Calendar.fromJson(example as Map<String, Object?>).toJson(), example);
    }
  });

  test('HolidayCountries reads its example', () {
    final countries = _readExample('HolidayCountries')['countries'] as List;
    final [france, japan] = [
      for (final country in countries) HolidayCountry.fromJson(country as Map<String, Object?>),
    ];

    expect((france.code, france.name, france.languages.first.name), ('FR', 'France', 'Français'));
    expect(france.regions.first.code, '6AE');
    expect([...japan.languages, ...japan.regions], isEmpty);
  });

  test('KevinDraft reads its example', () {
    final example = _readExample('KevinDraft');
    final read = KevinDraft.fromJson(example);

    final draft = example['draft'] as Map;
    expect((read.title, read.location), (draft['title'], draft['location']));
    expect((read.start, read.end, read.rrule), (draft['start'], draft['end'], draft['rrule']));
    expect([for (final part in read.unsure) part.name], example['unsure']);
  });

  test('DebugReport reads its example, and has what the app sent', () {
    final example = _readExample('DebugReport');
    final report = DebugReport.fromJson(example);
    final sent = NewDebugReport(
      isAfterCrash: true,
      appVersion: '1.0.0',
      platform: 'android 15',
      note: '',
      lines: const ['started'],
    );

    expect((report.id, report.analysis), (example['id'], example['analysis']));
    expect(example.keys, containsAll(sent.toJson().keys));
  });

  test('KevinAnswer reads its example', () {
    final example = _readExample('KevinAnswer');
    final answer = KevinAnswer.fromJson(example);

    expect(answer.answer, example['answer']);
    expect(answer.sources, hasLength((example['sources'] as List).length));
  });

  test('Event keeps every field of its example', () {
    final example = _readExample('Event');

    expect(Event.fromJson(example).toJson(), example);
  });

  test('Event reads its guests', () {
    final event = Event.fromJson(_readExample('Event'));

    expect((event.guests.first.name, event.guests.first.answer), ('Sam', Answer.accepted));
    expect(
      (event.guests.last.shownName, event.guests.last.isOptional),
      ('robin@example.org', true),
    );
    expect((event.organizer!.isMe, event.guestsToTell), (true, 1));
  });

  test('Contacts reads its example', () {
    final contacts = readList(_readExample('Contacts')['contacts'], Guest.fromJson);

    expect((contacts.single.address, contacts.single.name), ('robin@example.org', 'Robin'));
  });

  test('BusyTimes reads its example', () {
    final people = readList(_readExample('BusyTimes')['people'], BusyPerson.fromJson);

    expect(people.first.times.single.start, DateTime.utc(2027, 1, 4, 8));
    expect(people.last.isKnown, isFalse);
    expect(people.last.times, isEmpty);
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
