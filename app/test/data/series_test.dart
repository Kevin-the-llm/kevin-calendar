// Changing and deleting repeating events in the demo, through the same calls
// that the screens make.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_api.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/data/fake_calendar_api.dart';
import 'package:kevincalendar/data/models.dart';

const _standUp = Event(
  id: 'stand-up',
  calendarId: 'c_work',
  allDay: true,
  start: '2026-12-25',
  end: '2026-12-26',
  title: 'Stand-up',
  rrule: 'FREQ=DAILY;COUNT=5',
);

final _firstDay = DateTime.utc(2026, 12, 20);
final _dayAfter = DateTime.utc(2027, 1, 10);

void main() {
  late FakeCalendarApi api;
  late CalendarData data;

  setUp(() async {
    api = FakeCalendarApi();
    data = CalendarData(api, onSignInNeeded: () {});
    await api.createEvent(_standUp, key: 'stand-up');
  });

  Future<List<Instance>> listInstances() async {
    final instances = await api.instances(_firstDay, _dayAfter);
    final ofSeries = instances.where((instance) => instance.seriesId != null).toList();
    ofSeries.sort((first, second) => first.start.compareTo(second.start));
    return ofSeries;
  }

  /// The days it is on, like 25 26 27, with the title where it is another one.
  Future<String> listDays() async {
    final words = <String>[];
    for (final instance in await listInstances()) {
      final title = instance.title == 'Stand-up' ? '' : instance.title;
      words.add('${instance.start.day}$title');
    }
    return words.join(' ');
  }

  Future<void> change(int index, Map<String, Object?> changes, RepeatScope covers) async {
    final instance = (await listInstances())[index];
    final isOfSeries = instance.eventId == instance.seriesId;
    var event = await api.event(instance.eventId);
    if (isOfSeries) event = event.occurrence(instance.recurrenceId!);
    await data.changeEvent(event, changes, instance: instance, covers: covers);
  }

  test('a change of one event, of the following and of all', () async {
    expect(await listDays(), '25 26 27 28 29');

    await change(1, {'title': 'A'}, RepeatScope.one);
    expect(await listDays(), '25 26A 27 28 29');

    await change(0, {'title': 'B'}, RepeatScope.all);
    expect(await listDays(), '25B 26A 27B 28B 29B');
  });

  test('the following events become a series of their own', () async {
    await change(3, {'title': 'A', 'rrule': 'FREQ=DAILY;COUNT=2'}, RepeatScope.following);

    expect(await listDays(), '25 26 27 28A 29A');
    expect((await listInstances()).map((instance) => instance.seriesId).toSet(), hasLength(2));
  });

  test('the following events do not happen more often after a change', () async {
    await change(3, {'title': 'A'}, RepeatScope.following);

    expect(await listDays(), '25 26 27 28A 29A');
  });

  test('moving all events moves the changed one along', () async {
    await change(1, {'title': 'A'}, RepeatScope.one);
    await change(0, {'start': '2026-12-26', 'end': '2026-12-27'}, RepeatScope.all);

    // The changed one keeps its own day.
    expect(await listDays(), '26 26A 28 29 30');
  });

  test('a series on two weekdays does not move as a whole to another day', () async {
    await change(0, {'rrule': 'FREQ=WEEKLY;BYDAY=FR,SU'}, RepeatScope.all);
    final sunday = (await listInstances())[1];

    expect(await data.listScopesForMove(sunday, startBy: const Duration(days: 1)), [
      RepeatScope.one,
      RepeatScope.following,
    ]);
    expect(await data.listScopesForMove(sunday, startBy: Duration.zero), RepeatScope.values);
  });

  test('a day that was changed before moves alone', () async {
    await change(1, {'title': 'A'}, RepeatScope.one);
    final changed = (await listInstances())[1];

    final scopes = await data.listScopesForMove(changed, startBy: const Duration(days: 1));

    expect(scopes, [RepeatScope.one]);
  });

  test('guests hear of a deleted day under the series, and it is not called off', () async {
    final guests = [
      {'address': 'sam@example.com'},
    ];
    await change(0, {'guests': guests}, RepeatScope.all);
    await change(1, {'title': 'A'}, RepeatScope.one);
    data.takeUntold();
    final changed = (await listInstances())[1];

    await data.deleteEvent(changed);

    final untold = data.takeUntold().single;
    expect(untold.eventId, changed.seriesId);
    expect(untold.isCancelled, isFalse);

    await data.deleteEvent((await listInstances()).first, covers: RepeatScope.all);
    expect(data.takeUntold().single.isCancelled, isTrue);
  });

  for (final (covers, daysLeft) in [
    (RepeatScope.one, '25 26 28 29'),
    (RepeatScope.following, '25 26'),
    (RepeatScope.all, ''),
  ]) {
    test('deleting ${covers.name} and taking it back', () async {
      final instance = (await listInstances())[2];

      final undo = await data.deleteEvent(instance, covers: covers);
      expect(await listDays(), daysLeft);

      await undo();
      expect(await listDays(), '25 26 27 28 29');
    });
  }
}
