// Who the demo's person can invite, and when those at home are busy.
import 'days.dart';
import 'demo_shares.dart';
import 'models.dart';

const demoContacts = [
  Guest(address: 'robin@example.org', name: 'Robin'),
  Guest(address: 'grandma@example.org', name: 'Grandma'),
];

/// An invitation from someone who doesn't live here.
Event makeDemoInvitation(String id, String calendarId, DateTime day, String timeZone) => Event(
  id: id,
  calendarId: calendarId,
  allDay: false,
  start: '${writeDay(day)}T18:30',
  end: '${writeDay(day)}T21:00',
  timeZone: timeZone,
  title: 'Board games',
  location: "Robin's place",
  organizer: const Organizer(address: 'robin@example.org', name: 'Robin'),
  guests: [
    guestOf(demoMe),
    const Guest(address: 'sam@example.com', name: 'Sam', answer: Answer.accepted),
  ],
  myAnswer: Answer.needsAction,
);

/// [event] as it is once its guests know it.
Event tellDemoGuests(Event event) => Event.fromJson({...event.toJson(), 'guests_to_tell': 0});

/// [event] after the person changed it: its guests don't know that yet.
Event noteDemoGuests(Event event) {
  if (event.guests.isEmpty || !event.canInvite) return event;
  final organizer = Organizer(address: guestOf(demoMe).address, name: demoMe.name, isMe: true);
  return Event.fromJson({
    ...event.toJson(),
    'organizer': organizer.toJson(),
    'guests_to_tell': event.guests.length,
  });
}

/// [event] with the person's own answer.
Event answerDemoInvitation(Event event, Answer answer) {
  final ownAddress = guestOf(demoMe).address;
  return Event.fromJson({
    ...event.toJson(),
    'my_answer': answer.apiName,
    'guests': [
      for (final guest in event.guests)
        {...guest.toJson(), if (guest.address == ownAddress) 'answer': answer.apiName},
    ],
  });
}

/// The others at home work from 9:00 to 12:00. Only Kim also does after lunch.
/// [offset] is how far their clocks are ahead of UTC.
List<BusyTime> listDemoBusyTimes(
  String address,
  DateTime firstDay,
  DateTime dayAfter,
  Duration offset,
) {
  final busyTimes = <BusyTime>[];
  for (var day = firstDay; day.isBefore(dayAfter); day = addDays(day, 1)) {
    if (day.weekday > DateTime.friday) continue;
    BusyTime between(int firstHour, int lastHour) => BusyTime(
      day.add(Duration(hours: firstHour)).subtract(offset),
      day.add(Duration(hours: lastHour)).subtract(offset),
    );
    busyTimes.add(between(9, 12));
    if (address.startsWith('kim')) busyTimes.add(between(13, 15));
  }
  return busyTimes;
}
