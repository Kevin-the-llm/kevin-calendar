import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_api.dart';
import 'package:kevincalendar/data/home_http.dart';
import 'package:kevincalendar/data/kevin_login.dart';
import 'package:kevincalendar/data/secret_store.dart';

import 'scripted_http.dart';

void main() {
  late ScriptedHttp http;
  late MemorySecretStore store;
  late KevinLogin login;

  setUp(() {
    http = ScriptedHttp();
    store = MemorySecretStore();
    login = KevinLogin(http: http, authBase: 'https://kevin.example.com', store: store);
  });

  Future<void> signIn() async {
    http.answer(200, '{"token": "first-token"}', cookies: {'refreshToken': 'first-key'});
    await login.signIn('alex@example.com', 'secret');
  }

  test('signing in keeps the renewal key and not the password', () async {
    await signIn();

    expect(await login.token(), 'first-token');
    expect(await store.read('kevin.refresh'), 'first-key');
  });

  test('a wrong password says so', () async {
    http.answer(401, '{}');

    await expectLater(
      login.signIn('alex@example.com', 'wrong'),
      throwsA(isA<SignInFailed>().having((it) => it.message, 'message', contains('Wrong'))),
    );
    expect(await login.hasLogin(), isFalse);
  });

  test('two renewals at the same time make one call', () async {
    await signIn();
    http.answer(200, '{"token": "second-token"}', cookies: {'refreshToken': 'second-key'});

    final tokens = await Future.wait([login.renew(), login.renew()]);

    expect(tokens, ['second-token', 'second-token']);
    expect(http.sentPaths, ['/api/auth/login', '/api/auth/refresh']);
    expect(await store.read('kevin.refresh'), 'second-key');
  });

  test('two apps that ask at the same time get the same login id', () async {
    final ids = await Future.wait([login.loginId(), login.loginId()]);

    expect(ids.first, ids.last);
    expect(await login.loginId(), ids.first);
  });

  test('a token that another app was refused also ends an old token here', () async {
    var time = DateTime(2026);
    login = KevinLogin(
      http: http,
      authBase: 'https://kevin.example.com',
      store: store,
      now: () => time,
    );
    await signIn();
    http.answer(200, '{"token": "second-token"}', cookies: {'refreshToken': 'second-key'});

    login.dropOldToken('older-token');
    expect(await login.token(), 'first-token');

    time = time.add(const Duration(minutes: 20));
    login.dropOldToken('older-token');
    expect(await login.token(), 'second-token');
  });

  test('a busy server does not sign the person out', () async {
    await signIn();
    http.answer(503, '');

    await expectLater(login.renew(), throwsA(isA<NotHome>()));
    expect(await login.hasLogin(), isTrue);
  });

  test('a refused renewal signs the person out', () async {
    await signIn();
    http.answer(401, '');

    await expectLater(login.renew(), throwsA(isA<SignInAgain>()));
    expect(await login.hasLogin(), isFalse);
  });

  test('signing out away from home still forgets the login', () async {
    await signIn();
    http.fail(const NotHome());

    await login.signOut();

    expect(await login.hasLogin(), isFalse);
  });
}
