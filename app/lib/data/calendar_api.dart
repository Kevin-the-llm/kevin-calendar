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

/// The event was changed or deleted elsewhere since the person opened it.
class EventConflict extends CalendarRefused {
  const EventConflict(super.message, {required this.event, required this.isDeleted});

  /// The event as it is now.
  final Event event;
  final bool isDeleted;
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

  /// Saves a new event under the id that the app made for it.
  Future<Event> createEvent(Event event);

  /// Changes the fields named in [changes], by their API names. The person was
  /// looking at [baseRevision]. Throws [EventConflict].
  Future<Event> changeEvent(String eventId, int baseRevision, Map<String, Object?> changes);

  Future<void> deleteEvent(String eventId);

  /// Undoes a delete.
  Future<Event> restoreEvent(String eventId);

  /// Every time zone, with its offset on [day].
  Future<List<Zone>> zones(DateTime day);

  /// A zone's offsets from [firstDay] until [dayAfter], at most 20 years.
  Future<List<ZoneOffset>> zoneOffsets(String timeZone, DateTime firstDay, DateTime dayAfter);
}
