import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_api.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/data/calendar_file.dart';
import 'package:kevincalendar/data/google_calendar.dart';
import 'package:kevincalendar/data/google_import.dart';
import 'package:kevincalendar/platform/google_access.dart';

import 'recording_api.dart';

/// Lends its codes one after the other, and then says no.
class _FakeAccess implements GoogleAccess {
  final codes = ['first', 'second'];

  /// The client and whether the person had to be asked, each time.
  final asked = <(String, bool)>[];

  @override
  bool get isOffered => true;

  @override
  Future<String?> askForCode(String clientId, {bool alwaysAsks = false}) async {
    asked.add((clientId, alwaysAsks));
    return codes.isEmpty ? null : codes.removeAt(0);
  }
}

/// Has three calendars at Google. The first one takes two calls.
class _GoogleApi extends RecordingApi {
  String? refusedCode, refusedToken;

  /// Where each calendar went, and where each call started.
  final imported = <(String, String, String?)>[];
  final knownTargets = <String, String>{};

  void _checkToken(String token) {
    if (token == refusedToken) throw const GoogleSignInNeeded('Sign in again.');
  }

  @override
  Future<String> googleAccessToken(String code) async {
    if (code == refusedCode) throw const GoogleSignInNeeded('Sign in again.');
    return 'token for $code';
  }

  @override
  Future<List<GoogleCalendar>> googleCalendars(String accessToken) async {
    _checkToken(accessToken);
    return [
      for (final name in ['Office', 'Family', 'Family'])
        GoogleCalendar(
          googleCalendarId: name,
          name: name,
          colour: 'plum',
          calendarId: knownTargets[name],
        ),
    ];
  }

  @override
  Future<GoogleImportStep> importGoogleCalendar(
    String accessToken,
    String googleCalendarId,
    String calendarId, {
    String? startAtEvent,
  }) async {
    _checkToken(accessToken);
    imported.add((googleCalendarId, calendarId, startAtEvent));
    if (googleCalendarId == 'Office' && startAtEvent == null) {
      return const GoogleImportStep(ImportReport(done: 1, total: 2, added: 1), nextEvent: 'b');
    }
    return const GoogleImportStep(ImportReport(done: 2, total: 2, added: 1));
  }
}

void main() {
  late _GoogleApi api;
  late _FakeAccess access;
  late CalendarData data;
  late GoogleImport import;

  setUp(() async {
    api = _GoogleApi()..googleClientId = 'client';
    access = _FakeAccess();
    data = CalendarData(api, onSignInNeeded: () {}, now: christmasNoon);
    await data.start();
    // Home says who it is at Google a moment later.
    await pumpEventQueue();
    import = GoogleImport(data, access, pickColour: (_) => 'olive');
  });

  tearDown(() {
    import.dispose();
    data.dispose();
  });

  List<String> idsNamed(String name) => [
    for (final calendar in data.calendars)
      if (calendar.name == name) calendar.id,
  ];

  test('every calendar comes in without a question', () async {
    final oldFamilyId = idsNamed('Family').single;

    expect(await import.run(), isTrue);

    final officeId = idsNamed('Office').single;
    final newFamilyId = idsNamed('Family').firstWhere((id) => id != oldFamilyId);
    expect(api.imported, [
      ('Office', officeId, null),
      ('Office', officeId, 'b'),
      ('Family', oldFamilyId, null),
      // Two calendars at Google never end up in one here.
      ('Family', newFamilyId, null),
    ]);
    expect(import.report!.added, 4);
    expect(import.report!.isFinished, isTrue);
  });

  test('a calendar goes where it went before, whatever its name is now', () async {
    final choirId = (await data.createCalendar('Choir', 'teal')).id;
    api.knownTargets['Office'] = choirId;

    await import.run();

    expect(api.imported.first, ('Office', choirId, null));
    expect(idsNamed('Office'), isEmpty);
  });

  test('a token that Google refuses is replaced once', () async {
    api.refusedToken = 'token for first';

    expect(await import.run(), isTrue);

    expect(access.asked, [('client', false), ('client', false)]);
    expect(import.report, isNotNull);
  });

  test('a code that was used before is replaced by asking the person', () async {
    api.refusedCode = 'first';

    expect(await import.run(), isTrue);

    expect(access.asked, [('client', false), ('client', true)]);
    expect(import.report, isNotNull);
  });

  test('someone who says no at Google gets nothing', () async {
    access.codes.clear();

    expect(await import.run(), isFalse);

    expect(api.imported, isEmpty);
    expect(import.report, isNull);
  });
}
