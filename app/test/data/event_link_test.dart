// The address that another Kevin app opens the calendar with.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/event_link.dart';

void main() {
  test('a flight with two time zones', () {
    final link = EventLink.read(
      'add?title=Flight+to+New+York+%28UA+110%29&start=2027-03-04T20%3A15&end=2027-03-05T04%3A40'
      '&zone=America%2FLos_Angeles&end_zone=America%2FNew_York&place=SFO&notes=Seat+9A%0ARow+9',
    )!;

    expect(link.title, 'Flight to New York (UA 110)');
    expect(
      (link.start, link.end),
      (DateTime.utc(2027, 3, 4, 20, 15), DateTime.utc(2027, 3, 5, 4, 40)),
    );
    expect((link.timeZone, link.endTimeZone), ('America/Los_Angeles', 'America/New_York'));
    expect((link.location, link.description), ('SFO', 'Seat 9A\nRow 9'));
    expect(link.isReadByKevin, isFalse);
  });

  test('a stay of whole days', () {
    final link = EventLink.read(
      'add?title=Stay&all_day=true&start=2027-04-11&end=2027-04-14&by=kevin&email=Your+stay',
    )!;

    expect(
      (link.allDay, link.start, link.end),
      (true, DateTime.utc(2027, 4, 11), DateTime.utc(2027, 4, 14)),
    );
    expect((link.isReadByKevin, link.emailSubject), (true, 'Your stay'));
  });

  test('what is no event is refused', () {
    for (final text in [
      '',
      '/',
      'add?',
      'add?title=Dinner',
      'add?start=2027-03-04T20%3A15',
      'add?title=Dinner&start=tomorrow',
      'add?title=Dinner&start=2027-02-30T20%3A15',
      'add?title=Dinner&start=2027-03-04',
      'add?title=%E0%A4%A&start=2027-03-04T20%3A15',
      'remove?title=Dinner&start=2027-03-04T20%3A15',
    ]) {
      expect(EventLink.read(text), isNull, reason: text);
    }
  });

  test('a part that makes no sense is left out', () {
    final link = EventLink.read(
      'add?title=Dinner&start=2027-03-04T20%3A15&end=2027-03-01T20%3A15&zone=no%20zone%21',
    )!;

    expect((link.end, link.timeZone), (null, null));
  });
}
