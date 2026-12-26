import 'package:flutter_test/flutter_test.dart';
import 'package:kevin_shared_login/kevin_shared_login.dart';
import 'package:kevincalendar/data/calendar_cache.dart';
import 'package:kevincalendar/data/home_http.dart';
import 'package:kevincalendar/data/sealed_box.dart';
import 'package:kevincalendar/data/secret_store.dart';
import 'package:kevincalendar/platform/home.dart';

import '../data/other_apps.dart';
import '../data/scripted_http.dart';

const _serverList = '{"calendar": "https://calendar.example.com"}';
const _user = '{"email": "Alex@example.com"}';
const _me = '{"user": {"id": "alex", "name": "Alex"}, "household": []}';

void main() {
  late ScriptedHttp http;
  late MemorySealedBox box;
  late FakeOtherApps otherApps;
  late Home home;

  setUp(() {
    http = ScriptedHttp();
    box = MemorySealedBox();
    otherApps = FakeOtherApps();
    home = Home(
      http: http,
      store: MemorySecretStore(),
      cache: CalendarCache(box),
      sharedLogin: otherApps,
    );
  });

  Future<void> signIn() async {
    http.answer(200, _serverList);
    http.answer(200, '{"token": "own-token"}', cookies: {'refreshToken': 'first-key'});
    await home.signIn('kevin.example.com', 'alex@example.com', 'secret');
  }

  group('borrowing', () {
    setUp(() => otherApps.answer = BorrowAnswer.lent(lentLogin()));

    test('uses the login of another app', () async {
      http.answer(200, _serverList);
      http.answer(200, _user);
      http.answer(200, _me);

      expect(await home.borrowLogin(), BorrowResult.borrowed);

      expect(await home.hasLogin(), isTrue);
      expect(http.sentPaths, ['/.well-known/kevin', '/api/user', '/v1/me']);
      expect(http.sent.last.headers['Authorization'], 'Bearer lent-token');
    });

    test('keeps the copy of the same person, and empties that of another', () async {
      for (final (owner, isKept) in [('alex@example.com', true), ('sam@example.com', false)]) {
        await box.write('owner', owner);
        await box.write('state', 'the copy');
        http.answer(200, _serverList);
        http.answer(200, _user);
        http.answer(200, _me);

        await home.borrowLogin();

        expect(await box.read('state'), isKept ? 'the copy' : null);
      }
    });

    test('asks for a new token when the lent one has expired', () async {
      http.answer(200, _serverList);
      http.answer(401, '');
      http.answer(200, _user);
      http.answer(200, _me);

      expect(await home.borrowLogin(), BorrowResult.borrowed);
      expect(otherApps.refusedTokens, [null, 'lent-token']);
    });

    test('says so when the calendar does not let the person in', () async {
      http.answer(200, _serverList);
      http.answer(200, _user);
      http.answer(401, '{}');
      http.answer(401, '{}');

      expect(await home.borrowLogin(), BorrowResult.notAllowed);
      expect(await home.hasLogin(), isFalse);
    });

    test('says so away from home', () async {
      http.fail(const NotHome());
      expect(await home.borrowLogin(), BorrowResult.notHome);

      otherApps.answer = const BorrowAnswer.notHome();
      expect(await home.borrowLogin(), BorrowResult.notHome);
    });

    test('a borrowed login is not lent on', () async {
      http.answer(200, _serverList);
      http.answer(200, _user);
      http.answer(200, _me);
      await home.borrowLogin();

      expect((await home.lendLogin(null)).status, BorrowStatus.signedOut);
    });
  });

  group('lending', () {
    test('lends nothing when signed out', () async {
      expect((await home.lendLogin(null)).status, BorrowStatus.signedOut);
    });

    test('lends the own login, always with the same id', () async {
      await signIn();

      final lent = (await home.lendLogin(null)).login!;
      final lentAgain = (await home.lendLogin(null)).login!;

      expect(lent.accessToken, 'own-token');
      expect(lent.kevinAddress, 'https://kevin.example.com');
      expect(lent.pictureKey, 'first-key');
      expect(lentAgain.loginId, lent.loginId);
    });

    test('renews only for a token that is still the current one', () async {
      await signIn();
      http.answer(200, '{"token": "new-token"}', cookies: {'refreshToken': 'second-key'});

      final afterRefusal = await home.lendLogin('own-token');
      final afterOldRefusal = await home.lendLogin('own-token');

      expect(afterRefusal.login!.accessToken, 'new-token');
      expect(afterRefusal.login!.pictureKey, 'second-key');
      expect(afterOldRefusal.login!.accessToken, 'new-token');
      expect(http.sentPaths.where((path) => path == '/api/auth/refresh'), hasLength(1));
    });

    test('a new sign-in has a new id', () async {
      await signIn();
      final firstId = (await home.lendLogin(null)).login!.loginId;
      await signIn();

      expect((await home.lendLogin(null)).login!.loginId, isNot(firstId));
    });
  });
}
