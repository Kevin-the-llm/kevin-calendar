// The real CalendarApi: HTTPS to the calendar service with Kevin's login.
import 'dart:convert';

import 'calendar_api.dart';
import 'home_http.dart';
import 'kevin_login.dart';
import 'models.dart';

class HttpCalendarApi implements CalendarApi {
  HttpCalendarApi({required this.base, required this.http, required this.login});

  /// Like "https://calendar.example.com", with no slash at the end.
  final String base;
  final HomeHttp http;
  final KevinLogin login;

  @override
  Future<Me> me() => _call('GET', '/v1/me', Me.fromJson);

  @override
  Future<Connection> connection() => _call('GET', '/v1/connection', Connection.fromJson);

  @override
  Future<Settings> settings() => _call('GET', '/v1/settings', Settings.fromJson);

  @override
  Future<Settings> changeSettings(Map<String, Object?> changes) =>
      _call('PUT', '/v1/settings', Settings.fromJson, body: changes);

  /// Makes one call and reads its JSON answer with [read]. A refused token is
  /// renewed once, and the call is made again.
  Future<T> _call<T>(
    String method,
    String path,
    T Function(Map<String, Object?>) read, {
    Object? body,
  }) async {
    var token = await login.token();
    var response = await _send(method, path, token, body);
    if (response.status == 401) {
      login.dropToken(token);
      token = await login.renew();
      response = await _send(method, path, token, body);
    }
    if (response.status == 401) {
      // LibreChat renews this login, but the calendar doesn't let it in.
      await login.forget();
      throw const SignInAgain();
    }
    final answer = _readAnswer(response);
    try {
      return read(answer);
    } on TypeError {
      // A field is missing or of another type, in a much older or newer server.
      throw const CalendarRefused(
        "This app and the calendar server don't fit together. Update both.",
      );
    }
  }

  Future<HomeResponse> _send(String method, String path, String token, Object? body) {
    return http.send(
      method,
      Uri.parse('$base$path'),
      headers: {'Authorization': 'Bearer $token', 'Accept': 'application/json'},
      body: body == null ? null : jsonEncode(body),
    );
  }

  Map<String, Object?> _readAnswer(HomeResponse response) {
    final Object? answer;
    try {
      answer = jsonDecode(response.body);
    } on FormatException {
      // Not the calendar service: a proxy's or a sign-in page's HTML.
      throw const NotHome();
    }
    if (answer is! Map<String, Object?>) throw const NotHome();
    if (response.status >= 400) {
      throw CalendarRefused(answer['error'] as String? ?? "That didn't work. Try again.");
    }
    return answer;
  }
}
