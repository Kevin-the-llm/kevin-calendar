// Everything that talks to home, made once at start: the login and the client
// for the calendar service.
//
// Android: the person types Kevin's address, and Kevin's server lists where
// the calendar service is. Web: the page comes from the calendar's own host.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:kevin_shared_login/kevin_shared_login.dart';

import '../data/addresses.dart';
import '../data/borrowed_login.dart';
import '../data/calendar_api.dart';
import '../data/calendar_cache.dart';
import '../data/home_http.dart';
import '../data/http_calendar_api.dart';
import '../data/kevin_login.dart';
import '../data/login.dart';
import '../data/secret_store.dart';
import '../data/server_cas.dart';
import 'channel.dart';
import 'server_ca.dart';
import 'vault.dart';

/// What came of asking the other Kevin apps for a login.
enum BorrowResult {
  borrowed,

  /// No other app has a login to lend.
  nothing,

  /// Another app has one, but home can't be reached to use it.
  notHome,

  /// The calendar service doesn't let that person in.
  notAllowed,
}

class Home {
  Home({
    required this.http,
    required this.store,
    this.cache,
    this.cas = const ServerCas(),
    this.sharedLogin,
  });

  /// Made again when the person changes which CAs to trust.
  HomeHttp http;
  final SecretStore store;

  /// The phone's own copy of the calendar. Null where nothing is kept.
  final CalendarCache? cache;

  /// What the connection to home trusts.
  ServerCas cas;

  /// The line to the other Kevin apps on the phone. Null on the web.
  final SharedLogin? sharedLogin;

  Login? _login;

  /// Null on the phone until the person has signed in once.
  CalendarApi? api;

  static const _kevinAddressKey = 'kevin.address';
  static const _calendarAddressKey = 'calendar.address';

  /// Makes the connection for this device, with the addresses from the last
  /// sign-in.
  static Future<Home> start() async {
    if (kIsWeb) {
      final home = Home(http: HomeHttp.create(), store: MemorySecretStore());
      final origin = Uri.base.origin;
      home._useOwnLogin(authBase: '$origin/kevin', calendarAddress: origin);
      return home;
    }
    final cas = onAndroid ? await readPhoneCas() : const ServerCas();
    final home = Home(
      http: HomeHttp.create(),
      store: onAndroid ? const VaultSecretStore() : MemorySecretStore(),
      cache: onAndroid ? CalendarCache(const AndroidSealedBox()) : null,
      sharedLogin: onAndroid ? SharedLogin() : null,
    );
    home._trust(cas);
    final kevinAddress = await home.store.read(_kevinAddressKey);
    final calendarAddress = await home.store.read(_calendarAddressKey);
    if (kevinAddress != null && calendarAddress != null) {
      await home._useKeptLogin(kevinAddress, calendarAddress);
    }
    return home;
  }

  /// Goes on with the login from the last time: this app's own, or else the
  /// borrowed one.
  Future<void> _useKeptLogin(String kevinAddress, String calendarAddress) async {
    final ownLogin = _useOwnLogin(authBase: kevinAddress, calendarAddress: calendarAddress);
    final otherApps = sharedLogin;
    if (otherApps == null || await ownLogin.hasLogin()) return;
    final borrowedLogin = BorrowedLogin(sharedLogin: otherApps, store: store);
    if (await borrowedLogin.hasLogin()) _use(borrowedLogin, calendarAddress);
  }

  KevinLogin _useOwnLogin({required String authBase, required String calendarAddress}) {
    final login = KevinLogin(http: http, authBase: authBase, store: store);
    _use(login, calendarAddress);
    return login;
  }

  void _use(Login login, String calendarAddress) {
    _login = login;
    api = HttpCalendarApi(base: calendarAddress, http: http, login: login);
  }

  /// True when a login from before still counts. Away from home the phone
  /// keeps its login, and renews it when home is back.
  Future<bool> hasLogin() async {
    final login = _login;
    if (login == null) return false;
    if (!http.platformCookies) return login.hasLogin();
    // The browser's cookie can't be read, so one renewal has to tell.
    try {
      await login.renew();
      return true;
    } on Exception {
      return false;
    }
  }

  /// Signs in. [typedAddress] is not used on the web. Throws [SignInFailed],
  /// [NotHome], or a FormatException for a bad address.
  Future<void> signIn(String typedAddress, String email, String password) async {
    final ownLogin = http.platformCookies
        ? _login! as KevinLogin
        : await _connectOwnLogin(cleanKevinAddress(typedAddress));
    await ownLogin.signIn(email, password);
    await cache?.openFor(_ownerName(email));
  }

  Future<KevinLogin> _connectOwnLogin(String kevinAddress) async {
    final calendarAddress = await _findCalendar(kevinAddress);
    await _keepAddresses(kevinAddress, calendarAddress);
    return _useOwnLogin(authBase: kevinAddress, calendarAddress: calendarAddress);
  }

  /// Asks the other Kevin apps on this phone for their login, and uses it.
  Future<BorrowResult> borrowLogin() async {
    final otherApps = sharedLogin;
    if (otherApps == null) return BorrowResult.nothing;
    final answer = await otherApps.borrow();
    if (answer.status == BorrowStatus.notHome) return BorrowResult.notHome;
    final lent = answer.login;
    if (lent == null) return BorrowResult.nothing;
    try {
      return await _useLentLogin(otherApps, lent);
    } on NotHome {
      return BorrowResult.notHome;
    } on SignInAgain {
      return BorrowResult.notAllowed;
    } on Exception {
      // Like a server without a calendar. The sign-in screen says more.
      return BorrowResult.nothing;
    }
  }

  Future<BorrowResult> _useLentLogin(SharedLogin otherApps, LentLogin lent) async {
    // The person said yes to these certificates in the other app.
    if (lent.trustsPhoneCas && !cas.usesPhoneCas) await usePhoneCas(true);
    final calendarAddress = await _findCalendar(lent.kevinAddress);
    final borrowedLogin = BorrowedLogin(sharedLogin: otherApps, store: store);
    await borrowedLogin.keep(lent);
    final String owner;
    try {
      owner = await _askWhoseLogin(borrowedLogin, lent.kevinAddress);
      // Fails here, before the app opens, when the calendar refuses the person.
      await HttpCalendarApi(base: calendarAddress, http: http, login: borrowedLogin).me();
    } on Exception {
      await borrowedLogin.forget();
      rethrow;
    }
    await _keepAddresses(lent.kevinAddress, calendarAddress);
    await cache?.openFor(owner);
    _use(borrowedLogin, calendarAddress);
    return BorrowResult.borrowed;
  }

  /// The copy of the calendar is only for this person.
  Future<String> _askWhoseLogin(BorrowedLogin login, String kevinAddress) async {
    final token = await login.token();
    var response = await _askForUser(kevinAddress, token);
    if (response.status == 401) {
      // The lender doesn't know when its token has expired.
      login.dropToken(token);
      response = await _askForUser(kevinAddress, await login.renew());
    }
    if (response.status != 200) throw const NotHome();
    final user = jsonDecode(response.body);
    if (user is! Map || user['email'] is! String) throw const NotHome();
    return _ownerName(user['email'] as String);
  }

  Future<HomeResponse> _askForUser(String kevinAddress, String token) => http.send(
    'GET',
    Uri.parse('$kevinAddress/api/user'),
    headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
  );

  String _ownerName(String email) => email.trim().toLowerCase();

  /// Lends this app's own login to another Kevin app. A borrowed one is not lent
  /// on: the app that it comes from answers for itself.
  Future<BorrowAnswer> lendLogin(String? refusedToken) async {
    final login = _login;
    if (login is! KevinLogin || !await login.hasLogin()) return const BorrowAnswer.signedOut();
    if (refusedToken != null) login.dropOldToken(refusedToken);
    try {
      return BorrowAnswer.lent(
        LentLogin(
          accessToken: await login.token(),
          kevinAddress: login.authBase,
          trustsPhoneCas: cas.usesPhoneCas,
          loginId: await login.loginId(),
          pictureKey: await login.renewalKey(),
        ),
      );
    } on SignInAgain {
      return const BorrowAnswer.signedOut();
    } on NotHome {
      return const BorrowAnswer.notHome();
    }
  }

  /// Asks Kevin's server where the calendar is.
  Future<String> _findCalendar(String kevinAddress) async {
    if (!isSafeServerAddress(kevinAddress)) throw const FormatException('Not a server address');
    final response = await http.send('GET', Uri.parse('$kevinAddress$serverListPath'));
    final calendarAddress = response.status == 200 ? listedCalendarAddress(response.body) : null;
    if (calendarAddress == null) {
      throw const SignInFailed('This Kevin server lists no calendar service.');
    }
    return calendarAddress;
  }

  Future<void> _keepAddresses(String kevinAddress, String calendarAddress) async {
    await store.write(_kevinAddressKey, kevinAddress);
    await store.write(_calendarAddressKey, calendarAddress);
  }

  /// Signs out this app, and wipes what the phone kept.
  Future<void> signOut() async {
    await cache?.clear();
    await _login?.signOut();
  }

  /// Trusts the CA certificates installed on the phone, or stops. The next
  /// sign-in connects with the new trust. Throws [PhoneCasRefused], with the
  /// switch off again, when one of them can't be used.
  Future<ServerCas> usePhoneCas(bool on) async {
    final wasTrusted = _trust(await setPhoneCas(on));
    if (!wasTrusted) {
      await setPhoneCas(false);
      throw const PhoneCasRefused();
    }
    return cas;
  }

  /// Makes a connection that trusts [newCas]. Returns false, and falls back to
  /// the public CAs, when Dart's TLS refuses one of the certificates.
  bool _trust(ServerCas newCas) {
    try {
      http = HomeHttp.create(trustedCaPem: newCas.trustedPem());
      cas = newCas;
      return true;
    } on Exception {
      http = HomeHttp.create();
      cas = const ServerCas();
      return false;
    }
  }
}
