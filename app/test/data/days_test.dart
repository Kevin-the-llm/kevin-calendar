import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/days.dart';

void main() {
  test('a month later is the same day, or the last one', () {
    expect(sameDayInMonth(DateTime.utc(2027, 1, 31), 1), DateTime.utc(2027, 2, 28));
    expect(sameDayInMonth(DateTime.utc(2027, 1, 15), -1), DateTime.utc(2026, 12, 15));
    expect(sameDayInMonth(DateTime.utc(2028, 2, 29), 12), DateTime.utc(2029, 2, 28));
  });

  test('weeks have their ISO numbers', () {
    expect(weekNumber(DateTime.utc(2026, 12, 21)), 52);
    expect(weekNumber(DateTime.utc(2026, 12, 28)), 53);
    expect(weekNumber(DateTime.utc(2027, 1, 4)), 1);
    // The same week when it starts on a Sunday.
    expect(weekNumber(DateTime.utc(2027, 1, 3)), 1);
  });
}
