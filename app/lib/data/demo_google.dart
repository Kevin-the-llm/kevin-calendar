// The calendars that the demo finds at Google.
import 'days.dart';
import 'event_draft.dart';
import 'google_calendar.dart';
import 'models.dart';

const demoGoogleCalendars = [
  GoogleCalendar(googleCalendarId: 'demo-football', name: 'Football', colour: 'green'),
  GoogleCalendar(googleCalendarId: 'demo-book-club', name: 'Book club', colour: 'plum'),
];

const _titles = {'demo-football': 'Football practice', 'demo-book-club': 'Book club'};

/// The one event of a demo calendar: a whole day, a week from now.
Event makeDemoGoogleEvent(String googleCalendarId, String calendarId, DateTime now) {
  final day = DateTime.utc(now.year, now.month, now.day + 7);
  return Event(
    id: newEventId(),
    calendarId: calendarId,
    title: _titles[googleCalendarId]!,
    allDay: true,
    start: writeDay(day),
    end: writeDay(DateTime.utc(day.year, day.month, day.day + 1)),
  );
}
