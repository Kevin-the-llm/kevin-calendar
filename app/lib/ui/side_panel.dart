import 'package:material_ui/material_ui.dart';

import '../data/calendar_api.dart';
import '../data/models.dart';
import 'look.dart';

/// The panel on the left on a wide screen, and the drawer on a phone.
class SidePanel extends StatelessWidget {
  const SidePanel({super.key, required this.api});

  final CalendarApi api;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Spacer(),
        ConnectionRow(api: api),
      ],
    ),
  );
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
