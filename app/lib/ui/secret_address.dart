// The secret address at which other apps can read a calendar.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/models.dart';
import 'editor_rows.dart';
import 'look.dart';
import 'pickers.dart';
import 'widgets.dart';

class SecretAddressCard extends StatefulWidget {
  const SecretAddressCard({super.key, required this.data, required this.calendar});

  final CalendarData data;
  final Calendar calendar;

  @override
  State<SecretAddressCard> createState() => _SecretAddressCardState();
}

class _SecretAddressCardState extends State<SecretAddressCard> {
  /// Home keeps no copy, so it is only here until this screen closes.
  String? _address;

  Future<void> _make() async {
    final address = await callHome(context, () => widget.data.makeSecretAddress(widget.calendar));
    if (address != null && mounted) setState(() => _address = address);
  }

  Future<void> _reset() async {
    final resets = await askYesOrNo(
      context,
      question: 'Make a new address? Apps with the old one stop seeing this calendar.',
      yes: 'Make a new one',
      no: 'Keep it',
    );
    if (resets && mounted) await _make();
  }

  Future<void> _remove() async {
    final removes = await askYesOrNo(
      context,
      question: 'Remove the address? Apps that use it stop seeing this calendar.',
      yes: 'Remove',
      no: 'Keep it',
    );
    if (!removes || !mounted) return;
    await callHome(context, () => widget.data.removeSecretAddress(widget.calendar));
    if (mounted) setState(() => _address = null);
  }

  Future<void> _copy(String address) async {
    await Clipboard.setData(ClipboardData(text: address));
    if (mounted) showMessage(context, 'Copied');
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.calendar.hasSecretAddress) {
      return EditorCard(
        rows: [
          EditorRow(
            icon: Icons.key_outlined,
            onTap: _make,
            child: _buildWords(
              'Make a secret address',
              'Other apps on your home network can show this calendar with it.',
            ),
          ),
        ],
      );
    }
    final address = _address;
    return EditorCard(
      rows: [
        if (address == null)
          EditorRow(
            icon: Icons.key_outlined,
            child: _buildWords(
              'It has a secret address',
              'It was shown once, when it was made. Reset it to get a new one.',
            ),
          )
        else
          EditorRow(
            icon: Icons.key_outlined,
            trailing: IconButton(
              tooltip: 'Copy',
              icon: const EditorIcon(Icons.copy_outlined),
              onPressed: () => _copy(address),
            ),
            child: _buildWords(
              address,
              'Copy it now, because it is not shown again. Whoever has it can read this calendar.',
            ),
          ),
        EditorRow(icon: Icons.refresh, onTap: _reset, child: const Text('Reset the address')),
        EditorRow(icon: Icons.close, onTap: _remove, child: const Text('Remove the address')),
      ],
    );
  }

  Widget _buildWords(String title, String description) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title),
        Text(description, style: TextStyle(fontSize: 13, color: context.palette.soft)),
      ],
    ),
  );
}
