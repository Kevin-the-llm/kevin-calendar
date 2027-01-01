// The reminders of an event or a calendar, to add to and take away from.
import 'package:material_ui/material_ui.dart';

import 'dates.dart';
import 'editor_rows.dart';
import 'look.dart';
import 'reminder_words.dart';

/// The service takes no more than this.
const _mostReminders = 5;

class ReminderRows extends StatelessWidget {
  const ReminderRows({
    super.key,
    required this.reminders,
    required this.allDay,
    required this.timeWords,
    required this.onChanged,
    this.byEmail = false,
  });

  /// In minutes before the start.
  final List<int> reminders;
  final bool allDay;
  final TimeWords timeWords;
  final ValueChanged<List<int>> onChanged;

  /// True for the reminders that home sends by email.
  final bool byEmail;

  IconData get _icon => byEmail ? Icons.mail_outline : Icons.notifications_none;

  void _add(int minutes) => onChanged({...reminders, minutes}.toList()..sort());

  void _remove(int minutes) => onChanged([...reminders]..remove(minutes));

  Future<void> _addOwn(BuildContext context) async {
    final minutes = await showDialog<int>(
      context: context,
      builder: (_) => _OwnReminder(allDay: allDay, timeWords: timeWords),
    );
    if (minutes != null) _add(minutes);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, minutes) in reminders.indexed)
        EditorRow(
          icon: index == 0 ? _icon : null,
          trailing: IconButton(
            tooltip: byEmail ? 'Remove email reminder' : 'Remove reminder',
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => _remove(minutes),
          ),
          child: Text(reminderWords(minutes, timeWords, allDay: allDay)),
        ),
      if (reminders.length < _mostReminders) _buildAdd(context),
    ],
  );

  Widget _buildAdd(BuildContext context) {
    final choices = allDay ? commonAllDayReminders : commonReminders;
    return MenuAnchor(
      menuChildren: [
        for (final minutes in choices)
          if (!reminders.contains(minutes))
            MenuItemButton(
              onPressed: () => _add(minutes),
              child: Text(reminderWords(minutes, timeWords, allDay: allDay)),
            ),
        MenuItemButton(onPressed: () => _addOwn(context), child: const Text('Custom…')),
      ],
      builder: (context, menu, _) => EditorRow(
        icon: reminders.isEmpty ? _icon : null,
        onTap: () => menu.isOpen ? menu.close() : menu.open(),
        child: Text(
          byEmail ? 'Add an email reminder' : 'Add a reminder',
          style: TextStyle(color: context.palette.soft),
        ),
      ),
    );
  }
}

/// The reminders of an event, on the person's devices and by email.
typedef ChosenReminders = ({List<int> onDevices, List<int> byEmail});

/// Asks for the reminders of an event. Returns null when the person goes back.
Future<ChosenReminders?> askReminders(
  BuildContext context,
  ChosenReminders reminders, {
  required bool allDay,
  required bool sendsEmail,
  required TimeWords timeWords,
}) {
  var (:onDevices, :byEmail) = reminders;
  return showDialog<ChosenReminders>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: context.palette.bg,
      title: const Text('Your reminders'),
      content: SizedBox(
        width: 360,
        child: StatefulBuilder(
          builder: (context, setState) => SingleChildScrollView(
            child: Column(
              children: [
                ReminderRows(
                  reminders: onDevices,
                  allDay: allDay,
                  timeWords: timeWords,
                  onChanged: (changed) => setState(() => onDevices = changed),
                ),
                if (sendsEmail)
                  ReminderRows(
                    reminders: byEmail,
                    allDay: allDay,
                    timeWords: timeWords,
                    byEmail: true,
                    onChanged: (changed) => setState(() => byEmail = changed),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.of(context).pop((onDevices: onDevices, byEmail: byEmail)),
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

/// Asks for any number of minutes, hours, days or weeks. For an all-day event it
/// asks for a number of days and a time.
class _OwnReminder extends StatefulWidget {
  const _OwnReminder({required this.allDay, required this.timeWords});

  final bool allDay;
  final TimeWords timeWords;

  @override
  State<_OwnReminder> createState() => _OwnReminderState();
}

class _OwnReminderState extends State<_OwnReminder> {
  static const _minutesInADay = 24 * 60;
  static const _mostMinutes = 28 * _minutesInADay;
  static const _units = {
    1: 'minutes',
    60: 'hours',
    _minutesInADay: 'days',
    7 * _minutesInADay: 'weeks',
  };

  final _count = TextEditingController(text: '1');
  int _unit = _minutesInADay;
  TimeOfDay _time = const TimeOfDay(hour: 9, minute: 0);

  @override
  void dispose() {
    _count.dispose();
    super.dispose();
  }

  /// Null when what is typed can't be a reminder.
  int? get _minutes {
    final count = int.tryParse(_count.text);
    if (count == null || count < 0) return null;
    var minutes = count * _unit;
    if (widget.allDay) minutes -= _time.hour * 60 + _time.minute;
    return minutes > _mostMinutes ? null : minutes;
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: _time,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: widget.timeWords.uses24Hours),
        child: child!,
      ),
    );
    if (time != null) setState(() => _time = time);
  }

  @override
  Widget build(BuildContext context) {
    final minutes = _minutes;
    return AlertDialog(
      backgroundColor: context.palette.bg,
      title: const Text('Remind me'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 72,
                child: TextField(
                  controller: _count,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'How many'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              if (widget.allDay) const Text('days before') else _buildUnits(),
            ],
          ),
          if (widget.allDay)
            TextButton(
              onPressed: _pickTime,
              child: Text(
                'at ${widget.timeWords.time(DateTime.utc(2026, 1, 1, _time.hour, _time.minute))}',
              ),
            ),
          Text(
            minutes == null
                ? 'A reminder can come up to 4 weeks before.'
                : reminderWords(minutes, widget.timeWords, allDay: widget.allDay),
            style: TextStyle(color: context.palette.soft),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        TextButton(
          onPressed: minutes == null ? null : () => Navigator.of(context).pop(minutes),
          child: const Text('Add'),
        ),
      ],
    );
  }

  Widget _buildUnits() => MenuAnchor(
    menuChildren: [
      for (final MapEntry(key: unit, value: words) in _units.entries)
        MenuItemButton(onPressed: () => setState(() => _unit = unit), child: Text(words)),
    ],
    builder: (context, menu, _) => TextButton.icon(
      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
      iconAlignment: IconAlignment.end,
      icon: const Icon(Icons.keyboard_arrow_down, size: 18),
      label: Text('${_units[_unit]} before'),
    ),
  );
}
