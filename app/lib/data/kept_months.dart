import 'days.dart';
import 'models.dart';

/// What happens in the months that the app has. An event over the end of a
/// month is in both months.
class KeptMonths {
  final _instancesByMonth = <DateTime, List<Instance>>{};

  /// The months that changed since the last [takeChanged].
  final _changed = <DateTime>{};

  Iterable<DateTime> get months => _instancesByMonth.keys;

  bool has(DateTime month) => _instancesByMonth.containsKey(month);

  List<Instance> of(DateTime month) => _instancesByMonth[month] ?? const [];

  /// Keeps everything that happens from [firstMonth] until before [monthAfter].
  void put(DateTime firstMonth, DateTime monthAfter, List<Instance> instances) {
    for (final month in listMonths(firstMonth, monthAfter)) {
      _instancesByMonth[month] = instances.where((instance) => _isIn(month, instance)).toList();
      _changed.add(month);
    }
  }

  /// Takes the events named in [eventIds] out of every month, and puts
  /// [instances] in.
  void replace(Set<String> eventIds, List<Instance> instances) {
    if (eventIds.isEmpty) return;
    for (final month in months) {
      final kept = _instancesByMonth[month]!;
      final others = kept.where((instance) => !eventIds.contains(instance.eventId)).toList();
      final added = instances.where((instance) => _isIn(month, instance)).toList();
      if (others.length == kept.length && added.isEmpty) continue;
      _instancesByMonth[month] = [...others, ...added];
      _changed.add(month);
    }
  }

  void removeWhere(bool Function(DateTime month) test) =>
      _instancesByMonth.removeWhere((month, _) => test(month));

  /// What happens from [firstDay] until before [dayAfter], each once.
  Iterable<Instance> between(DateTime firstDay, DateTime dayAfter) sync* {
    final seen = <(String, DateTime)>{};
    for (final month in listMonths(firstDay, dayAfter)) {
      for (final instance in of(month)) {
        if (seen.add((instance.eventId, instance.start))) yield instance;
      }
    }
  }

  /// The months to save again.
  Set<DateTime> takeChanged() {
    final changed = _changed.where(has).toSet();
    _changed.clear();
    return changed;
  }

  bool _isIn(DateTime month, Instance instance) {
    // A day more on both sides, because the instances are in UTC.
    final startsTooLate = instance.start.isAfter(addDays(addMonths(month, 1), 1));
    final endsTooEarly = instance.end.isBefore(addDays(month, -1));
    return !startsTooLate && !endsTooEarly;
  }
}

/// The first days of the months from [firstDay] until before [dayAfter].
List<DateTime> listMonths(DateTime firstDay, DateTime dayAfter) {
  final months = <DateTime>[];
  for (var month = monthOf(firstDay); month.isBefore(dayAfter); month = addMonths(month, 1)) {
    months.add(month);
  }
  return months;
}
