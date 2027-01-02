// How another calendar app gets to read and change the person's calendars.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/app_password.dart';
import '../data/calendar_data.dart';
import 'dates.dart';
import 'editor_rows.dart';
import 'pickers.dart';
import 'setting_rows.dart';
import 'widgets.dart';

const _steps = {
  'iPhone and iPad':
      'Settings, Apps, Calendar, Calendar Accounts, Add Account, Other, Add CalDAV Account',
  'Mac': 'Calendar, Add Account, Other CalDAV Account, with the account type Manual',
  'Thunderbird': 'New Calendar, On the Network',
  'Android, with the app DAVx5': 'Add account, Login with URL and user name',
};

Future<void> openOtherApps(BuildContext context, CalendarData data) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => OtherAppsScreen(data: data)));

class OtherAppsScreen extends StatefulWidget {
  const OtherAppsScreen({super.key, required this.data});

  final CalendarData data;

  @override
  State<OtherAppsScreen> createState() => _OtherAppsScreenState();
}

class _OtherAppsScreenState extends State<OtherAppsScreen> {
  /// Null until home has answered.
  List<AppPassword>? _appPasswords;
  String _userName = '…';

  /// Home keeps no copy, so it is only here until this screen closes.
  NewAppPassword? _newPassword;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = widget.data.api;
    await callHome(context, () async {
      final me = await api.me();
      final appPasswords = await api.appPasswords();
      if (!mounted) return;
      setState(() {
        _userName = me.user.id.replaceFirst('u_', '');
        _appPasswords = appPasswords;
      });
    });
  }

  Future<void> _make() async {
    final name = await askText(
      context,
      title: 'Which app or device is it for?',
      text: '',
      action: 'Make password',
    );
    if (name == null || name.isEmpty || !mounted) return;
    final newPassword = await callHome(context, () => widget.data.api.makeAppPassword(name));
    if (newPassword == null || !mounted) return;
    setState(() => _newPassword = newPassword);
    await _load();
  }

  Future<void> _remove(AppPassword appPassword) async {
    final removes = await askYesOrNo(
      context,
      question: 'Remove the password for ${appPassword.name}? That app stops syncing.',
      yes: 'Remove',
      no: 'Keep it',
    );
    if (!removes || !mounted) return;
    await callHome(context, () => widget.data.api.removeAppPassword(appPassword.id));
    if (!mounted) return;
    if (_newPassword?.appPassword.id == appPassword.id) setState(() => _newPassword = null);
    await _load();
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showMessage(context, 'Copied');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Other calendar apps')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Apps like Apple Calendar, Thunderbird and DAVx5 can show and change your '
                  'calendars. Changes go both ways. They need your home network or VPN.',
                ),
                const SizedBox(height: 24),
                const SettingsHeading('Passwords'),
                EditorCard(rows: _buildPasswordRows()),
                const SizedBox(height: 24),
                const SettingsHeading('What to type in the other app'),
                EditorCard(
                  rows: [
                    _buildCopyRow(Icons.dns_outlined, 'Server', widget.data.api.otherAppsAddress),
                    _buildCopyRow(Icons.person_outline, 'User name', _userName),
                  ],
                ),
                const SizedBox(height: 24),
                const SettingsHeading('Where to type it'),
                EditorCard(
                  rows: [
                    for (final MapEntry(key: device, value: steps) in _steps.entries)
                      EditorRow(
                        hasMarkSpace: false,
                        child: TwoLines(title: device, details: steps),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                const SmallText(
                  "If an app says that it doesn't trust the certificate, install your home's own "
                  'certificate on that device first.',
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  List<Widget> _buildPasswordRows() {
    final newPassword = _newPassword;
    return [
      if (newPassword != null)
        _buildCopyRow(
          Icons.key_outlined,
          'Copy it now, because it is not shown again',
          newPassword.password,
        ),
      for (final appPassword in _appPasswords ?? const <AppPassword>[])
        EditorRow(
          icon: Icons.devices_outlined,
          trailing: IconButton(
            tooltip: 'Remove ${appPassword.name}',
            icon: const EditorIcon(Icons.close),
            onPressed: () => _remove(appPassword),
          ),
          child: TwoLines(title: appPassword.name, details: _describeUse(appPassword)),
        ),
      EditorRow(
        icon: Icons.add,
        onTap: _appPasswords == null ? null : _make,
        child: const Text('Make a password'),
      ),
    ];
  }

  String _describeUse(AppPassword appPassword) {
    final lastUsedAt = appPassword.lastUsedAt;
    return lastUsedAt == null ? 'Not used yet' : 'Last used on ${fullDay(lastUsedAt.toLocal())}';
  }

  Widget _buildCopyRow(IconData icon, String label, String text) => EditorRow(
    icon: icon,
    trailing: IconButton(
      tooltip: 'Copy',
      icon: const EditorIcon(Icons.copy_outlined),
      onPressed: () => _copy(text),
    ),
    child: TwoLines(title: text, details: label),
  );
}
