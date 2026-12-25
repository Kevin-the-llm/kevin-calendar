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

  /// The moment that a clock in the zone shows [clockTime]. When the clocks go
  /// back it is the first of the two, and a time that they skip moves on, as on
  /// the service.
  DateTime momentAt(DateTime clockTime) {
    var before = offsets.first;
    for (final offset in offsets.skip(1)) {
      final moment = clockTime.subtract(Duration(minutes: before.minutes));
      if (moment.isBefore(offset.from)) break;
      final momentAfter = clockTime.subtract(Duration(minutes: offset.minutes));
      if (momentAfter.isBefore(offset.from)) return moment;
      before = offset;
    }
    return clockTime.subtract(Duration(minutes: before.minutes));
  }
}
