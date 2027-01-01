import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/birthdays.dart';
import 'package:kevincalendar/data/event_draft.dart';

EventDraft _birthdayOn(DateTime day) => newBirthday(
  calendarId: 'c_personal',
  timeZone: 'Europe/Paris',
  day: day,
  today: DateTime.utc(2027, 6, 1),
  title: "Mia's birthday",
);

void main() {
  test('a birthday without a year starts this year', () {
    final birthday = _birthdayOn(DateTime.utc(2029, 3, 14)).toEvent('id');

    expect((birthday.start, birthday.end), ('2027-03-14', '2027-03-15'));
    expect((birthday.isBirthday, birthday.birthYear, birthday.busy), (true, null, false));
    expect(birthday.rrule, 'FREQ=YEARLY');
  });

  test('with a year it starts on the day of birth, and has an age', () {
    final draft = _birthdayOn(DateTime.utc(2027, 3, 14));
    setBirthDate(draft, draft.start, year: 1990, firstYear: 2027);
    final birthday = draft.toEvent('id');

    expect(birthday.start, '1990-03-14');
    expect(ageInWords(birthday), 'Born in 1990');
    expect(ageInWords(birthday.occurrence('2027-03-14')), 'Born in 1990, turns 37');
  });

  test('a leap day is on the last day of February in other years', () {
    final leapDay = DateTime.utc(2028, 2, 29);
    final birthday = _birthdayOn(leapDay).toEvent('id');

    expect(birthday.start, '2024-02-29');
    expect(birthday.rrule, 'FREQ=MONTHLY;INTERVAL=12;BYMONTHDAY=-1');
    expect((existsInYear(leapDay, 1992), existsInYear(leapDay, 1990)), (true, false));
  });

  test('a change moves the opened year by as much as the whole birthday', () {
    final draft = _birthdayOn(DateTime.utc(2027, 3, 14));
    final birthday = draft.toEvent('id');
    setBirthDate(draft, DateTime.utc(2027, 3, 16), year: null, firstYear: 2027);

    final changes = changesForOccurrence(
      birthday,
      birthday.occurrence('2030-03-14'),
      draft.changesFrom(birthday),
    );

    expect(changes, {'start': '2030-03-16', 'end': '2030-03-17'});
  });
}
