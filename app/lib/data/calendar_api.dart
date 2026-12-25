// The seam between the screens and the data. HttpCalendarApi talks to the
// calendar service. FakeCalendarApi powers the demo and the tests.
import 'models.dart';

/// The login expired. Show the sign-in screen.
class SignInAgain implements Exception {
  const SignInAgain();
}

/// The service said no. [message] is written for the person.
class CalendarRefused implements Exception {
  const CalendarRefused(this.message);
  final String message;
}

/// One method per call in shared/api/openapi.yaml. Each can throw
/// [SignInAgain], [CalendarRefused] or NotHome. Days are at 00:00 UTC.
abstract class CalendarApi {
  /// Who is signed in, and the household.
  Future<Me> me();

  /// How the app reaches home.
  Future<Connection> connection();

  Future<Settings> settings();

  /// Changes the settings named in [changes], by their API names. Returns all
  /// of the settings.
  Future<Settings> changeSettings(Map<String, Object?> changes);

  Future<List<Calendar>> calendars();

  /// Changes how a calendar looks in this person's list. The names in
  /// [changes] are the API's.
  Future<Calendar> changeMyCalendar(String calendarId, Map<String, Object?> changes);

  /// What happens from [firstDay] until before [dayAfter], at most 400 days.
  Future<List<Instance>> instances(DateTime firstDay, DateTime dayAfter);

  Future<Event> event(String eventId);

  /// A zone's offsets from [firstDay] until [dayAfter], at most 20 years.
  Future<List<ZoneOffset>> zoneOffsets(String timeZone, DateTime firstDay, DateTime dayAfter);
}
