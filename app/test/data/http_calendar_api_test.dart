import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_api.dart';
import 'package:kevincalendar/data/calendar_file.dart';
import 'package:kevincalendar/data/home_http.dart';
import 'package:kevincalendar/data/http_calendar_api.dart';
import 'package:kevincalendar/data/kevin_login.dart';
import 'package:kevincalendar/data/models.dart';
import 'package:kevincalendar/data/secret_store.dart';

import 'scripted_http.dart';

const _connectionJson = '{"tls_group": "X25519MLKEM768", "post_quantum": true, "via": "vpn"}';

void main() {
  late ScriptedHttp http;
  late KevinLogin login;
  late HttpCalendarApi api;

  setUp(() async {
    http = ScriptedHttp();
    login = KevinLogin(
      http: http,
      authBase: 'https://kevin.example.com',
      store: MemorySecretStore(),
    );
    api = HttpCalendarApi(base: 'https://calendar.example.com', http: http, login: login);
    http.answer(200, '{"token": "first-token"}', cookies: {'refreshToken': 'key'});
    await login.signIn('alex@example.com', 'secret');
  });

  test('a call sends the login', () async {
    http.answer(200, _connectionJson);

    final connection = await api.connection();

    expect(connection.viaVpn, isTrue);
    expect(http.sent.last.url.toString(), 'https://calendar.example.com/v1/connection');
    expect(http.sent.last.headers['Authorization'], 'Bearer first-token');
  });

  test('an expired token is renewed once and the call is made again', () async {
    http.answer(401, '{}');
    http.answer(200, '{"token": "second-token"}');
    http.answer(200, _connectionJson);

    await api.connection();

    expect(http.sent.last.headers['Authorization'], 'Bearer second-token');
  });

  test('a person the calendar does not let in goes back to sign-in', () async {
    http.answer(401, '{}');
    http.answer(200, '{"token": "second-token"}');
    http.answer(401, '{}');

    await expectLater(api.connection(), throwsA(isA<SignInAgain>()));
    expect(await login.hasLogin(), isFalse);
  });

  test('a refusal carries the words of the server', () async {
    http.answer(400, '{"error": "That time zone is not known.", "code": "bad_request"}');

    await expectLater(
      api.changeSettings({'time_zone': 'Mars'}),
      throwsA(
        isA<CalendarRefused>().having(
          (it) => it.message,
          'message',
          'That time zone is not known.',
        ),
      ),
    );
  });

  test('a task is added, finished and opened again', () async {
    final day = DateTime.utc(2027, 1, 4);
    http.answer(201, '{"id": "t1", "title": "Milk", "date": "2027-01-04", "time": "18:00"}');
    final task = await api.addTask('Milk', day, time: '18:00', key: 'key-1');
    expect((task.title, task.day, task.time), ('Milk', day, '18:00'));

    http.answer(200, '{"finished_id": "copy"}');
    expect(await api.finishTask('t1', day, key: 'key-2'), 'copy');
    expect(http.sent.last.url.path, '/v1/tasks/t1/finish');
    expect(http.sent.last.headers['Idempotency-Key'], 'key-2');

    http.answer(200, '{"ok": true}');
    await api.reopenTask('copy', key: 'key-3');
    expect(http.sent.last.url.path, '/v1/tasks/copy/reopen');
  });

  test('a change carries its key, also after a renewed login', () async {
    http.answer(401, '{}');
    http.answer(200, '{"token": "second-token"}');
    http.answer(200, '{}');

    await api.deleteEvent('walk', key: 'key-1');

    expect(http.sent.first.headers, isNot(contains('Idempotency-Key')));
    expect(http.sent.last.headers['Idempotency-Key'], 'key-1');
  });

  test('a server that is ill may take the change later', () async {
    http.answer(500, '{"error": "Something went wrong.", "code": "internal"}');

    await expectLater(
      api.deleteEvent('walk', key: 'key-1'),
      throwsA(isA<CalendarRefused>().having((it) => it.isTemporary, 'isTemporary', isTrue)),
    );
  });

  test("a proxy's error page counts as not home", () async {
    http.answer(502, '<html>');

    await expectLater(api.connection(), throwsA(isA<NotHome>()));
  });

  test('an answer with a missing field is an error to show', () async {
    http.answer(200, '{"tls_group": "X25519MLKEM768"}');

    await expectLater(api.connection(), throwsA(isA<CalendarRefused>()));
  });

  test('a file goes home in base64, with where its calendars go', () async {
    http.answer(
      200,
      '{"done": 5, "total": 9, "added": 5, "updated": 0, "unchanged": 0, "skipped": 0, "notes": []}',
    );

    final file = CalendarFile('work.ics', utf8.encode('BEGIN'));
    final report = await api.importFile(file, {1: 'c_work'}, startAt: 2);

    expect(report.isFinished, isFalse);
    expect(jsonDecode(http.sent.last.body!), {
      'file': 'QkVHSU4=',
      'file_name': 'work.ics',
      'targets': [
        {'index': 1, 'calendar_id': 'c_work'},
      ],
      'start_at': 2,
    });
  });

  test('a code of Google goes home for a token', () async {
    http.answer(200, '{"access_token": "lent"}');

    expect(await api.googleAccessToken('code'), 'lent');

    expect(http.sent.last.url.path, '/v1/google/access');
    expect(jsonDecode(http.sent.last.body!), {'code': 'code'});
  });

  test('Google gets its token in the body, and can want a new one', () async {
    http.answer(400, '{"error": "Google asks you to sign in again.", "code": "google_sign_in"}');

    await expectLater(
      api.importGoogleCalendar('lent', 'family@google', 'c_home', startAtEvent: 'b'),
      throwsA(isA<GoogleSignInNeeded>()),
    );
    expect(http.sent.last.url.path, '/v1/google/import');
    expect(jsonDecode(http.sent.last.body!), {
      'access_token': 'lent',
      'google_calendar_id': 'family@google',
      'calendar_id': 'c_home',
      'start_at_event': 'b',
    });
    expect(await login.hasLogin(), isTrue);
  });

  test('Kevin gets the words and the zone, and says when he is busy', () async {
    http.answer(503, '{"error": "Kevin is busy. Try again in a moment.", "code": "kevin_busy"}');

    await expectLater(
      api.askKevin('Sum up my day', 'Europe/Paris'),
      throwsA(
        isA<CalendarRefused>().having((refusal) => refusal.message, 'message', contains('busy')),
      ),
    );
    expect(http.sent.last.url.path, '/v1/kevin/ask');
    expect(jsonDecode(http.sent.last.body!), {'question': 'Sum up my day', 'zone': 'Europe/Paris'});
    expect(await login.hasLogin(), isTrue);
  });

  test("the switch for Kevin's memory goes home", () async {
    http.answer(200, '{"available": true, "on": true}');

    final memory = await api.changeKevinMemory(true);

    expect(memory.isOn, isTrue);
    expect((http.sent.last.method, http.sent.last.url.path), ('PUT', '/v1/kevin/memory'));
    expect(jsonDecode(http.sent.last.body!), {'on': true});
  });

  test('an exported file is not read as JSON', () async {
    http.answer(200, 'BEGIN:VCALENDAR');

    const calendar = Calendar(id: 'c_work', name: 'Work', colour: 'teal');
    final file = await api.exportCalendar(calendar);

    expect(http.sent.last.url.path, '/v1/calendars/c_work/export.ics');
    expect((file.name, utf8.decode(file.bytes)), ('Work.ics', 'BEGIN:VCALENDAR'));
  });

  test('an export that home refuses says why', () async {
    http.answer(404, '{"error": "not found"}');

    await expectLater(api.exportAll(), throwsA(isA<CalendarRefused>()));
  });
}
