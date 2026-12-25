import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/models.dart';
import 'dates.dart';
import 'look.dart';
import 'widgets.dart';

/// Asks for a time zone. Shows each zone's offset on [day]. Returns its name,
/// or null when the person goes back.
Future<String?> pickZone(BuildContext context, CalendarData data, DateTime day) {
  return showDialog<String>(
    context: context,
    builder: (_) => Dialog(
      backgroundColor: context.palette.bg,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 560),
        child: _ZoneList(data: data, day: day),
      ),
    ),
  );
}

class _ZoneList extends StatefulWidget {
  const _ZoneList({required this.data, required this.day});

  final CalendarData data;
  final DateTime day;

  @override
  State<_ZoneList> createState() => _ZoneListState();
}

class _ZoneListState extends State<_ZoneList> {
  List<Zone> _zones = const [];
  String _search = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final zones = await callHome(context, () => widget.data.api.zones(widget.day));
    if (zones != null && mounted) setState(() => _zones = zones);
  }

  /// The zones with every typed word in their name.
  List<Zone> _foundZones() {
    final words = _search.toLowerCase().split(' ');
    final found = <Zone>[];
    for (final zone in _zones) {
      final name = zone.name.toLowerCase().replaceAll('_', ' ');
      if (words.every(name.contains)) found.add(zone);
    }
    return found;
  }

  @override
  Widget build(BuildContext context) {
    final zones = _foundZones();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            autofocus: true,
            onChanged: (words) => setState(() => _search = words),
            decoration: const InputDecoration(
              labelText: 'City or time zone',
              prefixIcon: Icon(Icons.search),
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: zones.length,
            itemBuilder: (context, index) {
              final zone = zones[index];
              return ListTile(
                title: Text(zoneWords(zone.name)),
                subtitle: Text('${zone.name}, ${offsetWords(zone.offsetMinutes)}'),
                onTap: () => Navigator.of(context).pop(zone.name),
              );
            },
          ),
        ),
      ],
    );
  }
}
