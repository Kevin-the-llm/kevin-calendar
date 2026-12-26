// What home says about the person's calendars at Google.
import 'calendar_file.dart';

/// One of the person's calendars at Google.
class GoogleCalendar {
  const GoogleCalendar({
    required this.googleCalendarId,
    required this.name,
    this.description = '',
    this.timeZone,
    this.colour,
    this.calendarId,
  });

  factory GoogleCalendar.fromJson(Map<String, Object?> json) => GoogleCalendar(
    googleCalendarId: json['google_calendar_id'] as String,
    name: json['name'] as String,
    description: json['description'] as String,
    timeZone: json['time_zone'] as String?,
    colour: json['colour'] as String?,
    calendarId: json['calendar_id'] as String?,
  );

  final String googleCalendarId;
  final String name;
  final String description;
  final String? timeZone;
  final String? colour;

  /// The calendar here that it went to before, or null.
  final String? calendarId;
}

/// What one call brought in, and where the next one starts.
class GoogleImportStep {
  const GoogleImportStep(this.report, {this.nextEvent});

  factory GoogleImportStep.fromJson(Map<String, Object?> json) =>
      GoogleImportStep(ImportReport.fromJson(json), nextEvent: json['next_event'] as String?);

  final ImportReport report;

  /// Null when everything is in.
  final String? nextEvent;
}
