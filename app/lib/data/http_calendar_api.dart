// The real CalendarApi: HTTPS to the calendar service with Kevin's login.
import 'dart:convert';

import 'app_log.dart';
import 'app_password.dart';
import 'calendar_api.dart';
import 'calendar_file.dart';
import 'days.dart';
import 'debug_report.dart';
import 'google_calendar.dart';
import 'home_http.dart';
import 'kevin.dart';
import 'live_connection.dart';
import 'login.dart';
import 'models.dart';

const _timeout = Duration(seconds: 30);

/// Home itself waits for another server, and then writes for 20 seconds.
const _subscriptionTimeout = Duration(seconds: 60);

/// Home answers an import after at most 20 seconds of work, but the file itself
/// can take a while from far away.
const _fileTimeout = Duration(minutes: 2);

/// Home gives up on Kevin after 55 seconds.
const _kevinTimeout = Duration(seconds: 65);

/// Home sends the emails one after the other.
const _sendTimeout = Duration(minutes: 2);

class HttpCalendarApi implements CalendarApi {
  HttpCalendarApi({required this.base, required this.http, required this.login});

  /// Like "https://calendar.example.com", with no slash at the end.
  final String base;
  final HomeHttp http;
  final Login login;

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
  Future<Calendar> subscribe(Map<String, Object?> fields) => _call(
    'POST',
    '/v1/subscriptions',
    Calendar.fromJson,
    body: fields,
    timeout: _subscriptionTimeout,
  );

  @override
  Future<Calendar> refreshSubscription(String calendarId) => _call(
    'POST',
    '/v1/subscriptions/$calendarId/refresh',
    Calendar.fromJson,
    timeout: _subscriptionTimeout,
  );

  @override
  Future<List<HolidayCountry>> holidayCountries() => _call(
    'GET',
    '/v1/holidays',
    (answer) => readList(answer['countries'], HolidayCountry.fromJson),
  );

  @override
  Future<String> makeSecretAddress(String calendarId) => _call(
    'POST',
    '/v1/calendars/$calendarId/feed',
    (answer) => '$base${answer['path'] as String}',
  );

  @override
  Future<void> removeSecretAddress(String calendarId) =>
      _call('DELETE', '/v1/calendars/$calendarId/feed', (_) {});

  @override
  String get otherAppsAddress => '$base/dav/';

  @override
  Future<List<AppPassword>> appPasswords() => _call(
    'GET',
    '/v1/app-passwords',
    (answer) => readList(answer['app_passwords'], AppPassword.fromJson),
  );

  @override
  Future<NewAppPassword> makeAppPassword(String name) =>
      _call('POST', '/v1/app-passwords', NewAppPassword.fromJson, body: {'name': name});

  @override
  Future<void> removeAppPassword(String passwordId) =>
      _call('DELETE', '/v1/app-passwords/$passwordId', (_) {});

  @override
  Future<Shares> shares(String calendarId) =>
      _call('GET', '/v1/calendars/$calendarId/shares', Shares.fromJson);

  @override
  Future<Shares> changeShare(String calendarId, String personId, Role? role) => _call(
    'PUT',
    '/v1/calendars/$calendarId/shares',
    Shares.fromJson,
    body: {'user_id': personId, 'role': role?.name},
  );

  @override
  Future<void> askToShare(String personId) =>
      _call('POST', '/v1/share-requests', (_) {}, body: {'user_id': personId});

  @override
  Future<void> declineShareRequest(String requestId) =>
      _call('DELETE', '/v1/share-requests/$requestId', (_) {});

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
  Future<DayTasks> tasks(DateTime firstDay, DateTime dayAfter) => _call(
    'GET',
    '/v1/tasks?from=${writeDay(firstDay)}&to=${writeDay(dayAfter)}',
    DayTasks.fromJson,
  );

  @override
  Future<DayTask> addTask(String title, DateTime day, String? time, {required String key}) => _call(
    'POST',
    '/v1/tasks',
    DayTask.fromJson,
    body: {'title': title, 'date': writeDay(day), 'time': time},
    key: key,
  );

  @override
  Future<DayTask> moveTask(String taskId, DateTime day, String? time, {required String key}) =>
      _call(
        'PATCH',
        '/v1/tasks/$taskId',
        DayTask.fromJson,
        body: {'date': writeDay(day), 'time': time},
        key: key,
      );

  @override
  Future<String> finishTask(String taskId, DateTime day, {required String key}) => _call(
    'POST',
    '/v1/tasks/$taskId/finish',
    (answer) => answer['finished_id'] as String,
    body: {'date': writeDay(day)},
    key: key,
  );

  @override
  Future<void> reopenTask(String finishedId, {required String key}) =>
      _call('POST', '/v1/tasks/$finishedId/reopen', (_) {}, key: key);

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

  @override
  Future<int> sendInvitations(String eventId) => _call(
    'POST',
    '/v1/events/$eventId/invitations',
    (answer) => answer['guests_to_tell'] as int,
    timeout: _sendTimeout,
  );

  @override
  Future<bool> answerInvitation(String eventId, Answer answer, {String? note}) => _call(
    'POST',
    '/v1/events/$eventId/answer',
    (answer) => answer['is_sent'] as bool,
    body: {'answer': answer.apiName, 'note': ?note},
    timeout: _sendTimeout,
  );

  @override
  Future<List<Guest>> contacts() =>
      _call('GET', '/v1/contacts', (answer) => readList(answer['contacts'], Guest.fromJson));

  @override
  Future<List<BusyPerson>> busyTimes(
    List<String> addresses,
    DateTime firstDay,
    DateTime dayAfter, {
    String? withoutEventId,
  }) => _call(
    'POST',
    '/v1/busy-times',
    (answer) => readList(answer['people'], BusyPerson.fromJson),
    body: {
      'addresses': addresses,
      'from': writeDay(firstDay),
      'to': writeDay(dayAfter),
      'without_event_id': ?withoutEventId,
    },
  );

  @override
  Future<List<DeletedEvent>> trash() =>
      _call('GET', '/v1/trash', (answer) => readList(answer['items'], DeletedEvent.fromJson));

  @override
  Future<void> removeFromTrash(String eventId, {String? recurrenceId}) =>
      _call('DELETE', '/v1/trash/$eventId${_occurrence(recurrenceId)}', (_) {});

  @override
  Future<void> emptyTrash() => _call('DELETE', '/v1/trash', (_) {});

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
  Future<KevinDraft> quickAdd(String sentence, String timeZone) => _call(
    'POST',
    '/v1/kevin/quick-add',
    KevinDraft.fromJson,
    body: {'text': sentence, 'zone': timeZone},
    timeout: _kevinTimeout,
  );

  @override
  Future<KevinAnswer> askKevin(String question, String timeZone) => _call(
    'POST',
    '/v1/kevin/ask',
    KevinAnswer.fromJson,
    body: {'question': question, 'zone': timeZone},
    timeout: _kevinTimeout,
  );

  @override
  Future<KevinMemory> kevinMemory() => _call('GET', '/v1/kevin/memory', KevinMemory.fromJson);

  @override
  Future<KevinMemory> changeKevinMemory(bool isOn) =>
      _call('PUT', '/v1/kevin/memory', KevinMemory.fromJson, body: {'on': isOn});

  @override
  Future<DebugReport> sendDebugReport(NewDebugReport report) => _call(
    'POST',
    '/v1/debug-reports',
    DebugReport.fromJson,
    body: report.toJson(),
    timeout: _kevinTimeout,
  );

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

  @override
  Future<List<FoundCalendar>> lookInside(CalendarFile file) => _call(
    'POST',
    '/v1/import?dry_run=1',
    (answer) => readList(answer['calendars'], FoundCalendar.fromJson),
    body: {'file': base64Encode(file.bytes), 'file_name': _shortName(file)},
    timeout: _fileTimeout,
  );

  @override
  Future<ImportReport> importFile(
    CalendarFile file,
    Map<int, String> calendarIds, {
    required int startAt,
  }) => _call(
    'POST',
    '/v1/import',
    ImportReport.fromJson,
    body: {
      'file': base64Encode(file.bytes),
      'file_name': _shortName(file),
      'targets': [
        for (final MapEntry(key: index, value: calendarId) in calendarIds.entries)
          {'index': index, 'calendar_id': calendarId},
      ],
      'start_at': startAt,
    },
    timeout: _fileTimeout,
  );

  @override
  Future<String> googleAccessToken(String code) => _call(
    'POST',
    '/v1/google/access',
    (answer) => answer['access_token'] as String,
    body: {'code': code},
  );

  @override
  Future<List<GoogleCalendar>> googleCalendars(String accessToken) => _call(
    'POST',
    '/v1/google/calendars',
    (answer) => readList(answer['calendars'], GoogleCalendar.fromJson),
    body: {'access_token': accessToken},
    timeout: _fileTimeout,
  );

  @override
  Future<GoogleImportStep> importGoogleCalendar(
    String accessToken,
    String googleCalendarId,
    String calendarId, {
    String? startAtEvent,
  }) => _call(
    'POST',
    '/v1/google/import',
    GoogleImportStep.fromJson,
    body: {
      'access_token': accessToken,
      'google_calendar_id': googleCalendarId,
      'calendar_id': calendarId,
      'start_at_event': ?startAtEvent,
    },
    timeout: _fileTimeout,
  );

  /// The service takes 200 characters. The ending is not needed.
  String _shortName(CalendarFile file) =>
      file.name.length <= 200 ? file.name : file.name.substring(0, 200);

  @override
  Future<CalendarFile> exportCalendar(Calendar calendar) =>
      _download('/v1/calendars/${calendar.id}/export.ics', '${calendar.name}.ics');

  @override
  Future<CalendarFile> exportAll() => _download('/v1/export.zip', 'Kevin calendars.zip');

  @override
  Future<Attachment> uploadFile(CalendarFile file) => _call(
    'POST',
    '/v1/files',
    (answer) => Attachment(
      id: answer['id'] as String,
      name: _attachmentName(file),
      size: answer['size'] as int,
    ),
    body: {'file': base64Encode(file.bytes)},
    timeout: _fileTimeout,
  );

  /// The service takes 200 characters. The ending says what kind of file it is.
  String _attachmentName(CalendarFile file) {
    const longest = 200;
    final name = file.name.trim();
    if (name.isEmpty) return 'File';
    return name.length <= longest ? name : name.substring(name.length - longest);
  }

  @override
  Future<CalendarFile> downloadFile(Attachment attachment) =>
      _download('/v1/files/${attachment.id}', attachment.name);

  Future<CalendarFile> _download(String path, String name) async {
    final response = await _sendWithLogin('GET', path, timeout: _fileTimeout);
    if (response.status == 200) return CalendarFile(name, response.bytes);
    // Throws what the service says.
    _readAnswer(response);
    throw const NotHome();
  }

  /// Makes one call and reads its JSON answer with [read].
  Future<T> _call<T>(
    String method,
    String path,
    T Function(Map<String, Object?>) read, {
    Object? body,
    String? key,
    Duration timeout = _timeout,
  }) async {
    final response = await _sendWithLogin(method, path, body: body, key: key, timeout: timeout);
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

  /// Makes one call. A refused token is renewed once, and the call is made again.
  Future<HomeResponse> _sendWithLogin(
    String method,
    String path, {
    Object? body,
    String? key,
    Duration timeout = _timeout,
  }) async {
    final encodedBody = body == null ? null : jsonEncode(body);
    var token = await login.token();
    var response = await _send(method, path, token, encodedBody, key, timeout);
    if (response.status == 401) {
      login.dropToken(token);
      token = await login.renew();
      response = await _send(method, path, token, encodedBody, key, timeout);
    }
    if (response.status == 401) {
      // LibreChat renews this login, but the calendar doesn't let it in.
      await login.forget();
      throw const SignInAgain();
    }
    return response;
  }

  Future<HomeResponse> _send(
    String method,
    String path,
    String token,
    String? body,
    String? key,
    Duration timeout,
  ) async {
    final url = Uri.parse('$base$path');
    // Without what follows: that can be an id, or the words of a search.
    final facts = {'method': method, 'path': '/${url.pathSegments.take(2).join('/')}'};
    try {
      final response = await http.send(
        method,
        url,
        timeout: timeout,
        headers: {
          'Authorization': 'Bearer $token',
          'Accept': 'application/json',
          'Idempotency-Key': ?key,
        },
        body: body,
      );
      logEvent('call', {...facts, 'status': response.status});
      return response;
    } on NotHome catch (error) {
      logEvent('call', {...facts, 'failed': error.runtimeType});
      rethrow;
    }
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
    final isConflict = response.status == 409 && answer.containsKey('event');
    final isRefused = response.status >= 400 && !isConflict;
    if (isRefused) {
      final message = answer['error'] as String? ?? "That didn't work. Try again.";
      if (answer['code'] == 'google_sign_in') throw GoogleSignInNeeded(message);
      throw CalendarRefused(message, isTemporary: response.status >= 500);
    }
    return answer;
  }
}
