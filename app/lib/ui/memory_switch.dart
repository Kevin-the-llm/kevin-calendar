import 'package:material_ui/material_ui.dart';

import '../data/calendar_api.dart';
import '../data/kevin.dart';
import 'editor_rows.dart';
import 'setting_rows.dart';
import 'widgets.dart';

/// Whether Kevin remembers things from the person's events. It shows nothing
/// for a server that can't do it, or while home can't be reached.
class MemorySwitch extends StatefulWidget {
  const MemorySwitch({super.key, required this.api});

  final CalendarApi api;

  @override
  State<MemorySwitch> createState() => _MemorySwitchState();
}

class _MemorySwitchState extends State<MemorySwitch> {
  /// Null until it is known.
  KevinMemory? _memory;

  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      final memory = await widget.api.kevinMemory();
      if (mounted) setState(() => _memory = memory);
    } on Exception {
      // Nobody asked for this, and the rest of the settings still work.
    }
  }

  Future<void> _change(bool isOn) async {
    if (_isSaving) return;
    _isSaving = true;
    final memory = await callHome(context, () => widget.api.changeKevinMemory(isOn));
    _isSaving = false;
    if (memory != null && mounted) setState(() => _memory = memory);
  }

  @override
  Widget build(BuildContext context) {
    final memory = _memory;
    if (memory == null || !memory.isAvailable) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SettingsHeading('What Kevin remembers'),
        EditorCard(
          rows: [
            EditorSwitch(
              label: "Kevin's memory",
              value: memory.isOn,
              hasMarkSpace: false,
              onChanged: _change,
            ),
          ],
        ),
        const SizedBox(height: 8),
        const SmallText(
          'Kevin reads your coming events on your home server, remembers what matters, and '
          'reminds you in the Kevin app of what to bring or prepare. There he can also look up '
          'your events when you ask.',
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}
