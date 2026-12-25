// The app's own copy: what the phone keeps, and how changes get into it.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_cache.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/data/fake_calendar_api.dart';
import 'package:kevincalendar/data/home_http.dart';
import 'package:kevincalendar/data/live_connection.dart';
import 'package:kevincalendar/data/models.dart';
import 'package:kevincalendar/data/sealed_box.dart';

/// A Friday at noon.
DateTime _now() => DateTime(2026, 12, 25, 12);

final _today = DateTime.utc(2026, 12, 25);
final _tomorrow = DateTime.utc(2026, 12, 26);

/// Answers like the service: only what changed after the first time.
class _LoggingApi extends FakeCalendarApi {
  _LoggingApi() : super(now: _now);

  final cursors = <String?>[];
  int instanceCalls = 0;

  /// The answer to the next call with a cursor.
  Changes? nextChanges;

  /// Thrown at the next call.
  Error? nextError;

  @override
  OpenLive? openLive;

  @override
  Future<Changes> sync(String? cursor, DateTime firstDay, DateTime dayAfter) async {
    final error = nextError;
    nextError = null;
    if (error != null) throw error;
    final everything = await super.sync(cursor, firstDay, dayAfter);
    cursors.add(cursor);
    if (cursor == null) return everything;
    return nextChanges ?? _makeChanges(everything);
  }

  @override
  Future<List<Instance>> instances(DateTime firstDay, DateTime dayAfter) {
    instanceCalls++;
    return super.instances(firstDay, dayAfter);
  }
}

/// A box on a phone that is full, once [isFull].
class _FullBox extends MemorySealedBox {
  bool isFull = false;

  @override
  Future<void> write(String name, String? text) async {
    if (isFull) throw Exception('No space left');
    await super.write(name, text);
  }
}

Changes _makeChanges(Changes everything, {Set<String> eventIds = const {}, Instance? instance}) =>
    Changes(
      cursor: '7',
      reset: false,
      settings: everything.settings,
      calendars: everything.calendars,
      eventIds: eventIds,
      instances: [?instance],
    );

void main() {
  late _LoggingApi api;
  late MemorySealedBox box;

  setUp(() {
    api = _LoggingApi();
    box = MemorySealedBox();
  });

  /// Starts the app, and waits until it has loaded everything around today.
  Future<CalendarData> startApp() async {
    final data = CalendarData(api, onSignInNeeded: () {}, cache: CalendarCache(box), now: _now);
    await data.start();
    await data.show(_today, _tomorrow);
    await pumpEventQueue();
    return data;
  }

  List<String> titlesToday(CalendarData data) => [
    for (final entry in data.entriesBetween(_today, _tomorrow)) entry.title,
  ];

  test('away from home the phone shows its own copy', () async {
    await startApp();
    api.isAway = true;

    final data = await startApp();

    expect(titlesToday(data), ['Call Grandma', 'Walk']);
    expect(data.cantReachHome, isTrue);
    expect(data.settings.timeZone, 'Europe/Paris');
    expect(data.calendars, hasLength(3));
  });

  test('a year back and two years ahead are kept', () async {
    await startApp();

    expect(box.files.keys.where((name) => name.startsWith('month-')), hasLength(37));
    expect(box.files, contains('month-2025-12-01'));
    expect(box.files, contains('month-2028-12-01'));
  });

  test('the next start loads only what changed', () async {
    await startApp();
    final callsBefore = api.instanceCalls;

    await startApp();

    expect(api.cursors, [null, '0']);
    expect(api.instanceCalls, callsBefore);
  });

  test('a changed event replaces its old times', () async {
    final data = await startApp();
    final walk = data.entriesBetween(_today, _tomorrow).last.instance;
    final moved = Instance.fromJson({
      ...walk.toJson(),
      'title': 'Long walk',
      'start': '2026-12-26T14:00:00Z',
      'end': '2026-12-26T18:00:00Z',
    });
    final everything = await api.sync(null, _today, _tomorrow);
    api.nextChanges = _makeChanges(everything, eventIds: {walk.eventId}, instance: moved);

    await data.refresh();

    expect(titlesToday(data), ['Call Grandma']);
    final titlesTomorrow = data
        .entriesBetween(_tomorrow, DateTime.utc(2026, 12, 27))
        .map((entry) => entry.title);
    expect(titlesTomorrow, contains('Long walk'));
    expect(box.files['month-2026-12-01'], contains('Long walk'));
  });

  test('a file that can not be read is loaded from home', () async {
    await startApp();
    box.files['month-2026-12-01'] = '{"instances": [7]}';

    expect(titlesToday(await startApp()), ['Call Grandma', 'Walk']);

    box.files['state'] = 'not JSON';
    expect(titlesToday(await startApp()), ['Call Grandma', 'Walk']);
  });

  test('a copy that can not be written stops nothing, and catches up later', () async {
    final fullBox = _FullBox();
    box = fullBox;
    final data = await startApp();
    final stateBefore = box.files['state'];
    fullBox.isFull = true;
    await data.refresh();
    fullBox.isFull = false;
    await data.refresh();

    expect(data.cantReachHome, isFalse);
    expect(box.files['state'], stateBefore);
    await startApp();
    expect(api.cursors, [null, '0', '7', '0']);
  });

  test('an unexpected error does not stop the calls after it', () async {
    final data = await startApp();
    api.nextError = StateError('A mistake');
    await expectLater(data.refresh(), throwsStateError);

    api.cursors.clear();
    await data.refresh();
    expect(api.cursors, hasLength(1));
  });

  test('an app that is hidden while it starts does not listen', () async {
    var openedCount = 0;
    api.openLive = (lastId) async {
      openedCount++;
      throw const NotHome();
    };
    final data = CalendarData(api, onSignInNeeded: () {}, now: _now);
    addTearDown(data.dispose);
    final starting = data.start();
    data.pause();
    await starting;
    expect(openedCount, 0);

    await data.resume();
    expect(openedCount, 1);
  });

  test('the copy is wiped when someone else signs in', () async {
    final cache = CalendarCache(box);
    await cache.openFor('alex@example.com');
    await startApp();

    await cache.openFor('alex@example.com');
    expect(await cache.readState(), isNotNull);

    await cache.openFor('sam@example.com');
    expect(await cache.readState(), isNull);
    expect(box.files.keys, ['owner']);
  });

  group('the live connection', () {
    late StreamController<String> lines;
    late List<String?> openedFrom;
    late int changeCount;
    late LiveConnection live;

    setUp(() {
      openedFrom = [];
      changeCount = 0;
      live = LiveConnection(
        open: (lastId) async {
          openedFrom.add(lastId);
          final controller = lines = StreamController();
          return HomeStream(200, controller.stream, () => unawaited(controller.close()));
        },
        onOpen: () {},
        onChange: () => changeCount++,
      );
      addTearDown(live.stop);
    });

    test('tells of each change, and goes on after a break', () async {
      live.start('4');
      await pumpEventQueue();
      for (final line in [': still here', '', 'id: 5', 'event: changed', 'data: {}', '']) {
        lines.add(line);
      }
      await pumpEventQueue();
      expect(changeCount, 1);

      await lines.close();
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(openedFrom, ['4', '5']);
    });

    test('says nothing after it was stopped', () async {
      live.start(null);
      await pumpEventQueue();
      final oldLines = lines;
      live.stop();
      await pumpEventQueue();

      expect(oldLines.isClosed, isTrue);
      expect(openedFrom, hasLength(1));
    });
  });

  test('an answer that stays open comes in lines', () async {
    final bytes = Stream.fromIterable(['id: 5\nda'.codeUnits, 'ta: {}\n\n'.codeUnits]);
    final stream = makeHomeStream(200, bytes, onClose: () {});

    expect(await stream.lines.toList(), ['id: 5', 'data: {}', '']);
  });
}
