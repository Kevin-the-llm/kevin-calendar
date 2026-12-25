// Who has the calendars of the demo.
import 'calendar_api.dart';
import 'models.dart';

const demoMe = Person(id: 'u_alex@example.com', name: 'Alex');
const demoHousehold = [
  Person(id: 'u_sam@example.com', name: 'Sam'),
  Person(id: 'u_kim@example.com', name: 'Kim'),
];

class DemoShares {
  final _sharesByCalendar = <String, Shares>{};

  Shares of(String calendarId) =>
      _sharesByCalendar[calendarId] ?? const Shares([Share(demoMe, Role.owner)]);

  /// Null takes the person off the calendar.
  Shares change(String calendarId, String personId, Role? role) {
    final old = of(calendarId);
    if (personId == demoMe.id) {
      throw const CalendarRefused("The owner of a calendar can't be changed.");
    }
    final isForEveryone = personId == everyoneId;
    final shares = [old.shares.first];
    for (final person in demoHousehold) {
      var newRole = _roleIn(old, person);
      if (isForEveryone || person.id == personId) newRole = role;
      if (newRole != null) shares.add(Share(person, newRole));
    }
    return _sharesByCalendar[calendarId] = Shares(
      shares,
      everyone: isForEveryone ? role : old.everyone,
    );
  }

  Role? _roleIn(Shares shares, Person person) {
    for (final share in shares.shares) {
      if (share.person.id == person.id) return share.role;
    }
    return null;
  }
}
