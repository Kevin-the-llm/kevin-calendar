import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import 'dates.dart';
import 'list_picker.dart';

/// Asks for a time zone. Shows each zone's offset on [day]. Returns its name,
/// or null when the person goes back.
Future<String?> pickZone(BuildContext context, CalendarData data, DateTime day) =>
    pickFromList<String>(
      context,
      label: 'City or time zone',
      load: () async => [
        for (final zone in await data.api.zones(day))
          ListChoice(
            value: zone.name,
            title: zoneWords(zone.name),
            subtitle: '${zone.name}, ${offsetWords(zone.offsetMinutes)}',
          ),
      ],
    );
