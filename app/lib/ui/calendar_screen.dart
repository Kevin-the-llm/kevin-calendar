import 'package:material_ui/material_ui.dart';

import '../data/calendar_api.dart';
import '../data/models.dart';
import 'app.dart';
import 'dates.dart';
import 'look.dart';
import 'settings_screen.dart';
import 'side_panel.dart';

/// Wider than this gets the side panel beside the calendar.
const wideLayoutWidth = 1000.0;

/// The main screen: the top bar, the side panel or drawer, and the calendar.
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({
    super.key,
    required this.api,
    required this.settings,
    required this.onSettings,
    required this.onSignOut,
  });

  final CalendarApi api;
  final Settings settings;
  final ValueChanged<Settings> onSettings;
  final VoidCallback onSignOut;

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _showsSidePanel = true;

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          api: widget.api,
          settings: widget.settings,
          onSettings: widget.onSettings,
          onSignOut: widget.onSignOut,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        constraints.maxWidth >= wideLayoutWidth ? _buildWide() : _buildNarrow(),
  );

  Widget _buildWide() => Scaffold(
    body: Column(
      children: [
        _TopBar(
          onMenu: () => setState(() => _showsSidePanel = !_showsSidePanel),
          onSettings: _openSettings,
          title: Row(
            spacing: 12,
            children: [
              const SizedBox(
                width: 172,
                child: Text(appTitle, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              ),
              Expanded(
                child: Text(
                  monthAndYear(DateTime.now()),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Row(
            children: [
              if (_showsSidePanel)
                Container(
                  width: 248,
                  decoration: BoxDecoration(
                    border: Border(right: BorderSide(color: context.palette.edge)),
                  ),
                  child: SidePanel(api: widget.api),
                ),
              const Expanded(child: _EmptyCalendar()),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _buildNarrow() => Scaffold(
    key: _scaffoldKey,
    drawer: Drawer(
      child: SafeArea(child: SidePanel(api: widget.api)),
    ),
    body: SafeArea(
      child: Column(
        children: [
          _TopBar(
            onMenu: () => _scaffoldKey.currentState!.openDrawer(),
            onSettings: _openSettings,
            title: Text(
              monthName(DateTime.now()),
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ),
          const Expanded(child: _EmptyCalendar()),
        ],
      ),
    ),
  );
}

/// The bar along the top: the menu, a title, and settings.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.onMenu, required this.onSettings, required this.title});

  final VoidCallback onMenu;
  final VoidCallback onSettings;
  final Widget title;

  @override
  Widget build(BuildContext context) => Container(
    height: 64,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.palette.edge)),
    ),
    child: Row(
      children: [
        IconButton(tooltip: 'Menu', icon: const Icon(Icons.menu), onPressed: onMenu),
        const SizedBox(width: 4),
        Expanded(child: title),
        IconButton(
          tooltip: 'Settings',
          icon: const Icon(Icons.settings_outlined),
          onPressed: onSettings,
        ),
      ],
    ),
  );
}

/// Stands in for the calendar until there are events to show.
class _EmptyCalendar extends StatelessWidget {
  const _EmptyCalendar();

  @override
  Widget build(BuildContext context) => Center(
    child: Text(
      'Nothing on your calendar yet.',
      style: TextStyle(fontSize: 15, color: context.palette.soft),
    ),
  );
}
