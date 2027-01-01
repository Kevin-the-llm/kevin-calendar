// What the widgets on a phone's home screen get, and what a tap on them opens.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_cache.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/data/days.dart';
import 'package:kevincalendar/data/guests.dart';
import 'package:kevincalendar/data/fake_calendar_api.dart';
import 'package:kevincalendar/data/sealed_box.dart';
import 'package:kevincalendar/platform/channel.dart';
import 'package:kevincalendar/platform/home_widgets.dart';

import '../data/recording_api.dart';

/// The demo's calendar at noon on a Friday, with the week around it.
Future<CalendarData> _loadDemo({bool hasTasks = false, CalendarCache? cache}) async {
  final api = FakeCalendarApi(now: christmasNoon, hasTasks: hasTasks);
  final data = CalendarData(api, onSignInNeeded: () {}, now: christmasNoon, cache: cache);
  await data.start(listens: false);
  await pumpEventQueue();
  return data;
}

Map<String, Object?> _findEntry(Map<String, Object?> calendar, String title) {
  final entries = (calendar['entries']! as List).cast<Map<String, Object?>>();
  return entries.firstWhere((entry) => entry['title'] == title);
}

/// Keeps what Android is told to show.
List<Map<String, Object?>> _listenAsAndroid({bool Function()? isFull}) {
  final shown = <Map<String, Object?>>[];
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(platformChannel, (call) async {
    if (isFull?.call() ?? false) throw PlatformException(code: 'platform');
    expect(call.method, 'showOnWidgets');
    final text = (call.arguments as Map)['calendar'] as String;
    shown.add(jsonDecode(text) as Map<String, Object?>);
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(platformChannel, null));
  return shown;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the widgets get the months around today, with the words to draw', () async {
    final data = await _loadDemo();
    final calendar = widgetCalendar(data);

    expect(calendar['time_zone'], 'Europe/Paris');
    expect(calendar['week_start'], 'monday');
    expect(calendar['first_month'], '2026-11-01');
    expect(calendar['month_after'], '2027-07-01');
    final lunch = data
        .entriesBetween(addDays(data.today, 1), addDays(data.today, 2))
        .firstWhere((entry) => entry.title == 'Lunch');
    expect(_findEntry(calendar, 'Lunch'), {
      'title': 'Lunch',
      'details': "12:30 to 2:30 pm, Mum and Dad's",
      'colour': 'teal',
      'event_id': lunch.instance.eventId,
      'start': lunch.instance.start.millisecondsSinceEpoch,
      'is_long': false,
      'first_day': '2026-12-26',
      'day_after': '2026-12-27',
      'over_at': '2026-12-26T14:30',
    });
  });

  test('an event of several days is on each of them', () async {
    final away = _findEntry(widgetCalendar(await _loadDemo()), 'Sam is away');

    expect(away['is_long'], true);
    expect(away['first_day'], '2026-12-26');
    expect(away['day_after'], '2026-12-28');
    expect(away['over_at'], '2026-12-28T00:00');
  });

  test('a declined event is not on the widgets', () async {
    final data = await _loadDemo();
    final invitation = data
        .entriesBetween(data.today, addDays(data.today, 7))
        .firstWhere((entry) => entry.title == 'Board games');
    expect(jsonEncode(widgetCalendar(data)), contains('Board games'));

    await data.answer(invitation.instance.eventId, Answer.declined);

    expect(jsonEncode(widgetCalendar(data)), isNot(contains('Board games')));
  });

  test('a phone has the coming tasks, also when no screen showed them', () async {
    final cache = CalendarCache(MemorySealedBox());
    final bins = _findEntry(
      widgetCalendar(await _loadDemo(hasTasks: true, cache: cache)),
      'Put the bins out',
    );

    expect(bins['event_id'], null);
    expect(bins['details'], '9:30 pm');
    expect(bins['over_at'], '2026-12-26T00:00', reason: 'it stays open until the day is over');
  });

  test('the widgets are drawn again when something changes, and only then', () async {
    final shown = _listenAsAndroid();
    final data = CalendarData(RecordingApi(), onSignInNeeded: () {}, now: christmasNoon);
    final homeWidgets = HomeWidgets(data);
    addTearDown(homeWidgets.stop);
    await homeWidgets.show();
    expect(shown, isEmpty, reason: 'nothing is loaded yet');

    await data.start(listens: false);
    await pumpEventQueue();
    await homeWidgets.show();
    await homeWidgets.show();
    expect(shown, hasLength(1));

    await data.setShown(data.calendars.firstWhere((it) => it.name == 'Family'), false);
    await homeWidgets.show();
    expect(shown, hasLength(2));
    expect(jsonEncode(shown.last), isNot(contains('Call Grandma')));
  });

  test('a calendar that could not be kept is sent again', () async {
    var isFull = true;
    final shown = _listenAsAndroid(isFull: () => isFull);
    final homeWidgets = HomeWidgets(await _loadDemo());
    addTearDown(homeWidgets.stop);
    await homeWidgets.show();
    isFull = false;
    await homeWidgets.show();

    expect(shown, hasLength(1));
  });
}
