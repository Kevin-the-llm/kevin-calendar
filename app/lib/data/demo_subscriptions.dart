// What the demo's subscriptions hold. A real one is read by home.
import 'days.dart';
import 'event_draft.dart';
import 'models.dart';

const demoHolidayCountries = [
  HolidayCountry(
    code: 'FR',
    name: 'France',
    languages: [CodeAndName('fr', 'Français'), CodeAndName('en_US', 'English')],
    regions: [CodeAndName('6AE', 'Alsace')],
  ),
  HolidayCountry(code: 'GB', name: 'United Kingdom'),
  HolidayCountry(code: 'US', name: 'United States'),
];

class DemoSubscription {
  const DemoSubscription._({required this.source, required this.name, required this.titlesByDay});

  /// Reads the fields of the API's NewSubscription.
  factory DemoSubscription.read(Map<String, Object?> fields) {
    final holidays = fields['holidays'] as Map<String, Object?>?;
    if (holidays == null) {
      final host = Uri.parse(fields['url']! as String).host;
      return DemoSubscription._(source: host, name: host, titlesByDay: const {});
    }
    final country = demoHolidayCountries.firstWhere((it) => it.code == holidays['country']);
    final isInFrench = country.code == 'FR' && holidays['language'] != 'en_US';
    return DemoSubscription._(
      source: country.name,
      name: 'Holidays (${country.name})',
      titlesByDay: {
        (1, 1): isInFrench ? "Jour de l'an" : "New Year's Day",
        (12, 25): isInFrench ? 'Noël' : 'Christmas Day',
      },
    );
  }

  final String source;
  final String name;

  /// By month and day of each year. Empty for an address: it has one event then.
  final Map<(int, int), String> titlesByDay;

  /// The events, from the year before [now] on.
  List<Event> makeEvents(String calendarId, DateTime now) {
    final today = DateTime.utc(now.year, now.month, now.day);
    if (titlesByDay.isEmpty) return [_makeAllDay(calendarId, today, 'An event from $source')];
    return [
      for (final MapEntry(key: (month, day), value: title) in titlesByDay.entries)
        _makeAllDay(
          calendarId,
          DateTime.utc(now.year - 1, month, day),
          title,
          rrule: 'FREQ=YEARLY',
        ),
    ];
  }

  Event _makeAllDay(String calendarId, DateTime day, String title, {String? rrule}) => Event(
    id: newEventId(),
    calendarId: calendarId,
    allDay: true,
    start: writeDay(day),
    end: writeDay(addDays(day, 1)),
    title: title,
    busy: false,
    rrule: rrule,
  );
}
