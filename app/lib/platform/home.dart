// Everything that talks to home, made once at start: the login and the client
// for the calendar service.
//
// Android: the person types Kevin's address, and Kevin's server lists where
// the calendar service is. Web: the page comes from the calendar's own host.
import 'package:flutter/foundation.dart';

import '../data/addresses.dart';
import '../data/calendar_api.dart';
import '../data/calendar_cache.dart';
import '../data/home_http.dart';
import '../data/http_calendar_api.dart';
import '../data/kevin_login.dart';
import '../data/secret_store.dart';
import '../data/server_cas.dart';
import 'channel.dart';
import 'server_ca.dart';
import 'vault.dart';

class Home {
  Home({required this.http, required this.store, this.cache, this.cas = const ServerCas()});

  /// Made again when the person changes which CAs to trust.
  HomeHttp http;
  final SecretStore store;

  /// The phone's own copy of the calendar. Null where nothing is kept.
  final CalendarCache? cache;

  /// What the connection to home trusts.
  ServerCas cas;

  KevinLogin? _login;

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
      home.connect(authBase: '$origin/kevin', calendarAddress: origin);
      return home;
    }
    final cas = onAndroid ? await readPhoneCas() : const ServerCas();
    final home = Home(
      http: HomeHttp.create(),
      store: onAndroid ? const VaultSecretStore() : MemorySecretStore(),
      cache: onAndroid ? CalendarCache(const AndroidSealedBox()) : null,
    );
    home._trust(cas);
    final kevinAddress = await home.store.read(_kevinAddressKey);
    final calendarAddress = await home.store.read(_calendarAddressKey);
    if (kevinAddress != null && calendarAddress != null) {
      home.connect(authBase: kevinAddress, calendarAddress: calendarAddress);
    }
    return home;
  }

  void connect({required String authBase, required String calendarAddress}) {
    final login = KevinLogin(http: http, authBase: authBase, store: store);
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
    if (!http.platformCookies) await _findCalendar(typedAddress);
    await _login!.signIn(email, password);
    await cache?.openFor(email.trim().toLowerCase());
  }

  /// Asks Kevin's server where the calendar is, and connects to it.
  Future<void> _findCalendar(String typedAddress) async {
    final kevinAddress = cleanKevinAddress(typedAddress);
    if (!isSafeServerAddress(kevinAddress)) throw const FormatException('Not a server address');
    final response = await http.send('GET', Uri.parse('$kevinAddress$serverListPath'));
    final calendarAddress = response.status == 200 ? listedCalendarAddress(response.body) : null;
    if (calendarAddress == null) {
      throw const SignInFailed('This Kevin server lists no calendar service.');
    }
    connect(authBase: kevinAddress, calendarAddress: calendarAddress);
    await store.write(_kevinAddressKey, kevinAddress);
    await store.write(_calendarAddressKey, calendarAddress);
  }

  /// Signs out, and wipes what the phone kept.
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
