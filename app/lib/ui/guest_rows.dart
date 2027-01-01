// Who is invited, in the editor.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/models.dart';
import 'editor_rows.dart';
import 'look.dart';
import 'widgets.dart';

/// The guests of an event, and a field for one more.
class GuestRows extends StatefulWidget {
  const GuestRows({
    super.key,
    required this.data,
    required this.guests,
    required this.controller,
    required this.onChanged,
    required this.onFindTime,
  });

  final CalendarData data;
  final List<Guest> guests;

  /// What is typed for the next guest.
  final TextEditingController controller;
  final ValueChanged<List<Guest>> onChanged;

  /// Null while there is no time to find.
  final VoidCallback? onFindTime;

  @override
  State<GuestRows> createState() => _GuestRowsState();
}

class _GuestRowsState extends State<GuestRows> {
  final _focus = FocusNode();
  List<Guest> _people = const [];

  @override
  void initState() {
    super.initState();
    _loadPeople();
  }

  Future<void> _loadPeople() async {
    final people = await widget.data.listPeople();
    if (mounted) _people = people;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _add(Guest guest) {
    widget.controller.clear();
    widget.onChanged(addGuest(widget.guests, guest));
  }

  void _addTyped() {
    final text = widget.controller.text;
    if (text.trim().isEmpty) return;
    final guest = readGuest(text) ?? _findPeople(text).firstOrNull;
    if (guest == null) {
      showMessage(context, 'Type a whole email address, or pick someone from the list.');
      return;
    }
    _add(guest);
    _focus.requestFocus();
  }

  void _remove(Guest guest) =>
      widget.onChanged(widget.guests.where((it) => it.address != guest.address).toList());

  void _toggleOptional(Guest guest) {
    final guests = <Guest>[];
    for (final it in widget.guests) {
      guests.add(it.address == guest.address ? it.withOptional(!it.isOptional) : it);
    }
    widget.onChanged(guests);
  }

  /// The people whose name or address starts like [text], without the guests.
  Iterable<Guest> _findPeople(String text) {
    final start = text.trim().toLowerCase();
    if (start.isEmpty) return const [];
    final addresses = {for (final guest in widget.guests) guest.address};
    return _people.where((person) {
      if (addresses.contains(person.address)) return false;
      final words = [person.address, ...person.name.toLowerCase().split(' ')];
      return words.any((word) => word.startsWith(start));
    });
  }

  @override
  Widget build(BuildContext context) {
    final onFindTime = widget.onFindTime;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildField(),
        for (final guest in widget.guests) _buildGuest(guest),
        if (onFindTime != null)
          EditorRow(
            onTap: onFindTime,
            child: Text(
              'Find a time',
              style: TextStyle(color: context.palette.accent, fontWeight: FontWeight.w700),
            ),
          ),
      ],
    );
  }

  Widget _buildField() => RawAutocomplete<Guest>(
    textEditingController: widget.controller,
    focusNode: _focus,
    displayStringForOption: (person) => person.address,
    optionsBuilder: (value) => _findPeople(value.text),
    onSelected: _add,
    optionsViewBuilder: (context, onSelected, people) =>
        _PeopleMenu(people: people, onSelected: onSelected),
    fieldViewBuilder: (context, controller, focusNode, _) => EditorRow(
      icon: Icons.people_outline,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        keyboardType: TextInputType.emailAddress,
        autocorrect: false,
        onSubmitted: (_) => _addTyped(),
        // Goes on with the next guest.
        onEditingComplete: () {},
        style: const TextStyle(fontSize: 15),
        decoration: InputDecoration(
          hintText: 'Add guests',
          hintStyle: TextStyle(color: context.palette.soft),
          border: InputBorder.none,
        ),
      ),
    ),
  );

  Widget _buildGuest(Guest guest) => EditorRow(
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextButton(
          onPressed: () => _toggleOptional(guest),
          child: Text(
            guest.isOptional ? 'Optional' : 'Needed',
            semanticsLabel: '${guest.shownName} is ${guest.isOptional ? 'optional' : 'needed'}',
          ),
        ),
        IconButton(
          tooltip: 'Remove ${guest.shownName}',
          icon: const Icon(Icons.close, size: 18),
          onPressed: () => _remove(guest),
        ),
      ],
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(guest.shownName, overflow: TextOverflow.ellipsis),
          if (guest.name.isNotEmpty) SmallText(guest.address),
        ],
      ),
    ),
  );
}

/// Returns [guests] with [guest] at the end, unless they are there already.
List<Guest> addGuest(List<Guest> guests, Guest guest) {
  final isThere = guests.any((it) => it.address == guest.address);
  return isThere ? guests : [...guests, guest];
}

/// The people that fit what is typed, under the field.
class _PeopleMenu extends StatelessWidget {
  const _PeopleMenu({required this.people, required this.onSelected});

  final Iterable<Guest> people;
  final ValueChanged<Guest> onSelected;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: Material(
      color: context.palette.card,
      elevation: 6,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360, maxHeight: 260),
        child: ListView(
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          children: [
            for (final person in people)
              ListTile(
                title: Text(person.shownName),
                subtitle: person.name.isEmpty ? null : Text(person.address),
                onTap: () => onSelected(person),
              ),
          ],
        ),
      ),
    ),
  );
}
