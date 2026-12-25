import 'models.dart';

/// Turns UTC moments into the clock times of one zone. The service sends the
/// offsets, because Dart has no zone database.
class ZoneClock {
  const ZoneClock(this.offsets);

  /// The earliest first, and never empty.
  final List<ZoneOffset> offsets;

  /// What a clock in the zone shows at [moment]. See days.dart.
  DateTime clockTimeAt(DateTime moment) {
    var minutes = offsets.first.minutes;
    for (final offset in offsets) {
      if (offset.from.isAfter(moment)) break;
      minutes = offset.minutes;
    }
    return moment.toUtc().add(Duration(minutes: minutes));
  }
}
