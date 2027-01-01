import 'package:material_ui/material_ui.dart';

import '../data/calendar_data.dart';
import '../platform/device_zone.dart';
import 'banner_question.dart';
import 'dates.dart';
import 'widgets.dart';

/// Asks whether the calendar should go to the zone that the device is in, and
/// otherwise shows [child].
class TravelQuestion extends StatefulWidget {
  const TravelQuestion({super.key, required this.data, required this.child});

  final CalendarData data;
  final Widget child;

  @override
  State<TravelQuestion> createState() => _TravelQuestionState();
}

class _TravelQuestionState extends State<TravelQuestion> {
  DeviceZone? _deviceZone;
  String? _declinedZone;

  /// The device can have travelled while nobody looked at the app.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _readZone);
    _readZone();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _readZone() async {
    final DeviceZone? deviceZone;
    String? declinedZone;
    try {
      deviceZone = await deviceZones.read();
      declinedZone = await deviceZones.readDeclined();
      // Back home, so the next trip there is a new one.
      if (declinedZone != null && deviceZone?.name == widget.data.settings.timeZone) {
        declinedZone = null;
        await deviceZones.writeDeclined(null);
      }
    } on Exception {
      // Nobody has to know: the person can still change it in the settings.
      return;
    }
    if (!mounted) return;
    setState(() {
      _deviceZone = deviceZone;
      _declinedZone = declinedZone;
    });
  }

  /// The device's zone when it is worth asking about, and else null.
  String? get _newZone {
    final deviceZone = _deviceZone, calendarOffset = widget.data.zoneOffsetNow;
    if (deviceZone == null || calendarOffset == null) return null;
    // Without a city, like "UTC" or "Etc/UTC", the device doesn't know where it is.
    final hasCity = deviceZone.name.contains('/') && !deviceZone.name.startsWith('Etc/');
    if (!hasCity) return null;
    // Two zones with the same time look the same in the calendar.
    if (deviceZone.offset == calendarOffset) return null;
    return deviceZone.name == _declinedZone ? null : deviceZone.name;
  }

  Future<void> _decline(String zone) async {
    setState(() => _declinedZone = zone);
    await deviceZones.writeDeclined(zone);
  }

  @override
  Widget build(BuildContext context) {
    final newZone = _newZone;
    if (newZone == null) return widget.child;
    final oldZone = widget.data.settings.timeZone;
    return BannerQuestion(
      words:
          'This device is on ${zoneWords(newZone)} time. '
          'Your calendar is on ${zoneWords(oldZone)} time.',
      yes: 'Use ${zoneWords(newZone)} time',
      onYes: () => callHome(context, () => widget.data.changeSettings({'time_zone': newZone})),
      onNo: () => _decline(newZone),
    );
  }
}
