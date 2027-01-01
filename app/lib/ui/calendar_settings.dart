// The settings of one calendar.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/models.dart';
import 'dates.dart';
import 'editor_rows.dart';
import 'export.dart';
import 'look.dart';
import 'pickers.dart';
import 'reminder_rows.dart';
import 'secret_address.dart';
import 'setting_rows.dart';
import 'sharing_card.dart';
import 'subscription_card.dart';
import 'widgets.dart';
import 'zone_picker.dart';

Future<void> openCalendarSettings(BuildContext context, CalendarData data, Calendar calendar) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CalendarSettingsScreen(data: data, calendarId: calendar.id),
      ),
    );

/// One calendar's settings. Each change is saved as it is made.
class CalendarSettingsScreen extends StatelessWidget {
  const CalendarSettingsScreen({super.key, required this.data, required this.calendarId});

  final CalendarData data;
  final String calendarId;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data,
    builder: (context, _) {
      final calendar = data.findCalendar(calendarId);
      return Scaffold(
        appBar: AppBar(title: Text(calendar?.name ?? 'Calendar')),
        body: SafeArea(
          child: calendar == null
              ? const Center(child: Text('This calendar was deleted.'))
              : _buildSettings(context, calendar),
        ),
      );
    },
  );

  Widget _buildSettings(BuildContext context, Calendar calendar) {
    final subscription = calendar.subscription;
    final canManage = calendar.role.canManage;
    final isOwner = calendar.role == Role.owner;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!isOwner) ...[SharedByCard(calendar: calendar), const SizedBox(height: 24)],
              EditorCard(
                rows: [
                  if (canManage)
                    SettingRow(
                      name: 'Name',
                      value: calendar.name,
                      onTap: () => _changeName(context, calendar),
                    ),
                  EditorRow(
                    onTap: () => _changeColour(context, calendar),
                    hasMarkSpace: false,
                    trailing: ColourMark(colour: calendar.colour),
                    child: const Text('Colour'),
                  ),
                  if (canManage)
                    SettingRow(
                      name: 'Description',
                      value: calendar.description.isEmpty ? 'None' : calendar.description,
                      onTap: () => _changeDescription(context, calendar),
                    ),
                  if (canManage && subscription == null)
                    SettingRow(
                      name: 'Time zone',
                      value: zoneWords(calendar.timeZone),
                      onTap: () => _changeZone(context, calendar),
                    ),
                ],
              ),
              if (subscription != null) ...[
                const SizedBox(height: 24),
                const SettingsHeading('Where it comes from'),
                SubscriptionCard(data: data, calendar: calendar, subscription: subscription),
              ],
              if (canManage) ...[
                const SizedBox(height: 24),
                const SettingsHeading('Sharing'),
                SharingCard(data: data, calendar: calendar),
              ],
              const SizedBox(height: 24),
              const SettingsHeading('Reminders'),
              EditorCard(rows: _buildReminders(context, calendar, allDay: false)),
              const SizedBox(height: 24),
              const SettingsHeading('Reminders for all-day events'),
              EditorCard(rows: _buildReminders(context, calendar, allDay: true)),
              if (calendar.isOwn) ...[
                const SizedBox(height: 24),
                const SettingsHeading('For other calendar apps'),
                SecretAddressCard(data: data, calendar: calendar),
              ],
              const SizedBox(height: 24),
              EditorCard(
                rows: [
                  EditorRow(
                    icon: Icons.file_download_outlined,
                    onTap: () => exportFile(context, () => data.api.exportCalendar(calendar)),
                    child: const Text('Export as a file'),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(foregroundColor: context.palette.dangerInk),
                  onPressed: () => _delete(context, calendar),
                  child: Text(calendar.isOwn ? 'Delete calendar' : 'Remove calendar'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildReminders(BuildContext context, Calendar calendar, {required bool allDay}) {
    final timeWords = TimeWords.of(data.settings.timeFormat);
    final ending = allDay ? '_all_day' : '';
    Future<void> change(String name, List<int> reminders) =>
        callHome(context, () => data.changeMyCalendar(calendar, {'$name$ending': reminders}));
    return [
      ReminderRows(
        reminders: allDay ? calendar.allDayReminders : calendar.reminders,
        allDay: allDay,
        timeWords: timeWords,
        onChanged: (reminders) => change('reminders', reminders),
      ),
      if (data.sendsEmail)
        ReminderRows(
          reminders: allDay ? calendar.allDayEmailReminders : calendar.emailReminders,
          allDay: allDay,
          timeWords: timeWords,
          byEmail: true,
          onChanged: (reminders) => change('email_reminders', reminders),
        ),
    ];
  }

  Future<void> _change(BuildContext context, Calendar calendar, String name, Object value) =>
      callHome(context, () => data.changeCalendar(calendar, {name: value}));

  Future<void> _changeName(BuildContext context, Calendar calendar) async {
    final name = await askText(context, title: 'Name', text: calendar.name, action: 'Save');
    if (name == null || name.isEmpty || !context.mounted) return;
    await _change(context, calendar, 'name', name);
  }

  Future<void> _changeDescription(BuildContext context, Calendar calendar) async {
    final description = await askText(
      context,
      title: 'Description',
      text: calendar.description,
      action: 'Save',
      isLong: true,
    );
    if (description == null || !context.mounted) return;
    await _change(context, calendar, 'description', description);
  }

  Future<void> _changeZone(BuildContext context, Calendar calendar) async {
    final zone = await pickZone(context, data, data.today);
    if (zone == null || !context.mounted) return;
    await _change(context, calendar, 'time_zone', zone);
  }

  Future<void> _changeColour(BuildContext context, Calendar calendar) async {
    final choice = await pickColour(context, calendar.colour);
    if (choice == null || !context.mounted) return;
    await callHome(context, () => data.changeMyCalendar(calendar, {'colour': choice.colour}));
  }

  Future<void> _delete(BuildContext context, Calendar calendar) async {
    final isOwn = calendar.isOwn;
    final deletes = await askYesOrNo(
      context,
      question: _removeQuestion(calendar),
      yes: isOwn ? 'Delete' : 'Remove',
      no: 'Keep it',
    );
    if (!deletes || !context.mounted) return;
    final navigator = Navigator.of(context);
    final isDeleted = await callHome(context, () async {
      if (calendar.role == Role.owner) {
        await data.deleteCalendar(calendar);
      } else {
        await data.leaveCalendar(calendar);
      }
      return true;
    });
    if (isDeleted != null) navigator.pop();
  }

  String _removeQuestion(Calendar calendar) {
    if (calendar.isOwn) {
      return 'Delete ${calendar.name} with all its events? This can not be undone.';
    }
    if (calendar.role == Role.owner) {
      return 'Remove ${calendar.name} from your list? You can add it again.';
    }
    return 'Remove ${calendar.name} from your list? '
        'To get it back, ${calendar.owner.name} has to share it again.';
  }
}
