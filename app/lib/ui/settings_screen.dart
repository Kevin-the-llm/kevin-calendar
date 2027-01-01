import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/fake_calendar_api.dart';
import '../platform/channel.dart';
import '../platform/notices.dart';
import 'add_calendar.dart';
import 'calendar_settings.dart';
import 'calendar_view.dart';
import 'dates.dart';
import 'debug_log.dart';
import 'editor_rows.dart';
import 'export.dart';
import 'google_import_screen.dart';
import 'import_screen.dart';
import 'memory_switch.dart';
import 'other_apps.dart';
import 'setting_rows.dart';
import 'side_panel.dart';
import 'trash_screen.dart';
import 'widgets.dart';
import 'zone_picker.dart';

const _weekStarts = {'monday': 'Monday', 'saturday': 'Saturday', 'sunday': 'Sunday'};
const _timeFormats = {'12h': '2:00 pm', '24h': '14:00'};
const _customViewLengths = [2, 3, 4, 5, 6, 7, 14, 21, 28];

/// The service takes no more than this.
const _mostWorldClockZones = 10;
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
                  const SettingsHeading('General'),
                  EditorCard(rows: _buildGeneralRows(context)),
                  const SizedBox(height: 24),
                  const SettingsHeading('World clock'),
                  EditorCard(rows: _buildWorldClockRows(context)),
                  const SizedBox(height: 24),
                  if (data.settings.kevin) MemorySwitch(api: data.api),
                  const SettingsHeading('Calendars'),
                  EditorCard(rows: _buildCalendarRows(context)),
                  const SizedBox(height: 24),
                  const SettingsHeading('Import and export'),
                  EditorCard(rows: _buildFileRows(context)),
                  const SizedBox(height: 24),
                  const SettingsHeading('Notifications'),
                  const EditorCard(rows: [_NoticeRow()]),
                  const SizedBox(height: 24),
                  const SettingsHeading('Theme'),
                  _buildThemeChoice(context),
                  const SizedBox(height: 24),
                  const SettingsHeading('Connection'),
                  ConnectionRow(api: data.api),
                  const SizedBox(height: 24),
                  const SettingsHeading('Help'),
                  EditorCard(
                    rows: [
                      EditorRow(
                        icon: Icons.bug_report_outlined,
                        onTap: () => openDebugLog(context, data, isAfterCrash: false),
                        trailing: const EditorIcon(Icons.chevron_right),
                        child: const Text('Send debug logs'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton(onPressed: onSignOut, child: const Text('Sign out')),
                  ),
                  if (_sharesLogin) ...[
                    const SizedBox(height: 8),
                    const SmallText('This also signs out the other Kevin apps on this phone.'),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// The demo has no login, and a browser doesn't share one.
  bool get _sharesLogin => onAndroid && data.api is! FakeCalendarApi;

  List<Widget> _buildCalendarRows(BuildContext context) => [
    for (final calendar in data.calendars)
      EditorRow(
        mark: ColourMark(colour: calendar.colour),
        onTap: () => openCalendarSettings(context, data, calendar),
        trailing: const EditorIcon(Icons.chevron_right),
        child: Text(calendar.name),
      ),
    EditorRow(
      icon: Icons.add,
      onTap: () => addCalendar(context, data),
      child: const Text('Add calendar'),
    ),
    EditorRow(
      icon: Icons.sync,
      onTap: () => openOtherApps(context, data),
      trailing: const EditorIcon(Icons.chevron_right),
      child: const Text('Sync with other calendar apps'),
    ),
    EditorRow(
      icon: Icons.delete_outline,
      onTap: () => openTrash(context, data),
      trailing: const EditorIcon(Icons.chevron_right),
      child: const Text('Trash'),
    ),
  ];

  List<Widget> _buildFileRows(BuildContext context) => [
    if (data.googleClientId != null && googleAccessFor(data).isOffered)
      EditorRow(
        icon: Icons.cloud_download_outlined,
        onTap: () => openGoogleImport(context, data),
        trailing: const EditorIcon(Icons.chevron_right),
        child: const Text('Import from Google'),
      ),
    EditorRow(
      icon: Icons.file_upload_outlined,
      onTap: () => openImport(context, data),
      trailing: const EditorIcon(Icons.chevron_right),
      child: const Text('Import a file'),
    ),
    EditorRow(
      icon: Icons.file_download_outlined,
      onTap: () => exportFile(context, data.api.exportAll),
      child: const Text('Export all calendars'),
    ),
  ];

  List<Widget> _buildWorldClockRows(BuildContext context) {
    final zones = data.settings.worldClock;
    return [
      for (final zone in zones)
        EditorRow(
          icon: Icons.public,
          trailing: IconButton(
            tooltip: 'Remove ${zoneWords(zone)}',
            icon: const EditorIcon(Icons.close),
            onPressed: () => _change(context, 'world_clock', [...zones]..remove(zone)),
          ),
          child: Text(zoneWords(zone)),
        ),
      if (zones.length < _mostWorldClockZones)
        EditorRow(
          icon: Icons.add,
          onTap: () => _addToWorldClock(context),
          child: const Text('Add a city'),
        ),
    ];
  }

  Future<void> _addToWorldClock(BuildContext context) async {
    final zone = await pickZone(context, data, data.today);
    if (zone == null || !context.mounted) return;
    await _change(context, 'world_clock', {...data.settings.worldClock, zone}.toList());
  }

  /// [name] is the setting to change: the own zone, or the second or third one.
  Future<void> _pickZoneFor(BuildContext context, String name) async {
    final zone = await pickZone(context, data, data.today);
    if (zone != null && context.mounted) await _change(context, name, zone);
  }

  List<Widget> _buildGeneralRows(BuildContext context) {
    final settings = data.settings;
    final secondaryTimeZone = settings.secondaryTimeZone;
    final thirdTimeZone = settings.thirdTimeZone;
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
      if (secondaryTimeZone != null || thirdTimeZone != null)
        SettingRow(
          name: 'Third time zone',
          value: thirdTimeZone == null ? 'None' : zoneWords(thirdTimeZone),
          onTap: () => _pickZoneFor(context, 'third_time_zone'),
          onClear: thirdTimeZone == null ? null : () => _change(context, 'third_time_zone', null),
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
      _buildSwitch(
        context,
        'Show declined events',
        'show_declined_events',
        settings.showDeclinedEvents,
      ),
      _buildSwitch(context, 'Dim past events', 'dim_past_events', settings.dimPastEvents),
      _buildSwitch(context, 'Kevin', 'kevin', settings.kevin),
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

/// Says whether this phone or browser shows reminders. A tap asks for it.
class _NoticeRow extends StatefulWidget {
  const _NoticeRow();

  @override
  State<_NoticeRow> createState() => _NoticeRowState();
}

class _NoticeRowState extends State<_NoticeRow> {
  /// Null until it is known.
  NoticeState? _state;

  /// Android answers in a window of its own. The answer is there after it.
  late final _lifecycle = AppLifecycleListener(onResume: _read);

  @override
  void initState() {
    super.initState();
    _lifecycle;
    _read();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    final state = await readNoticeState();
    if (mounted) setState(() => _state = state);
  }

  Future<void> _ask() async {
    if (_state == NoticeState.blocked && kIsWeb) {
      showMessage(context, "Allow notifications for this page in your browser's settings.");
      return;
    }
    await askForNotices();
    await _read();
  }

  @override
  Widget build(BuildContext context) => SettingRow(
    name: kIsWeb ? 'Reminders in this browser' : 'Reminders on this phone',
    value: switch (_state) {
      NoticeState.on => 'On',
      null => '',
      _ => 'Off',
    },
    onTap: _ask,
  );
}
