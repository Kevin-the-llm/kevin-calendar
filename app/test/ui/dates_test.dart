import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/days.dart';
import 'package:kevincalendar/ui/dates.dart';

DateTime _at(int hour, [int minute = 0]) => DateTime.utc(2026, 12, 25, hour, minute);

void main() {
  const with12Hours = TimeWords(uses24Hours: false);
  const with24Hours = TimeWords(uses24Hours: true);

  test('times', () {
    expect(with12Hours.time(_at(0)), '12:00 am');
    expect(with12Hours.time(_at(12)), '12:00 pm');
    expect(with12Hours.time(_at(19, 30)), '7:30 pm');
    expect(with24Hours.time(_at(7, 5)), '07:05');
  });

  test('ranges say am and pm once when they can', () {
    expect(with12Hours.range(_at(14), _at(15, 30)), '2:00 to 3:30 pm');
    expect(with12Hours.range(_at(11), _at(12)), '11:00 am to 12:00 pm');
    expect(with24Hours.range(_at(14), _at(15, 30)), '14:00 to 15:30');
  });

  test('months of a range', () {
    expect(monthsOf(DateTime.utc(2026, 12, 21), DateTime.utc(2026, 12, 28)), 'December 2026');
    expect(monthsOf(DateTime.utc(2026, 12, 28), DateTime.utc(2027, 1, 4)), 'Dec 2026 to Jan 2027');
    expect(monthsOf(DateTime.utc(2026, 11, 30), DateTime.utc(2026, 12, 7)), 'Nov to Dec 2026');
  });

  test('the first day of a week is a setting', () {
    final friday = DateTime.utc(2026, 12, 25);

    expect(weekOf(friday, 'monday'), DateTime.utc(2026, 12, 21));
    expect(weekOf(friday, 'sunday'), DateTime.utc(2026, 12, 20));
    expect(weekOf(friday, 'saturday'), DateTime.utc(2026, 12, 19));
  });
}
