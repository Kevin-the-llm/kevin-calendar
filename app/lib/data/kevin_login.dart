// Kevin's login, the same account as Kevin's chat (LibreChat).
//
// The password goes to the server once and is never kept. What is kept is
// LibreChat's renewal key (the refreshToken cookie): sealed in the Keystore on
// Android, and as an httpOnly cookie in the browser.
import 'dart:convert';

import 'calendar_api.dart';
import 'home_http.dart';
import 'secret_store.dart';

/// Why sign-in did not work, in words to show.
class SignInFailed implements Exception {
  const SignInFailed(this.message);
  final String message;
}

class KevinLogin {
  KevinLogin({required this.http, required this.authBase, required this.store});

  final HomeHttp http;

  /// Where /api/auth/ lives: Kevin's own address on Android, and /kevin on the
  /// calendar's host on the web.
  final String authBase;
  final SecretStore store;

  static const _renewalCookieKey = 'kevin.refresh';

  String? _token;
  Future<String>? _renewal;

  Uri _authUrl(String call) => Uri.parse('$authBase/api/auth/$call');

  /// True when a login is kept from before. It may still have expired.
  Future<bool> hasLogin() async => await store.read(_renewalCookieKey) != null;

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
    await _keepRenewalCookie(response);
  }

  /// The token to send with a call. Renews when there is none.
  Future<String> token() async => _token ?? await renew();

  /// Gets a new token with the renewal key. Calls at the same time share one
  /// renewal, because the server accepts each renewal key only once.
  Future<String> renew() {
    return _renewal ??= _renewOnce().whenComplete(() => _renewal = null);
  }

  Future<String> _renewOnce() async {
    if (!http.platformCookies && !await hasLogin()) throw const SignInAgain();
    final response = await http.send(
      'POST',
      _authUrl('refresh'),
      headers: {'Accept': 'application/json', ...await _cookieHeader()},
    );
    final token = _readJsonMap(response.body)['token'];
    if (response.status == 200 && token is String) {
      _token = token;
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

  /// Drops a token that the calendar service refused, so the next call renews.
  void dropToken(String refusedToken) {
    if (_token == refusedToken) _token = null;
  }

  /// Signs out here and at the server. Works away from home too.
  Future<void> signOut() async {
    try {
      final currentToken = await token();
      await http.send(
        'POST',
        _authUrl('logout'),
        headers: {'Authorization': 'Bearer $currentToken', ...await _cookieHeader()},
      );
    } on Exception {
      // The server can't be told now. The login is still forgotten here.
    }
    await forget();
  }

  /// Forgets the login on this device.
  Future<void> forget() async {
    _token = null;
    await store.write(_renewalCookieKey, null);
  }

  Future<void> _keepRenewalCookie(HomeResponse response) async {
    final renewalKey = response.cookies['refreshToken'];
    if (renewalKey != null) await store.write(_renewalCookieKey, renewalKey);
  }

  Future<Map<String, String>> _cookieHeader() async {
    final renewalKey = await store.read(_renewalCookieKey);
    if (renewalKey == null) return const {};
    return {'Cookie': 'refreshToken=$renewalKey'};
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
