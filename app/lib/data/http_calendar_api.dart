// The real CalendarApi: HTTPS to the calendar service with Kevin's login.
import 'dart:convert';

import 'calendar_api.dart';
import 'days.dart';
import 'home_http.dart';
import 'kevin_login.dart';
import 'live_connection.dart';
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
  Future<Settings> changeSettings(Map<String, Object?> changes) =>
      _call('PUT', '/v1/settings', Settings.fromJson, body: changes);

  @override
  Future<Changes> sync(String? cursor, DateTime firstDay, DateTime dayAfter) {
    final days = 'from=${writeDay(firstDay)}&to=${writeDay(dayAfter)}';
    final since = cursor == null ? '' : '&cursor=$cursor';
    return _call('GET', '/v1/sync?$days$since', Changes.fromJson);
  }

  @override
  OpenLive get openLive => _openLive;

  Future<HomeStream> _openLive(String? lastId) async {
    var token = await login.token();
    var stream = await _stream(token, lastId);
    if (stream.status == 401) {
      stream.close();
      login.dropToken(token);
      token = await login.renew();
      stream = await _stream(token, lastId);
    }
    if (stream.status == 200) return stream;
    stream.close();
    throw const NotHome();
  }

  Future<HomeStream> _stream(String token, String? lastId) => http.stream(
    Uri.parse('$base/v1/live'),
    headers: {'Authorization': 'Bearer $token', 'Last-Event-ID': ?lastId},
  );

  @override
  Future<Calendar> createCalendar(Map<String, Object?> fields) =>
      _call('POST', '/v1/calendars', Calendar.fromJson, body: fields);

  @override
  Future<Calendar> changeCalendar(String calendarId, Map<String, Object?> changes) =>
      _call('PATCH', '/v1/calendars/$calendarId', Calendar.fromJson, body: changes);

  @override
  Future<void> deleteCalendar(String calendarId) =>
      _call('DELETE', '/v1/calendars/$calendarId', (_) {});

  @override
  Future<Calendar> changeMyCalendar(String calendarId, Map<String, Object?> changes) =>
      _call('PUT', '/v1/calendars/$calendarId/mine', Calendar.fromJson, body: changes);

  @override
  Future<List<Instance>> instances(DateTime firstDay, DateTime dayAfter) => _call(
    'GET',
    '/v1/instances?from=${writeDay(firstDay)}&to=${writeDay(dayAfter)}',
    (answer) => readList(answer['instances'], Instance.fromJson),
  );

  @override
  Future<Event> event(String eventId) => _call('GET', '/v1/events/$eventId', Event.fromJson);

  @override
  Future<Event> createEvent(Event event, {required String key}) =>
      _call('POST', '/v1/events', Event.fromJson, body: event.toJson(), key: key);

  @override
  Future<Event> changeEvent(
    String eventId,
    int baseRevision,
    Map<String, Object?> changes, {
    EventScope? scope,
    required String key,
  }) => _call(
    'PATCH',
    '/v1/events/$eventId${_scope(scope)}',
    Event.fromJson,
    body: {...changes, 'base_revision': baseRevision},
    key: key,
  );

  @override
  Future<void> deleteEvent(String eventId, {EventScope? scope, required String key}) =>
      _call('DELETE', '/v1/events/$eventId${_scope(scope)}', (_) {}, key: key);

  @override
  Future<Event> restoreEvent(String eventId, {String? recurrenceId, required String key}) {
    final path = '/v1/events/$eventId/restore${_occurrence(recurrenceId)}';
    return _call('POST', path, Event.fromJson, key: key);
  }

  /// The query that names an occurrence, or nothing.
  String _occurrence(String? recurrenceId) => recurrenceId == null ? '' : '?at=$recurrenceId';

  String _scope(EventScope? scope) =>
      scope == null ? '' : '?scope=${scope.covers.apiName}&at=${scope.recurrenceId}';

  @override
  Future<SearchResults> search(
    String words, {
    String? calendarId,
    DateTime? firstDay,
    DateTime? dayAfter,
  }) {
    final query = Uri(
      queryParameters: {
        'q': words,
        'calendar': ?calendarId,
        if (firstDay != null) 'from': writeDay(firstDay),
        if (dayAfter != null) 'to': writeDay(dayAfter),
      },
    ).query;
    return _call('GET', '/v1/search?$query', SearchResults.fromJson);
  }

  @override
  Future<List<Zone>> zones(DateTime day) => _call(
    'GET',
    '/v1/zones?day=${writeDay(day)}',
    (answer) => readList(answer['zones'], Zone.fromJson),
  );

  @override
  Future<List<ZoneOffset>> zoneOffsets(String timeZone, DateTime firstDay, DateTime dayAfter) {
    final zone = Uri.encodeQueryComponent(timeZone);
    final days = 'from=${writeDay(firstDay)}&to=${writeDay(dayAfter)}';
    return _call(
      'GET',
      '/v1/zone-offsets?zone=$zone&$days',
      (answer) => readList(answer['offsets'], ZoneOffset.fromJson),
    );
  }

  /// Makes one call and reads its JSON answer with [read]. A refused token is
  /// renewed once, and the call is made again.
  Future<T> _call<T>(
    String method,
    String path,
    T Function(Map<String, Object?>) read, {
    Object? body,
    String? key,
  }) async {
    var token = await login.token();
    var response = await _send(method, path, token, body, key);
    if (response.status == 401) {
      login.dropToken(token);
      token = await login.renew();
      response = await _send(method, path, token, body, key);
    }
    if (response.status == 401) {
      // LibreChat renews this login, but the calendar doesn't let it in.
      await login.forget();
      throw const SignInAgain();
    }
    final answer = _readAnswer(response);
    const notReadable = CalendarRefused(
      "This app and the calendar server don't fit together. Update both.",
    );
    try {
      if (response.status == 409) throw _readConflict(answer);
      return read(answer);
    } on TypeError {
      // A field is missing or of another type, in a much older or newer server.
      throw notReadable;
    } on FormatException {
      // The same for a day or a time.
      throw notReadable;
    }
  }

  EventConflict _readConflict(Map<String, Object?> answer) => EventConflict(
    answer['error'] as String,
    event: Event.fromJson(answer['event'] as Map<String, Object?>),
    isDeleted: answer['code'] == 'deleted_elsewhere',
  );

  Future<HomeResponse> _send(String method, String path, String token, Object? body, String? key) {
    return http.send(
      method,
      Uri.parse('$base$path'),
      headers: {
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
        'Idempotency-Key': ?key,
      },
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
    final isRefused = response.status >= 400 && response.status != 409;
    if (isRefused) {
      throw CalendarRefused(
        answer['error'] as String? ?? "That didn't work. Try again.",
        isTemporary: response.status >= 500,
      );
    }
    return answer;
  }
}
