import 'package:material_ui/material_ui.dart';

import '../data/calendar_api.dart';
import '../data/calendar_data.dart';
import '../data/models.dart';
import 'add_calendar.dart';
import 'event_colours.dart';
import 'look.dart';
import 'subscription_card.dart';
import 'world_clock.dart';

/// The panel on the left on a wide screen, and the drawer on a phone.
class SidePanel extends StatelessWidget {
  const SidePanel({super.key, required this.data, this.top});

  final CalendarData data;

  /// What only one of the two has, above the calendars.
  final Widget? top;

  @override
  Widget build(BuildContext context) {
    final top = this.top;
    return ListenableBuilder(
      listenable: data,
      builder: (context, _) {
        final otherCalendars = data.otherCalendars;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 20),
                children: [
                  if (top != null) ...[top, const SizedBox(height: 22)],
                  const PanelHeading('My calendars'),
                  for (final calendar in data.ownCalendars) _buildRow(context, calendar),
                  if (data.hasTasks)
                    _TickRow(
                      name: 'Tasks',
                      colour: 'green',
                      isOn: data.settings.showTasks,
                      onChanged: data.setShowsTasks,
                    ),
                  if (otherCalendars.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const PanelHeading('Other calendars'),
                    for (final calendar in otherCalendars) _buildRow(context, calendar),
                  ],
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => addCalendar(context, data),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Add calendar'),
                      ),
                    ),
                  ),
                  if (data.settings.worldClock.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    WorldClock(data: data),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              child: ConnectionRow(api: data.api),
            ),
          ],
        );
      },
    );
  }

  Widget _buildRow(BuildContext context, Calendar calendar) => _CalendarRow(
    calendar: calendar,
    onChanged: (shown) => data.setShown(calendar, shown),
    onProblem: () => showSubscriptionProblem(context, data, calendar),
  );
}

/// A small title over a part of the panel.
class PanelHeading extends StatelessWidget {
  const PanelHeading(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Semantics(
      header: true,
      child: Text(
        words,
        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: context.palette.soft),
      ),
    ),
  );
}

/// A calendar with a tick box in its colour.
class _CalendarRow extends StatelessWidget {
  const _CalendarRow({required this.calendar, required this.onChanged, required this.onProblem});

  final Calendar calendar;
  final ValueChanged<bool> onChanged;

  /// Called when the person taps the warning.
  final VoidCallback onProblem;

  @override
  Widget build(BuildContext context) {
    if (calendar.subscription?.problem == null) return _buildTickBox(context);
    return Row(
      children: [
        Expanded(child: _buildTickBox(context)),
        IconButton(
          tooltip: "${calendar.name} can't be read",
          icon: Icon(Icons.warning_amber, size: 18, color: context.palette.dangerInk),
          onPressed: onProblem,
        ),
      ],
    );
  }

  Widget _buildTickBox(BuildContext context) => _TickRow(
    name: calendar.name,
    colour: calendar.colour,
    isOn: calendar.shown,
    onChanged: onChanged,
  );
}

/// A name with a tick box in its colour.
class _TickRow extends StatelessWidget {
  const _TickRow({
    required this.name,
    required this.colour,
    required this.isOn,
    required this.onChanged,
  });

  final String name;
  final String colour;
  final bool isOn;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colours = eventColours(context, colour);
    return MergeSemantics(
      child: Semantics(
        checked: isOn,
        child: InkWell(
          onTap: () => onChanged(!isOn),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              spacing: 10,
              children: [
                Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: isOn ? colours.fill : null,
                    border: Border.all(color: colours.fill, width: 2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Expanded(child: Text(name, overflow: TextOverflow.ellipsis)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Says whether the app reaches home, and how.
class ConnectionRow extends StatefulWidget {
  const ConnectionRow({super.key, required this.api});

  final CalendarApi api;

  @override
  State<ConnectionRow> createState() => _ConnectionRowState();
}

class _ConnectionRowState extends State<ConnectionRow> {
  late final Future<Connection> _connection = widget.api.connection();

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _connection,
    builder: (context, snapshot) {
      final palette = context.palette;
      final connection = snapshot.data;
      var words = 'Connecting…';
      var dotColor = palette.soft;
      if (snapshot.hasError) {
        words = "Can't reach home";
        dotColor = palette.dangerInk;
      } else if (connection != null) {
        words = connection.viaVpn ? 'Secure, over the VPN' : 'Secure, on your home network';
        dotColor = palette.good;
      }
      return Row(
        spacing: 8,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          Expanded(
            child: Text(words, style: TextStyle(fontSize: 13, color: palette.soft)),
          ),
        ],
      );
    },
  );
}
