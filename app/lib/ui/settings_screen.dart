import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import 'calendar_view.dart';
import 'dates.dart';
import 'editor_rows.dart';
import 'look.dart';
import 'side_panel.dart';
import 'widgets.dart';
import 'zone_picker.dart';

const _weekStarts = {'monday': 'Monday', 'saturday': 'Saturday', 'sunday': 'Sunday'};
const _timeFormats = {'12h': '2:00 pm', '24h': '14:00'};
const _customViewLengths = [2, 3, 4, 5, 6, 7, 14, 21, 28];
const _eventLengths = {
  15: '15 minutes',
  30: '30 minutes',
  45: '45 minutes',
  60: '1 hour',
  90: '1.5 hours',
  120: '2 hours',
};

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
            builder: (context, _) => SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _Heading('General'),
                  EditorCard(rows: _buildGeneralRows(context)),
                  const SizedBox(height: 24),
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
    ),
  );

  /// [name] is the setting to change: the own zone or the second one.
  Future<void> _pickZoneFor(BuildContext context, String name) async {
    final zone = await pickZone(context, data, data.today);
    if (zone != null && context.mounted) await _change(context, name, zone);
  }

  List<Widget> _buildGeneralRows(BuildContext context) {
    final settings = data.settings;
    final secondaryTimeZone = settings.secondaryTimeZone;
    return [
      SettingRow(
        name: 'Time zone',
        value: zoneWords(settings.timeZone),
        onTap: () => _pickZoneFor(context, 'time_zone'),
      ),
      SettingRow(
        name: 'Second time zone',
        value: secondaryTimeZone == null ? 'None' : zoneWords(secondaryTimeZone),
        onTap: () => _pickZoneFor(context, 'secondary_time_zone'),
        onClear: secondaryTimeZone == null
            ? null
            : () => _change(context, 'secondary_time_zone', null),
      ),
      _buildChoice(context, 'Week starts on', 'week_start', settings.weekStart, _weekStarts),
      _buildChoice(context, 'Time format', 'time_format', settings.timeFormat, _timeFormats),
      _buildChoice(context, 'Opens with', 'default_view', settings.defaultView, {
        'automatic': 'Automatic',
        for (final view in CalendarView.values)
          view.name: view == CalendarView.custom ? 'Custom view' : view.label(0),
      }),
      _buildChoice(context, 'Custom view', 'custom_view_days', settings.customViewDays, {
        for (final days in _customViewLengths) days: customViewWords(days),
      }),
      _buildChoice(
        context,
        'New events last',
        'event_length_minutes',
        settings.eventLengthMinutes,
        _eventLengths,
      ),
      _buildSwitch(context, 'Show weekends', 'show_weekends', settings.showWeekends),
      _buildSwitch(context, 'Show week numbers', 'show_week_numbers', settings.showWeekNumbers),
      _buildSwitch(context, 'Dim past events', 'dim_past_events', settings.dimPastEvents),
    ];
  }

  Widget _buildChoice<T>(
    BuildContext context,
    String label,
    String name,
    T value,
    Map<T, String> choices,
  ) => SettingChoice<T>(
    name: label,
    value: value,
    choices: choices,
    onChanged: (choice) => _change(context, name, choice),
  );

  Widget _buildSwitch(BuildContext context, String label, String name, bool value) => EditorSwitch(
    label: label,
    value: value,
    hasMarkSpace: false,
    onChanged: (isOn) => _change(context, name, isOn),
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

/// A setting with its value on the right.
class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.name,
    required this.value,
    required this.onTap,
    this.onClear,
  });

  final String name;
  final String value;
  final VoidCallback onTap;

  /// Takes the value away. Null when there is none.
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final onClear = this.onClear;
    return EditorRow(
      onTap: onTap,
      hasMarkSpace: false,
      trailing: onClear == null
          ? const EditorIcon(Icons.keyboard_arrow_down)
          : IconButton(tooltip: 'Remove', icon: const EditorIcon(Icons.close), onPressed: onClear),
      child: Row(
        spacing: 12,
        children: [
          Expanded(child: Text(name)),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(color: context.palette.soft),
            ),
          ),
        ],
      ),
    );
  }
}

/// A setting whose [choices] are in a menu, each value with its words.
class SettingChoice<T> extends StatelessWidget {
  const SettingChoice({
    super.key,
    required this.name,
    required this.value,
    required this.choices,
    required this.onChanged,
  });

  final String name;
  final T value;
  final Map<T, String> choices;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final MapEntry(key: choice, value: words) in choices.entries)
        MenuItemButton(
          onPressed: () => onChanged(choice),
          trailingIcon: choice == value ? const Icon(Icons.check, size: 18) : null,
          child: Text(words),
        ),
    ],
    builder: (context, menu, _) => SettingRow(
      name: name,
      value: choices[value] ?? '$value',
      onTap: () => menu.isOpen ? menu.close() : menu.open(),
    ),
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
