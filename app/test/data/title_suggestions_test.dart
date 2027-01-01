import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/data/models.dart';
import 'package:kevincalendar/data/title_suggestions.dart';

import 'recording_api.dart';

Instance _instance(String title, int day) => Instance(
  eventId: '$title $day',
  calendarId: 'c_personal',
  title: title,
  allDay: false,
  start: DateTime.utc(2026, 12, day, 9),
  end: DateTime.utc(2026, 12, day, 10),
);

void main() {
  test('the last used title is first, and each is there once', () {
    final past = [_instance('Dentist', 1), _instance('Dental plan', 5), _instance('dentist', 9)];
    expect(suggestTitles(past, 'dent'), ['dentist', 'Dental plan']);
  });

  test('a word in the middle counts, and a part of a word does not', () {
    final past = [_instance('Lunch with Sam', 1), _instance('Balsam fir', 2)];
    expect(suggestTitles(past, 'sam'), ['Lunch with Sam']);
  });

  test('one letter, or the whole title, suggests nothing', () {
    final past = [_instance('Dentist', 1)];
    expect(suggestTitles(past, 'd'), isEmpty);
    expect(suggestTitles(past, 'Dentist '), isEmpty);
  });

  test('there are at most three', () {
    final past = [for (var day = 1; day <= 5; day++) _instance('Run $day', day)];
    expect(suggestTitles(past, 'run'), ['Run 5', 'Run 4', 'Run 3']);
  });

  test('only past events suggest their titles', () async {
    final data = CalendarData(RecordingApi(), onSignInNeeded: () {}, now: christmasNoon);
    addTearDown(data.dispose);
    await data.start();
    await data.show(DateTime.utc(2026, 12), DateTime.utc(2027));

    expect(data.suggestTitlesFor('grand'), ['Call Grandma']);
    // That is the day after tomorrow.
    expect(data.suggestTitlesFor('dinner'), isEmpty);
  });
}
