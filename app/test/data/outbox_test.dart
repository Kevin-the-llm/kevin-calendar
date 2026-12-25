// Changes that are made away from home, and what becomes of them.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_api.dart';
import 'package:kevincalendar/data/calendar_cache.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/data/models.dart';
import 'package:kevincalendar/data/sealed_box.dart';

import 'recording_api.dart';

final _today = DateTime.utc(2026, 12, 25);
final _tomorrow = DateTime.utc(2026, 12, 26);

const _stamps = Event(
  id: 'stamps',
  calendarId: 'c_work',
  allDay: false,
  start: '2026-12-25T18:00',
  end: '2026-12-25T18:30',
  timeZone: 'Europe/London',
  title: 'Buy stamps',
);

void main() {
  late RecordingApi api;
  late MemorySealedBox box;
  late CalendarData data;

  Future<void> startApp() async {
    data = CalendarData(api, onSignInNeeded: () {}, cache: CalendarCache(box), now: christmasNoon);
    await data.start();
    await data.show(_today, _tomorrow);
    await pumpEventQueue();
  }

  setUp(() async {
    api = RecordingApi();
    box = MemorySealedBox();
    await startApp();
  });

  List<String> titles() => [
    for (final entry in data.entriesBetween(_today, _tomorrow)) entry.title,
  ];

  Instance find(String title) =>
      data.entriesBetween(_today, _tomorrow).firstWhere((entry) => entry.title == title).instance;

  Future<Saved> change(String title, Map<String, Object?> changes) async {
    final instance = find(title);
    return data.changeEvent(await data.event(instance), changes, instance: instance);
  }

  Future<void> leaveHome() async {
    api.isAway = true;
    await data.refresh();
  }

  Future<void> comeHome() async {
    api.isAway = false;
    await data.refresh();
  }

  test('a change at home is saved at once', () async {
    expect(await data.createEvent(_stamps), Saved.atHome);
    expect(await change('Buy stamps', {'title': 'Post cards'}), Saved.atHome);

    expect(api.sent, ['create Buy stamps', 'change title']);
    expect(titles(), contains('Post cards'));
    expect(data.waitingCount, 0);
  });

  test('changes made away from home are shown, kept and sent in order', () async {
    // The phone has a copy of an event that was opened before.
    await data.event(find('Walk'));
    await leaveHome();

    expect(await data.createEvent(_stamps), Saved.onPhone);
    expect(await change('Walk', {'title': 'Long walk'}), Saved.onPhone);
    await data.deleteEvent(find('Call Grandma'));

    expect(titles(), ['Long walk', 'Buy stamps']);
    expect(find('Buy stamps').isWaiting, isTrue);
    expect(find('Buy stamps').start, DateTime.utc(2026, 12, 25, 18));

    await startApp();
    expect(titles(), ['Long walk', 'Buy stamps']);
    expect(find('Buy stamps').isWaiting, isTrue);
    expect(data.waitingCount, 3);

    await comeHome();
    expect(api.sent, ['create Buy stamps', 'change title', 'delete']);
    expect(data.waitingCount, 0);
  });

  test('changes to an event that home never saw go into one', () async {
    await leaveHome();
    await data.createEvent(_stamps);
    await change('Buy stamps', {'title': 'Post cards'});
    expect((await data.event(find('Post cards'))).title, 'Post cards');

    await comeHome();

    expect(api.sent, ['create Post cards']);
  });

  test('an event that was made and deleted away from home is never sent', () async {
    await leaveHome();
    await data.createEvent(_stamps);
    await data.deleteEvent(find('Buy stamps'));

    await comeHome();

    expect(api.sent, isEmpty);
    expect(titles(), isNot(contains('Buy stamps')));
  });

  test('an event whose answer got lost can be changed, and its delete taken back', () async {
    api.losesNextAnswer = true;
    await data.createEvent(_stamps);
    await leaveHome();
    await change('Buy stamps', {'title': 'Post cards'});
    expect((await data.event(find('Post cards'))).title, 'Post cards');

    final undo = await data.deleteEvent(find('Post cards'));
    expect(titles(), isNot(contains('Post cards')));
    await undo();
    await comeHome();

    expect(titles(), contains('Post cards'));
    expect(api.sent.where((call) => call == 'delete'), isEmpty);
  });

  test('a delete can be taken back away from home', () async {
    await leaveHome();
    final undo = await data.deleteEvent(find('Walk'));
    expect(titles(), isNot(contains('Walk')));

    await undo();
    expect(titles(), contains('Walk'));

    await comeHome();
    expect(api.sent, isEmpty);
  });

  test('a change whose answer got lost is sent again with the same key', () async {
    api.losesNextAnswer = true;
    expect(await data.createEvent(_stamps), Saved.onPhone);

    await startApp();

    expect(api.sent, ['create Buy stamps', 'create Buy stamps']);
    expect(api.keys.toSet(), hasLength(1));
    expect(data.waitingCount, 0);
  });

  test('a change that home refuses later is taken away and told', () async {
    await leaveHome();
    await data.createEvent(_stamps);
    api.nextFailure = const CalendarRefused('You can only look at this calendar.');

    await comeHome();

    expect(titles(), isNot(contains('Buy stamps')));
    expect(data.takeRefusals(), ['You can only look at this calendar.']);
    expect(data.takeRefusals(), isEmpty);
  });

  test('a change that home refuses at once throws', () async {
    api.nextFailure = const CalendarRefused('No.');

    await expectLater(data.createEvent(_stamps), throwsA(isA<CalendarRefused>()));

    expect(titles(), isNot(contains('Buy stamps')));
    expect(data.takeRefusals(), isEmpty);
  });

  group('when someone else changed the same thing', () {
    /// Changes the walk, which has another title at home by now.
    Future<void> meetConflict({bool isDeleted = false}) async {
      final instance = find('Walk');
      final walk = await data.event(instance);
      final theirs = Event.fromJson({...walk.toJson(), 'title': 'Swim', 'revision': 5});
      if (isDeleted) await api.deleteEvent(walk.id, key: 'theirs');
      api.sent.clear();
      api.nextFailure = EventConflict('Changed.', event: theirs, isDeleted: isDeleted);
      final saved = await data.changeEvent(walk, {'title': 'Long walk'}, instance: instance);
      expect(saved, Saved.asksFirst);
      expect(data.conflict, isNotNull);
    }

    test('the person can keep their own change', () async {
      await meetConflict();
      final firstKey = api.keys.last;

      await data.keepMine(data.conflict!);

      expect(data.conflict, isNull);
      expect(api.baseRevisions, [1, 5]);
      expect(api.keys.last, isNot(firstKey));
      expect(titles(), contains('Long walk'));
    });

    test('the person can keep the other change', () async {
      await meetConflict();

      await data.keepTheirs(data.conflict!);

      expect(data.conflict, isNull);
      expect(data.waitingCount, 0);
      expect(titles(), isNot(contains('Long walk')));
    });

    test('a deleted event comes back with the change', () async {
      await meetConflict(isDeleted: true);

      await data.keepMine(data.conflict!);

      expect(api.sent, ['change title', 'restore', 'change title']);
      expect(titles(), contains('Long walk'));
    });

    test('later changes to it wait for the answer', () async {
      await meetConflict();
      await change('Long walk', {'location': 'Park'});
      expect(api.sent, ['change title']);

      await data.keepMine(data.conflict!);

      expect(api.sent, ['change title', 'change title', 'change location']);
      expect(data.waitingCount, 0);
    });
  });
}
