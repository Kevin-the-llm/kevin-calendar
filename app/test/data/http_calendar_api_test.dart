import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_api.dart';
import 'package:kevincalendar/data/home_http.dart';
import 'package:kevincalendar/data/http_calendar_api.dart';
import 'package:kevincalendar/data/kevin_login.dart';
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
}
