import 'package:material_ui/material_ui.dart';

import '../data/calendar_api.dart';
import '../data/models.dart';
import 'look.dart';
import 'side_panel.dart';
import 'widgets.dart';

/// The person's settings. Each change is saved as it is made.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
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
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late Settings _settings = widget.settings;

  Future<void> _change(String name, Object? value) async {
    final settings = await callHome(context, () => widget.api.changeSettings({name: value}));
    if (settings == null || !mounted) return;
    setState(() => _settings = settings);
    widget.onSettings(settings);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const _Heading('Theme'),
              _buildThemeChoice(),
              const SizedBox(height: 24),
              const _Heading('Connection'),
              ConnectionRow(api: widget.api),
              const SizedBox(height: 24),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(onPressed: widget.onSignOut, child: const Text('Sign out')),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _buildThemeChoice() => SegmentedButton<String>(
    showSelectedIcon: false,
    segments: const [
      ButtonSegment(value: 'system', label: Text('Automatic')),
      ButtonSegment(value: 'light', label: Text('Light')),
      ButtonSegment(value: 'dark', label: Text('Dark')),
    ],
    selected: {_settings.theme},
    onSelectionChanged: (selected) => _change('theme', selected.single),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.words);

  final String words;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Semantics(
      header: true,
      child: Text(
        words,
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: context.palette.soft),
      ),
    ),
  );
}
