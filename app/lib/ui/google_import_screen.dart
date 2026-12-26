// The import from Google. It starts by itself: the tap that opens it was the
// only one that it needs.
import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../data/fake_calendar_api.dart';
import '../data/google_import.dart';
import '../platform/google_access.dart';
import 'add_calendar.dart';
import 'import_screen.dart';
import 'look.dart';
import 'widgets.dart';

const googleAccessFailedWords =
    "Google's sign-in didn't work. It needs Google Play services on this phone, and a Kevin "
    'Calendar that is registered with Google.';

/// The demo never asks the real Google.
GoogleAccess googleAccessFor(CalendarData data) =>
    data.api is FakeCalendarApi ? const DemoGoogleAccess() : googleAccess;

Future<void> openGoogleImport(BuildContext context, CalendarData data) =>
    openImportView(context, GoogleImportView(data: data, access: googleAccessFor(data)));

class GoogleImportView extends StatefulWidget {
  const GoogleImportView({super.key, required this.data, required this.access});

  final CalendarData data;
  final GoogleAccess access;

  @override
  State<GoogleImportView> createState() => _GoogleImportViewState();
}

class _GoogleImportViewState extends State<GoogleImportView> {
  late final _import = GoogleImport(widget.data, widget.access, pickColour: pickUnusedColour);

  bool _isBusy = true;

  @override
  void initState() {
    super.initState();
    // Not before the first frame, because it can show a message.
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  @override
  void dispose() {
    _import.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    if (!mounted) return;
    setState(() => _isBusy = true);
    bool? isAllowed;
    try {
      isAllowed = await callHome(context, _import.run);
    } on GoogleAccessFailed {
      if (mounted) showMessage(context, googleAccessFailedWords);
    }
    if (!mounted) return;
    if (isAllowed == false) return Navigator.of(context).pop();
    setState(() => _isBusy = false);
  }

  @override
  Widget build(BuildContext context) =>
      ImportFrame(title: 'Import from Google', listenable: _import, buildStep: _buildStep);

  List<Widget> _buildStep(BuildContext context) {
    final report = _import.report;
    if (report != null) return buildImportReport(context, report);
    if (_isBusy) return [_buildProgress()];
    return [
      Text(
        'Not everything came in. What did is kept, and trying again adds nothing twice.',
        style: TextStyle(fontSize: 15, color: context.palette.soft),
      ),
      const SizedBox(height: 24),
      Align(
        alignment: Alignment.centerLeft,
        child: AccentButton(label: 'Try again', onPressed: _run),
      ),
    ];
  }

  Widget _buildProgress() {
    final current = _import.current;
    final words = current == null ? 'Asking Google' : 'Bringing in ${current.name}';
    return ImportProgress(words, share: _import.currentShare);
  }
}
