// Who has a calendar, in its settings.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/models.dart';
import 'editor_rows.dart';
import 'share_dialog.dart';
import 'widgets.dart';

const _everyone = Person(id: everyoneId, name: 'Everyone at home');

/// For someone who may share the calendar.
class SharingCard extends StatefulWidget {
  const SharingCard({super.key, required this.data, required this.calendar});

  final CalendarData data;
  final Calendar calendar;

  @override
  State<SharingCard> createState() => _SharingCardState();
}

class _SharingCardState extends State<SharingCard> {
  /// Null until home has answered.
  Shares? _shares;
  List<Person> _household = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = widget.data.api;
    await callHome(context, () async {
      final me = await api.me();
      final shares = await api.shares(widget.calendar.id);
      if (!mounted) return;
      setState(() {
        _household = me.household;
        _shares = shares;
      });
    });
  }

  Future<void> _change(List<Person> people, {Role? currentRole}) async {
    final choice = await askWhatToShare(
      context,
      calendars: [widget.calendar],
      people: people,
      currentRole: currentRole,
    );
    if (choice == null || !mounted) return;
    final shares = await callHome(
      context,
      () => widget.data.share(widget.calendar, choice.person, choice.role),
    );
    if (shares != null && mounted) setState(() => _shares = shares);
  }

  @override
  Widget build(BuildContext context) {
    final shares = _shares;
    if (shares == null) {
      return const EditorCard(
        rows: [EditorRow(icon: Icons.group_outlined, child: Text('…'))],
      );
    }
    final everyoneRole = shares.everyone;
    return EditorCard(
      rows: [
        for (final share in shares.shares) _buildShare(share.person, share.role),
        if (everyoneRole != null)
          _buildShare(_everyone, everyoneRole, words: 'Everyone who signs in later'),
        _buildAdd(shares),
      ],
    );
  }

  Widget _buildShare(Person person, Role role, {String? words}) {
    final isOwner = role == Role.owner;
    return EditorRow(
      icon: person == _everyone ? Icons.group_outlined : Icons.person_outline,
      onTap: isOwner ? null : () => _change([person], currentRole: role),
      trailing: isOwner ? null : const EditorIcon(Icons.keyboard_arrow_down),
      child: _TwoLines(title: words ?? person.name, details: roleWords(role)),
    );
  }

  Widget _buildAdd(Shares shares) {
    final sharedIds = {for (final share in shares.shares) share.person.id};
    final others = [
      for (final person in _household)
        if (!sharedIds.contains(person.id)) person,
      if (shares.everyone == null) _everyone,
    ];
    return EditorRow(
      icon: Icons.person_add_outlined,
      onTap: others.isEmpty ? null : () => _change(others),
      child: Text(others.isEmpty ? 'Everyone at home has it' : 'Share with someone'),
    );
  }
}

/// For someone else's calendar: whose it is, and what this person may do.
class SharedByCard extends StatelessWidget {
  const SharedByCard({super.key, required this.calendar});

  final Calendar calendar;

  @override
  Widget build(BuildContext context) => EditorCard(
    rows: [
      EditorRow(
        icon: Icons.person_outline,
        child: _TwoLines(
          title: 'From ${calendar.owner.name}',
          details: 'You can: ${roleWords(calendar.role).toLowerCase()}',
        ),
      ),
    ],
  );
}

class _TwoLines extends StatelessWidget {
  const _TwoLines({required this.title, required this.details});

  final String title, details;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Text(title), SmallText(details)],
    ),
  );
}
