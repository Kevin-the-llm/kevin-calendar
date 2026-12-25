// Asks who may see or change a calendar. A dialog on a computer, and a sheet
// from the bottom on a phone.
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import 'editor_rows.dart';
import 'calendar_screen.dart' show wideLayoutWidth;
import 'look.dart';
import 'setting_rows.dart';
import 'widgets.dart';

const _roleWords = {
  Role.owner: 'Owner',
  Role.manage: 'Make changes and share',
  Role.write: 'Make changes to events',
  Role.read: 'See all details',
  Role.freebusy: 'See only free or busy',
};

const _roleDetails = {
  Role.manage: 'Also sees private events and changes the settings',
  Role.write: 'Private events show as Busy',
  Role.read: 'Private events show as Busy',
  Role.freebusy: 'Every event shows as Busy',
};

String roleWords(Role role) => _roleWords[role]!;

/// What the person chose. A null [role] takes someone off the calendar.
class ShareChoice {
  const ShareChoice({required this.calendar, required this.person, required this.role});

  final Calendar calendar;
  final Person person;
  final Role? role;
}

/// Asks for one of [calendars], one of [people] and a role. Someone who has the
/// calendar already comes with their [currentRole]. Null when the person goes
/// back.
Future<ShareChoice?> askWhatToShare(
  BuildContext context, {
  required List<Calendar> calendars,
  required List<Person> people,
  Role? currentRole,
}) {
  final form = _ShareForm(calendars: calendars, people: people, currentRole: currentRole);
  if (MediaQuery.sizeOf(context).width >= wideLayoutWidth) {
    return showDialog<ShareChoice>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: context.palette.bg,
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: form),
      ),
    );
  }
  return showModalBottomSheet<ShareChoice>(
    context: context,
    backgroundColor: context.palette.bg,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => form,
  );
}

class _ShareForm extends StatefulWidget {
  const _ShareForm({required this.calendars, required this.people, required this.currentRole});

  final List<Calendar> calendars;
  final List<Person> people;
  final Role? currentRole;

  @override
  State<_ShareForm> createState() => _ShareFormState();
}

class _ShareFormState extends State<_ShareForm> {
  late Calendar _calendar = widget.calendars.first;
  late Person _person = widget.people.first;
  late Role _role = widget.currentRole ?? Role.read;

  /// Nobody can change the events of a subscription.
  List<Role> get _roles => _calendar.subscription == null
      ? const [Role.freebusy, Role.read, Role.write, Role.manage]
      : const [Role.freebusy, Role.read];

  void _pickCalendar(Calendar calendar) => setState(() {
    _calendar = calendar;
    if (!_roles.contains(_role)) _role = Role.read;
  });

  void _close(Role? role) =>
      Navigator.of(context).pop(ShareChoice(calendar: _calendar, person: _person, role: role));

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(20),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_title(), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 16),
        if (widget.calendars.length > 1 || widget.people.length > 1) ...[
          EditorCard(rows: _buildChoices()),
          const SizedBox(height: 8),
        ],
        RadioGroup<Role>(
          groupValue: _role,
          onChanged: (role) => setState(() => _role = role!),
          child: Column(
            children: [
              for (final role in _roles)
                RadioListTile(
                  value: role,
                  contentPadding: EdgeInsets.zero,
                  title: Text(roleWords(role)),
                  subtitle: Text(_roleDetails[role]!),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        OverflowBar(
          alignment: MainAxisAlignment.end,
          overflowAlignment: OverflowBarAlignment.end,
          spacing: 8,
          overflowSpacing: 8,
          children: [
            if (widget.currentRole != null)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: context.palette.dangerInk),
                onPressed: () => _close(null),
                child: const Text('Stop sharing'),
              ),
            TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
            AccentButton(
              label: widget.currentRole == null ? 'Share' : 'Save',
              onPressed: () => _close(_role),
            ),
          ],
        ),
      ],
    ),
  );

  String _title() {
    if (widget.people.length > 1) return 'Share ${_calendar.name}';
    if (widget.calendars.length > 1) return 'Share with ${_person.name}';
    return 'Share ${_calendar.name} with ${_person.name}';
  }

  List<Widget> _buildChoices() => [
    if (widget.calendars.length > 1)
      SettingChoice<Calendar>(
        name: 'Calendar',
        value: _calendar,
        choices: {for (final calendar in widget.calendars) calendar: calendar.name},
        onChanged: _pickCalendar,
      ),
    if (widget.people.length > 1)
      SettingChoice<Person>(
        name: 'Share with',
        value: _person,
        choices: {for (final person in widget.people) person: person.name},
        onChanged: (person) => setState(() => _person = person),
      ),
  ];
}
