// Kevin's login, the same account as Kevin's chat (LibreChat).
//
// The password goes to the server once and is never kept. What is kept is
// LibreChat's renewal key (the refreshToken cookie): sealed in the Keystore on
// Android, and as an httpOnly cookie in the browser.
import 'dart:convert';
import 'dart:math';

import 'calendar_api.dart';
import 'home_http.dart';
import 'login.dart';
import 'secret_store.dart';

/// Why sign-in did not work, in words to show.
class SignInFailed implements Exception {
  const SignInFailed(this.message);
  final String message;
}

class KevinLogin implements Login {
  KevinLogin({
    required this.http,
    required this.authBase,
    required this.store,
    this.now = DateTime.now,
  });

  final HomeHttp http;

  /// Where /api/auth/ lives: Kevin's own address on Android, and /kevin on the
  /// calendar's host on the web.
  final String authBase;
  final SecretStore store;

  /// The time. Tests move it.
  final DateTime Function() now;

  static const _renewalCookieKey = 'kevin.refresh';
  static const _loginIdKey = 'kevin.login_id';

  /// Another Kevin app that signs out this one waits 20 seconds at most.
  static const _longestGoodbye = Duration(seconds: 10);

  String? _token;

  /// When [_token] came. It lasts 15 minutes by default.
  DateTime _tokenTime = DateTime.fromMillisecondsSinceEpoch(0);

  /// Two apps that ask at the same time have to get the same id.
  Future<String>? _findingId;

  Future<String>? _renewal;

  Uri _authUrl(String call) => Uri.parse('$authBase/api/auth/$call');

  @override
  Future<bool> hasLogin() async => await renewalKey() != null;

  /// LibreChat's renewal key, or null when signed out.
  Future<String?> renewalKey() => store.read(_renewalCookieKey);

  /// A random name for this sign-in. The apps that borrow it see from a new one
  /// that somebody signed in again.
  Future<String> loginId() => _findingId ??= _findOrMakeId().whenComplete(() => _findingId = null);

  Future<String> _findOrMakeId() async {
    final keptId = await store.read(_loginIdKey);
    if (keptId != null) return keptId;
    final random = Random.secure();
    final bytes = [for (var i = 0; i < 16; i++) random.nextInt(256)];
    final newId = base64Url.encode(bytes);
    await store.write(_loginIdKey, newId);
    return newId;
  }

  /// Signs in. Throws [SignInFailed] or [NotHome].
  Future<void> signIn(String email, String password) async {
    final response = await http.send(
      'POST',
      _authUrl('login'),
      headers: const {'Accept': 'application/json'},
      body: jsonEncode({'email': email.trim(), 'password': password}),
    );
    final answer = _readJsonMap(response.body);
    if (response.status == 429) throw const SignInFailed('Too many tries. Wait five minutes.');
    if (response.status >= 500) throw const SignInFailed('Kevin is busy. Try again in a minute.');
    if (answer['twoFAPending'] == true) {
      throw const SignInFailed("This account asks for a second code. This app can't do that yet.");
    }
    if (const {400, 401, 404, 422}.contains(response.status)) {
      throw const SignInFailed('Wrong email or password.');
    }
    final token = answer['token'];
    if (response.status != 200 || token is! String) {
      throw SignInFailed('Sign-in did not work (code ${response.status}).');
    }
    _token = token;
    _tokenTime = now();
    await store.write(_loginIdKey, null);
    await _keepRenewalCookie(response);
  }

  @override
  Future<String> token() async => _token ?? await renew();

  /// Gets a new token with the renewal key. Calls at the same time share one
  /// renewal, because the server accepts each renewal key only once.
  @override
  Future<String> renew() {
    return _renewal ??= _renewOnce().whenComplete(() => _renewal = null);
  }

  Future<String> _renewOnce() async {
    final keyBefore = await renewalKey();
    if (!http.platformCookies && keyBefore == null) throw const SignInAgain();
    final response = await http.send(
      'POST',
      _authUrl('refresh'),
      headers: {'Accept': 'application/json', ...await _cookieHeader()},
    );
    // The person signed out meanwhile. Keeping the new key would undo that.
    if (await renewalKey() != keyBefore) throw const SignInAgain();
    final token = _readJsonMap(response.body)['token'];
    if (response.status == 200 && token is String) {
      _token = token;
      _tokenTime = now();
      await _keepRenewalCookie(response);
      return token;
    }
    // Only a clear "no" ends the login. A server that is starting or busy is
    // no reason to sign the person out.
    if (const {200, 401, 403}.contains(response.status)) {
      await forget();
      throw const SignInAgain();
    }
    throw const NotHome();
  }

  @override
  void dropToken(String refusedToken) {
    if (_token == refusedToken) _token = null;
  }

  /// Another app was refused [refusedToken], which it got earlier. This app's
  /// token can have expired since then too, so only a new one is kept.
  void dropOldToken(String refusedToken) {
    final age = now().difference(_tokenTime);
    if (_token == refusedToken || age > const Duration(minutes: 1)) _token = null;
  }

  /// Signs out here and at the server. Works away from home too.
  @override
  Future<void> signOut() async {
    try {
      await _signOutAtServer().timeout(_longestGoodbye);
    } on Exception {
      // The server can't be told now. The login is still forgotten here.
    }
    await forget();
  }

  Future<void> _signOutAtServer() async {
    final currentToken = await token();
    await http.send(
      'POST',
      _authUrl('logout'),
      headers: {'Authorization': 'Bearer $currentToken', ...await _cookieHeader()},
    );
  }

  @override
  Future<void> forget() async {
    _token = null;
    await store.write(_loginIdKey, null);
    await store.write(_renewalCookieKey, null);
  }

  Future<void> _keepRenewalCookie(HomeResponse response) async {
    final newKey = response.cookies['refreshToken'];
    if (newKey != null) await store.write(_renewalCookieKey, newKey);
  }

  Future<Map<String, String>> _cookieHeader() async {
    final key = await renewalKey();
    if (key == null) return const {};
    return {'Cookie': 'refreshToken=$key'};
  }

  /// The body as a JSON object, or an empty one for anything else, such as a
  /// proxy's error page.
  Map<String, Object?> _readJsonMap(String body) {
    try {
      final json = jsonDecode(body);
      return json is Map<String, Object?> ? json : const {};
    } on FormatException {
      return const {};
    }
  }
}
