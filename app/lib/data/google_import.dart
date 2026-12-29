// Bringing in every calendar from Google, without a question to the person.
import 'package:flutter/foundation.dart';

import '../platform/google_access.dart';
import 'calendar_api.dart';
import 'calendar_data.dart';
import 'calendar_file.dart';
import 'google_calendar.dart';
import 'models.dart';

/// One import from Google. Tells its listeners how far it is.
class GoogleImport extends ChangeNotifier {
  GoogleImport(this.data, this.access, {required this.pickColour});

  final CalendarData data;
  final GoogleAccess access;

  /// Picks the colour for a new calendar when Google names none.
  final String Function(List<Calendar> calendars) pickColour;

  /// The calendar that comes in now. Null before the first one.
  GoogleCalendar? current;

  /// How far [current] is, from 0 to 1. Null while that is not known.
  double? currentShare;

  /// Null until everything is in.
  ImportReport? report;

  String _token = '';
  bool _isClosed = false;

  @override
  void dispose() {
    _isClosed = true;
    super.dispose();
  }

  void _notify() {
    if (!_isClosed) notifyListeners();
  }

  /// Brings everything in. Returns false when the person said no at Google. After
  /// an error it can be called again: what is already in is not added twice.
  Future<bool> run() async {
    final token = await _findToken();
    if (token == null) return false;
    _token = token;
    final googleCalendars = await _withToken(data.api.googleCalendars);
    final usedCalendarIds = {for (final it in googleCalendars) ?it.calendarId};
    var total = const ImportReport();
    for (final googleCalendar in googleCalendars) {
      current = googleCalendar;
      currentShare = null;
      _notify();
      final calendarId = await _findOrMakeCalendar(googleCalendar, usedCalendarIds);
      usedCalendarIds.add(calendarId);
      total = total.followedBy(await _importCalendar(googleCalendar, calendarId));
    }
    await data.refresh();
    report = total;
    _notify();
    return true;
  }

  /// Returns where the calendar went before, else one with the same name that no
  /// other calendar of Google goes to, else a new one.
  Future<String> _findOrMakeCalendar(GoogleCalendar googleCalendar, Set<String> usedIds) async {
    final knownId = googleCalendar.calendarId;
    if (knownId != null) return knownId;
    for (final calendar in data.changeableCalendars) {
      if (calendar.name == googleCalendar.name && !usedIds.contains(calendar.id)) {
        return calendar.id;
      }
    }
    final made = await data.createCalendar(
      googleCalendar.name,
      googleCalendar.colour ?? pickColour(data.calendars),
      description: googleCalendar.description,
      timeZone: googleCalendar.timeZone,
    );
    return made.id;
  }

  Future<ImportReport> _importCalendar(GoogleCalendar googleCalendar, String calendarId) async {
    var total = const ImportReport();
    String? nextEvent;
    do {
      final startAt = nextEvent;
      final step = await _withToken(
        (token) => data.api.importGoogleCalendar(
          token,
          googleCalendar.googleCalendarId,
          calendarId,
          startAtEvent: startAt,
        ),
      );
      total = total.followedBy(step.report);
      nextEvent = step.nextEvent;
      currentShare = total.total == 0 ? null : total.done / total.total;
      _notify();
    } while (nextEvent != null);
    return total;
  }

  /// Asks Google for a code, and home for the token that it stands for. Null when the
  /// person says no.
  Future<String?> _findToken() async {
    try {
      return await _swapCode(alwaysAsks: false);
    } on GoogleSignInNeeded {
      // The phone can hand over a code that was used before.
      return _swapCode(alwaysAsks: true);
    }
  }

  Future<String?> _swapCode({required bool alwaysAsks}) async {
    final code = await access.askForCode(data.googleClientId!, alwaysAsks: alwaysAsks);
    return code == null ? null : data.api.googleAccessToken(code);
  }

  /// Makes a call with the token. One that Google refuses is replaced once, because it
  /// ends after about an hour.
  Future<T> _withToken<T>(Future<T> Function(String token) call) async {
    try {
      return await call(_token);
    } on GoogleSignInNeeded {
      final newToken = await _findToken();
      if (newToken == null) rethrow;
      _token = newToken;
      return call(_token);
    }
  }
}
