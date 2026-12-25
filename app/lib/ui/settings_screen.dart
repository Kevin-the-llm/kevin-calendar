import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import 'look.dart';
import 'side_panel.dart';
import 'widgets.dart';

/// The person's settings. Each change is saved as it is made.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.data, required this.onSignOut});

  final CalendarData data;
  final VoidCallback onSignOut;

  Future<void> _change(BuildContext context, String name, Object? value) async {
    await callHome(context, () => data.changeSettings({name: value}));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListenableBuilder(
            listenable: data,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const _Heading('Theme'),
                _buildThemeChoice(context),
                const SizedBox(height: 24),
                const _Heading('Connection'),
                ConnectionRow(api: data.api),
                const SizedBox(height: 24),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton(onPressed: onSignOut, child: const Text('Sign out')),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _buildThemeChoice(BuildContext context) => SegmentedButton<String>(
    showSelectedIcon: false,
    segments: const [
      ButtonSegment(value: 'system', label: Text('Automatic')),
      ButtonSegment(value: 'light', label: Text('Light')),
      ButtonSegment(value: 'dark', label: Text('Dark')),
    ],
    selected: {data.settings.theme},
    onSelectionChanged: (selected) => _change(context, 'theme', selected.single),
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
