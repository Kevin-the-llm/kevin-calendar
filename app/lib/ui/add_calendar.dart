// Adding a calendar: a new one, one from a link, or the holidays of a country.
// A dialog with tabs on a computer, and a list of screens on a phone.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/models.dart';
import 'calendar_screen.dart' show wideLayoutWidth;
import 'calendar_settings.dart';
import 'editor_rows.dart';
import 'event_colours.dart';
import 'list_picker.dart';
import 'look.dart';
import 'pickers.dart';
import 'setting_rows.dart';
import 'widgets.dart';

enum _Way {
  own('New calendar', Icons.add, 'For events that you make here'),
  link('From a link', Icons.link, 'Shows a calendar from somewhere else'),
  holidays('Holidays', Icons.celebration_outlined, 'The public holidays of a country'),
  household('From home', Icons.group_outlined, 'Ask someone at home to share theirs');

  const _Way(this.title, this.icon, this.description);

  final String title;
  final IconData icon;
  final String description;

  Widget buildForm(CalendarData data) => switch (this) {
    own => _OwnForm(data: data),
    link => _LinkForm(data: data),
    holidays => _HolidaysForm(data: data),
    household => _HouseholdForm(data: data),
  };
}

/// Asks what to add. Then it opens the settings of a new calendar, because
/// there is more to choose for one.
Future<void> addCalendar(BuildContext context, CalendarData data) async {
  final isWide = MediaQuery.sizeOf(context).width >= wideLayoutWidth;
  final Calendar? calendar;
  if (isWide) {
    calendar = await showDialog<Calendar>(
      context: context,
      builder: (_) => _AddDialog(data: data),
    );
  } else {
    calendar = await Navigator.of(context)
        .push(MaterialPageRoute<Calendar>(builder: (_) => _WaysScreen(data: data)));
  }
  if (calendar == null || !context.mounted) return;
  if (calendar.canChangeEvents) return openCalendarSettings(context, data, calendar);
  showMessage(context, '${calendar.name} is in your list now');
}

class _AddDialog extends StatelessWidget {
  const _AddDialog({required this.data});

  final CalendarData data;

  @override
  Widget build(BuildContext context) => Dialog(
    clipBehavior: Clip.antiAlias,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560, maxHeight: 520),
      child: DefaultTabController(
        length: _Way.values.length,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Add calendar'),
            leading: IconButton(
              tooltip: 'Close',
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
            bottom: TabBar(tabs: [for (final way in _Way.values) Tab(text: way.title)]),
          ),
          body: TabBarView(children: [for (final way in _Way.values) way.buildForm(data)]),
        ),
      ),
    ),
  );
}

class _WaysScreen extends StatelessWidget {
  const _WaysScreen({required this.data});

  final CalendarData data;

  Future<void> _open(BuildContext context, _Way way) async {
    final calendar = await Navigator.of(context).push(
      MaterialPageRoute<Calendar>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(way.title)),
          body: SafeArea(child: way.buildForm(data)),
        ),
      ),
    );
    if (calendar != null && context.mounted) Navigator.of(context).pop(calendar);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Add calendar')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          EditorCard(
            rows: [
              for (final way in _Way.values)
                EditorRow(
                  icon: way.icon,
                  onTap: () => _open(context, way),
                  trailing: const EditorIcon(Icons.chevron_right),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(way.title),
                        Text(
                          way.description,
                          style: TextStyle(fontSize: 13, color: context.palette.soft),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// What the three forms have in common: a colour, and a button that adds the
/// calendar and closes the form with it.
abstract class _AddFormState<T extends StatefulWidget> extends State<T> {
  CalendarData get data;

  late String colour = pickUnusedColour(data.calendars);
  bool _isAdding = false;

  /// Whether enough is filled in.
  bool get isComplete;

  Future<Calendar> add();

  /// What is above the colour.
  List<Widget> buildFields(BuildContext context);

  Future<void> _submit() async {
    if (!isComplete || _isAdding) return;
    setState(() => _isAdding = true);
    final calendar = await callHome(context, add);
    if (!mounted) return;
    setState(() => _isAdding = false);
    if (calendar != null) Navigator.of(context).pop(calendar);
  }

  Future<void> _changeColour() async {
    final choice = await pickColour(context, colour);
    if (choice != null && mounted) setState(() => colour = choice.colour ?? colour);
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      ...buildFields(context),
      const SizedBox(height: 16),
      EditorCard(
        rows: [
          EditorRow(
            onTap: _changeColour,
            hasMarkSpace: false,
            trailing: ColourMark(colour: colour),
            child: const Text('Colour'),
          ),
        ],
      ),
      const SizedBox(height: 24),
      Align(
        alignment: Alignment.centerLeft,
        child: AccentButton(
          label: _isAdding ? 'Adding…' : 'Add',
          onPressed: isComplete && !_isAdding ? _submit : null,
        ),
      ),
    ],
  );
}

class _OwnForm extends StatefulWidget {
  const _OwnForm({required this.data});

  final CalendarData data;

  @override
  State<_OwnForm> createState() => _OwnFormState();
}

class _OwnFormState extends _AddFormState<_OwnForm> {
  final _name = TextEditingController();

  @override
  CalendarData get data => widget.data;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  bool get isComplete => _name.text.trim().isNotEmpty;

  @override
  Future<Calendar> add() => data.createCalendar(_name.text.trim(), colour);

  @override
  List<Widget> buildFields(BuildContext context) => [
    LabeledField(label: 'Name', controller: _name, onSubmitted: (_) => _submit()),
  ];
}

class _LinkForm extends StatefulWidget {
  const _LinkForm({required this.data});

  final CalendarData data;

  @override
  State<_LinkForm> createState() => _LinkFormState();
}

class _LinkFormState extends _AddFormState<_LinkForm> {
  final _address = TextEditingController();
  final _name = TextEditingController();

  @override
  CalendarData get data => widget.data;

  @override
  void initState() {
    super.initState();
    _address.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _address.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  bool get isComplete => _address.text.trim().isNotEmpty;

  @override
  Future<Calendar> add() {
    final name = _name.text.trim();
    return data.subscribe({
      'url': _address.text.trim(),
      if (name.isNotEmpty) 'name': name,
      'colour': colour,
    });
  }

  @override
  List<Widget> buildFields(BuildContext context) => [
    LabeledField(
      label: 'Address',
      controller: _address,
      hint: 'https://',
      keyboardType: TextInputType.url,
    ),
    const SizedBox(height: 8),
    Text(
      'The iCal address of a calendar, which often ends in .ics. In Google Calendar it is the '
      '"Secret address in iCal format" in the settings of a calendar. Home reads it every few '
      'hours. Nobody can change these events here.',
      style: TextStyle(fontSize: 13, color: context.palette.soft),
    ),
    const SizedBox(height: 16),
    LabeledField(label: 'Name', controller: _name, hint: 'Its own name'),
  ];
}

class _HolidaysForm extends StatefulWidget {
  const _HolidaysForm({required this.data});

  final CalendarData data;

  @override
  State<_HolidaysForm> createState() => _HolidaysFormState();
}

class _HolidaysFormState extends _AddFormState<_HolidaysForm> {
  HolidayCountry? _country;

  /// By their codes. Null for no region, and for the country's own language.
  String? _region, _language;

  @override
  CalendarData get data => widget.data;

  @override
  bool get isComplete => _country != null;

  @override
  Future<Calendar> add() => data.subscribe({
    'holidays': {'country': _country!.code, 'region': _region, 'language': _language},
    'colour': colour,
  });

  Future<void> _pickCountry() async {
    final country = await pickFromList<HolidayCountry>(
      context,
      label: 'Country',
      load: () async => [
        for (final country in await data.api.holidayCountries())
          ListChoice(value: country, title: country.name),
      ],
    );
    if (country == null || !mounted) return;
    setState(() {
      _country = country;
      _region = null;
      _language = country.languages.firstOrNull?.code;
    });
  }

  @override
  List<Widget> buildFields(BuildContext context) {
    final country = _country;
    return [
      EditorCard(
        rows: [
          SettingRow(name: 'Country', value: country?.name ?? 'Choose', onTap: _pickCountry),
          if (country != null && country.regions.isNotEmpty)
            SettingChoice<String?>(
              name: 'Region',
              value: _region,
              choices: {
                null: 'Whole country only',
                for (final region in country.regions) region.code: region.name,
              },
              onChanged: (region) => setState(() => _region = region),
            ),
          if (country != null && country.languages.isNotEmpty)
            SettingChoice<String?>(
              name: 'Language',
              value: _language,
              choices: {for (final language in country.languages) language.code: language.name},
              onChanged: (language) => setState(() => _language = language),
            ),
        ],
      ),
    ];
  }
}

/// Asks someone at home for a calendar. They choose which one.
class _HouseholdForm extends StatefulWidget {
  const _HouseholdForm({required this.data});

  final CalendarData data;

  @override
  State<_HouseholdForm> createState() => _HouseholdFormState();
}

class _HouseholdFormState extends State<_HouseholdForm> {
  /// Null until home has answered.
  List<Person>? _household;

  /// The ids of those who were asked just now.
  final _askedIds = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final me = await callHome(context, widget.data.api.me);
    if (me != null && mounted) setState(() => _household = me.household);
  }

  Future<void> _ask(Person person) async {
    final isAsked = await callHome(context, () async {
      await widget.data.api.askToShare(person.id);
      return true;
    });
    if (isAsked != null && mounted) setState(() => _askedIds.add(person.id));
  }

  /// What the person already has from someone, in words.
  String _detailsOf(Person person) {
    if (_askedIds.contains(person.id)) return 'Asked. The calendar comes when they share it.';
    final names = [
      for (final calendar in widget.data.otherCalendars)
        if (calendar.owner.id == person.id) calendar.name,
    ];
    return names.isEmpty ? 'Shares nothing with you yet' : 'In your list: ${names.join(', ')}';
  }

  @override
  Widget build(BuildContext context) {
    final household = _household;
    if (household == null) return const SizedBox.shrink();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (household.isEmpty)
          const Text('Nobody else at home has signed in yet.')
        else
          EditorCard(rows: [for (final person in household) _buildPerson(person)]),
      ],
    );
  }

  Widget _buildPerson(Person person) => EditorRow(
    icon: Icons.person_outline,
    trailing: TextButton(
      onPressed: _askedIds.contains(person.id) ? null : () => _ask(person),
      child: const Text('Ask'),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Text(person.name), SmallText(_detailsOf(person))],
      ),
    ),
  );
}

/// The first colour that no other calendar has, so that they can be told apart.
String pickUnusedColour(List<Calendar> calendars) {
  final usedColours = {for (final calendar in calendars) calendar.colour};
  for (final colour in lightEventColours.keys) {
    if (!usedColours.contains(colour)) return colour;
  }
  return lightEventColours.keys.first;
}
