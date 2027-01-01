// The seam between the screens and the data. HttpCalendarApi talks to the
// calendar service. FakeCalendarApi powers the demo and the tests.
import 'app_password.dart';
import 'calendar_file.dart';
import 'debug_report.dart';
import 'google_calendar.dart';
import 'kevin.dart';
import 'live_connection.dart';
import 'models.dart';

/// The login expired. Show the sign-in screen.
class SignInAgain implements Exception {
  const SignInAgain();
}

/// The service said no. [message] is written for the person.
class CalendarRefused implements Exception {
  const CalendarRefused(this.message, {this.isTemporary = false});
  final String message;

  /// True when the same call can work later, like after a restart.
  final bool isTemporary;
}

/// Google refused the code or the access token. The person's Kevin login is fine.
class GoogleSignInNeeded extends CalendarRefused {
  const GoogleSignInNeeded(super.message);
}

/// The event was changed or deleted elsewhere since the person opened it.
class EventConflict extends CalendarRefused {
  const EventConflict(super.message, {required this.event, required this.isDeleted});

  /// The event as it is now.
  final Event event;
  final bool isDeleted;
}

/// What a change to a repeating event covers.
enum RepeatScope {
  one('this'),
  following('following'),
  all('all');

  const RepeatScope(this.apiName);

  final String apiName;
}

/// The occurrence of a repeating event that a person changes, and what else
/// changes with it.
class EventScope {
  const EventScope(this.covers, this.recurrenceId);

  final RepeatScope covers;

  /// The occurrence, by the recurrenceId of its [Instance].
  final String recurrenceId;
}

/// One method per call in shared/api/openapi.yaml. Each can throw
/// [SignInAgain], [CalendarRefused] or NotHome. Days are at 00:00 UTC. A change
/// to an event has a key: home does each key once, however often it is sent.
abstract class CalendarApi {
  /// Who is signed in, and the household.
  Future<Me> me();

  /// How the app reaches home.
  Future<Connection> connection();

  /// Changes the settings named in [changes], by their API names. Returns all
  /// of the settings.
  Future<Settings> changeSettings(Map<String, Object?> changes);

  /// Makes a calendar of the person's own. The names in [fields] are the API's.
  Future<Calendar> createCalendar(Map<String, Object?> fields);

  /// Changes a calendar for everyone who has it.
  Future<Calendar> changeCalendar(String calendarId, Map<String, Object?> changes);

  /// Makes a calendar that gets its events from an address, or from a country's
  /// holidays. The names in [fields] are the API's.
  Future<Calendar> subscribe(Map<String, Object?> fields);

  /// Reads the address of a subscription now.
  Future<Calendar> refreshSubscription(String calendarId);

  /// The countries whose holidays [subscribe] takes.
  Future<List<HolidayCountry>> holidayCountries();

  /// Makes an address at which other calendar apps can read a calendar. An older
  /// one stops working. Only this answer has it.
  Future<String> makeSecretAddress(String calendarId);

  Future<void> removeSecretAddress(String calendarId);

  /// Where other calendar apps read and change the calendars, over CalDAV.
  String get otherAppsAddress;

  /// The passwords that the person made for other calendar apps.
  Future<List<AppPassword>> appPasswords();

  /// Makes one, which the person calls [name]. Only this answer has the password.
  Future<NewAppPassword> makeAppPassword(String name);

  /// The app that has the password is out at once.
  Future<void> removeAppPassword(String passwordId);

  /// Who at home has a calendar.
  Future<Shares> shares(String calendarId);

  /// Gives someone at home a role in a calendar, or takes them off it when [role]
  /// is null. [personId] can be [everyoneId]. Returns who has it now.
  Future<Shares> changeShare(String calendarId, String personId, Role? role);

  /// Asks someone at home to share a calendar.
  Future<void> askToShare(String personId);

  Future<void> declineShareRequest(String requestId);

  /// Deletes a calendar with everything in it.
  Future<void> deleteCalendar(String calendarId);

  /// Changes how a calendar looks in this person's list. The names in
  /// [changes] are the API's.
  Future<Calendar> changeMyCalendar(String calendarId, Map<String, Object?> changes);

  /// What changed since [cursor], for a copy that goes from [firstDay] until
  /// before [dayAfter]. At most 1200 days.
  Future<Changes> sync(String? cursor, DateTime firstDay, DateTime dayAfter);

  /// Opens the connection that says when something changed since [cursor]. Null
  /// when nothing ever changes elsewhere, as in the demo.
  OpenLive? get openLive;

  /// What happens from [firstDay] until before [dayAfter], at most 400 days.
  Future<List<Instance>> instances(DateTime firstDay, DateTime dayAfter);

  /// The open tasks from Kevin Tasks from [firstDay] until before [dayAfter], at
  /// most 62 days.
  Future<DayTasks> tasks(DateTime firstDay, DateTime dayAfter);

  /// Makes a task in Kevin Tasks. [time] is like "18:00", or null for none.
  Future<DayTask> addTask(String title, DateTime day, String? time, {required String key});

  Future<DayTask> moveTask(String taskId, DateTime day, String? time, {required String key});

  /// Finishes the task that was shown on [day]. Returns the id for [reopenTask], which
  /// is another one when the task repeats.
  Future<String> finishTask(String taskId, DateTime day, {required String key});

  /// Undoes [finishTask].
  Future<void> reopenTask(String finishedId, {required String key});

  /// Finds events by their words, in one calendar when [calendarId] is given,
  /// and from [firstDay] until before [dayAfter] when those are.
  Future<SearchResults> search(
    String words, {
    String? calendarId,
    DateTime? firstDay,
    DateTime? dayAfter,
  });

  /// One event in full. A repeating one has the start and end of its first time.
  Future<Event> event(String eventId);

  /// Saves a new event under the id that the app made for it.
  Future<Event> createEvent(Event event, {required String key});

  /// Changes the fields named in [changes], by their API names. The person was
  /// looking at [baseRevision]. A repeating event needs a [scope]. Throws
  /// [EventConflict].
  Future<Event> changeEvent(
    String eventId,
    int baseRevision,
    Map<String, Object?> changes, {
    EventScope? scope,
    required String key,
  });

  Future<void> deleteEvent(String eventId, {EventScope? scope, required String key});

  /// Undoes a delete, of one occurrence when [recurrenceId] is given.
  Future<Event> restoreEvent(String eventId, {String? recurrenceId, required String key});

  /// Tells the guests of an event how it is now, also that it was deleted.
  /// [eventId] is the series' for a repeating one. Returns how many still don't
  /// know it.
  Future<int> sendInvitations(String eventId);

  /// Answers an invitation, for all of a repeating event. Returns false when the
  /// organizer doesn't know it yet.
  Future<bool> answerInvitation(String eventId, Answer answer, {String? note});

  /// Who the person writes to in Kevin Email.
  Future<List<Guest>> contacts();

  /// When people at home are busy from [firstDay] until before [dayAfter], at most
  /// 31 days. [withoutEventId] is an event that doesn't count.
  Future<List<BusyPerson>> busyTimes(
    List<String> addresses,
    DateTime firstDay,
    DateTime dayAfter, {
    String? withoutEventId,
  });

  /// What was deleted in the last 30 days, the last first.
  Future<List<DeletedEvent>> trash();

  /// Removes something from the trash for good. [recurrenceId] is for one
  /// occurrence, as in [restoreEvent].
  Future<void> removeFromTrash(String eventId, {String? recurrenceId});

  /// Removes everything in the trash for good.
  Future<void> emptyTrash();

  /// The calendars in an .ics or .zip file. Nothing is changed.
  Future<List<FoundCalendar>> lookInside(CalendarFile file);

  /// Brings in the calendars of a file whose place in [lookInside] is in
  /// [calendarIds], each into the calendar with that id. When the report is not
  /// finished, call it again with [startAt] set to what is done.
  Future<ImportReport> importFile(
    CalendarFile file,
    Map<int, String> calendarIds, {
    required int startAt,
  });

  /// Swaps Google's one-time code for a token that can read calendars. Home can only
  /// do that with its own secret. Throws [GoogleSignInNeeded] when Google refuses it.
  Future<String> googleAccessToken(String code);

  /// The person's calendars at Google that they can change. [accessToken] is from
  /// [googleAccessToken]. This and the next call throw [GoogleSignInNeeded] when
  /// Google refuses it.
  Future<List<GoogleCalendar>> googleCalendars(String accessToken);

  /// Brings in the events of one of [googleCalendars]. When the answer has a next
  /// event, call it again with that as [startAtEvent].
  Future<GoogleImportStep> importGoogleCalendar(
    String accessToken,
    String googleCalendarId,
    String calendarId, {
    String? startAtEvent,
  });

  /// One calendar as an .ics file.
  Future<CalendarFile> exportCalendar(Calendar calendar);

  /// All of the person's own calendars in a .zip file.
  Future<CalendarFile> exportAll();

  /// Sends a file home, for an event that is saved after this.
  Future<Attachment> uploadFile(CalendarFile file);

  /// A file at an event.
  Future<CalendarFile> downloadFile(Attachment attachment);

  /// Lets Kevin read a sentence like "Dinner Friday 7pm". Its times are in
  /// [timeZone]. Nothing is saved.
  Future<KevinDraft> quickAdd(String sentence, String timeZone);

  /// Asks Kevin about the person's calendar.
  Future<KevinAnswer> askKevin(String question, String timeZone);

  /// Whether Kevin remembers things from the person's events.
  Future<KevinMemory> kevinMemory();

  /// Lets Kevin remember, or stops him. Returns the switch as it is now.
  Future<KevinMemory> changeKevinMemory(bool isOn);

  /// Sends the app's log home, where Kevin looks at it.
  Future<DebugReport> sendDebugReport(NewDebugReport report);

  /// Every time zone, with its offset on [day].
  Future<List<Zone>> zones(DateTime day);

  /// A zone's offsets from [firstDay] until [dayAfter], at most 20 years.
  Future<List<ZoneOffset>> zoneOffsets(String timeZone, DateTime firstDay, DateTime dayAfter);
}
