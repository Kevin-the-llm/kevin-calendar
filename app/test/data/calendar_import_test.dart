import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/data/calendar_file.dart';
import 'package:kevincalendar/data/calendar_import.dart';
import 'package:kevincalendar/data/home_http.dart';

import 'recording_api.dart';

/// Finds three calendars, and takes two events at each call.
class _SlowApi extends RecordingApi {
  final startedAt = <int>[];
  final targets = <Map<int, String>>[];
  bool failsNext = false;

  @override
  Future<List<FoundCalendar>> lookInside(CalendarFile file) async => const [
    FoundCalendar(name: 'Office', eventCount: 3, colour: 'plum', timeZone: 'Asia/Tokyo'),
    FoundCalendar(name: 'Family', eventCount: 2),
    FoundCalendar(name: 'Old', eventCount: 40),
  ];

  @override
  Future<ImportReport> importFile(
    CalendarFile file,
    Map<int, String> calendarIds, {
    required int startAt,
  }) async {
    if (failsNext) {
      failsNext = false;
      throw const NotHome();
    }
    startedAt.add(startAt);
    targets.add(calendarIds);
    final done = startAt + 2 > 5 ? 5 : startAt + 2;
    return ImportReport(done: done, total: 5, added: done - startAt);
  }
}

void main() {
  late _SlowApi api;
  late CalendarData data;
  late CalendarImport import;

  setUp(() async {
    api = _SlowApi();
    data = CalendarData(api, onSignInNeeded: () {}, now: christmasNoon);
    await data.start();
    final file = CalendarFile('all.zip', utf8.encode('PK'));
    import = CalendarImport(data, file, pickColour: (_) => 'olive');
    await import.lookInside();
    import.choose(2, const NoTarget());
  });

  tearDown(() {
    import.dispose();
    data.dispose();
  });

  String familyId() => data.calendars.firstWhere((it) => it.name == 'Family').id;

  test('a calendar with the same name is the target, else a new one', () {
    expect(import.targets.first, const NewCalendarTarget());
    expect(import.targets[1], OldCalendarTarget(familyId()));
    expect(import.chosenCount, 5);
  });

  test('home is asked again until every event is done', () async {
    await import.run();

    expect(api.startedAt, [0, 2, 4]);
    expect(import.report!.added, 5);
    expect(import.report!.isFinished, isTrue);
    final office = data.calendars.firstWhere((it) => it.name == 'Office');
    expect(office.colour, 'plum');
    expect(api.targets.last, {0: office.id, 1: familyId()});
  });

  test('a second try after an error makes no second calendar', () async {
    api.failsNext = true;
    await expectLater(import.run(), throwsA(isA<NotHome>()));
    await import.run();

    expect(data.calendars.where((it) => it.name == 'Office'), hasLength(1));
    expect(import.report!.isFinished, isTrue);
  });
}
