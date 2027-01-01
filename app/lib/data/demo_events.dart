// The demo's calendars and events: a family's week around today.
import 'days.dart';
import 'demo_guests.dart';
import 'models.dart';

const demoTimeZone = 'Europe/Paris';

/// The other zones that the demo knows, in minutes from UTC.
const demoOffsets = {
  'America/New_York': -300,
  'America/Los_Angeles': -480,
  'Asia/Tokyo': 540,
  'Europe/London': 0,
  'UTC': 0,
};

const _personal = 'c_personal';
const _family = 'c_family';
const _work = 'c_work';

const demoCalendars = [
  Calendar(
    id: _personal,
    name: 'Personal',
    colour: 'indigo',
    timeZone: demoTimeZone,
    reminders: [30],
  ),
  Calendar(
    id: _family,
    name: 'Family',
    colour: 'teal',
    timeZone: demoTimeZone,
    position: 1,
    reminders: [30],
  ),
  Calendar(
    id: _work,
    name: 'Work',
    colour: 'plum',
    timeZone: demoTimeZone,
    position: 2,
    reminders: [10],
  ),
];

/// The events of the weeks around [today]. [today] always has some.
List<Event> demoEventsAround(DateTime today) {
  final events = <Event>[];

  void add(
    String calendarId,
    DateTime day,
    String start,
    String end,
    String title, {
    String location = '',
    String description = '',
  }) {
    events.add(
      Event(
        id: _demoId(events.length),
        calendarId: calendarId,
        allDay: false,
        start: '${writeDay(day)}T$start',
        end: '${writeDay(day)}T$end',
        timeZone: demoTimeZone,
        title: title,
        location: location,
        description: description,
      ),
    );
  }

  void addAllDay(String calendarId, DateTime firstDay, int dayCount, String title) {
    events.add(
      Event(
        id: _demoId(events.length),
        calendarId: calendarId,
        allDay: true,
        start: writeDay(firstDay),
        end: writeDay(addDays(firstDay, dayCount)),
        title: title,
        busy: false,
      ),
    );
  }

  add(
    _family,
    today,
    '11:00',
    '11:45',
    'Call Grandma',
    description: 'Video call: https://meet.example.com/grandma',
  );
  add(_personal, today, '14:00', '15:30', 'Walk');
  addAllDay(_family, addDays(today, 1), 2, 'Sam is away');
  add(_family, addDays(today, 1), '12:30', '14:30', 'Lunch', location: "Mum and Dad's");
  add(_personal, addDays(today, 2), '19:00', '20:00', 'Dinner with Sam', location: "Luigi's");
  final monday = weekOf(today, 'monday');
  for (var week = -4; week <= 8; week++) {
    final weekStart = addDays(monday, week * DateTime.daysPerWeek);
    for (var weekday = 0; weekday < 3; weekday++) {
      add(_family, addDays(weekStart, weekday), '08:00', '08:45', 'School run');
    }
    add(_work, weekStart, '10:00', '11:00', 'Team sync');
    add(_family, weekStart, '16:00', '17:00', 'Piano lesson');
    add(_work, addDays(weekStart, 1), '13:00', '14:30', 'Planning review');
    add(_personal, addDays(weekStart, 2), '17:00', '18:00', 'Grocery pickup');
    add(_family, addDays(weekStart, 6), '10:00', '11:30', 'Football');
  }
  final gamesDay = addDays(today, 3);
  events.add(makeDemoInvitation(_demoId(events.length), _personal, gamesDay, demoTimeZone));
  return events;
}

/// A made-up id in the form of a real one.
String _demoId(int number) =>
    '00000000-0000-4000-8000-${number.toRadixString(16).padLeft(12, '0')}';
