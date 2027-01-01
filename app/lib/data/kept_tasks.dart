import 'calendar_api.dart';
import 'days.dart';
import 'event_draft.dart';
import 'home_http.dart';
import 'kept_months.dart';
import 'models.dart';

/// The open tasks from Kevin Tasks, in the months that a screen showed. Only in
/// memory: Kevin Tasks has them, and the calendar can do without. A change needs
/// home, and is never kept for later.
class KeptTasks {
  KeptTasks(this._api);

  final CalendarApi _api;
  final _tasksByMonth = <DateTime, List<DayTask>>{};

  /// The months that need no new call.
  final _freshMonths = <DateTime>{};

  /// Null until home said it, and again when it is time for a new try.
  bool? _isOn;

  /// Where a browser opens Kevin Tasks. Null when home doesn't know it.
  String? website;

  /// Goes up with each load, so that an old one can stop.
  int _loadCount = 0;

  /// Whether this home has Kevin Tasks.
  bool get isOn => _isOn ?? false;

  /// The next [load] asks for everything again. The old tasks stay until then.
  void expire() {
    _freshMonths.clear();
    if (!isOn) _isOn = null;
  }

  /// Loads the months of these days that aren't fresh. Never throws: a calendar
  /// without its tasks is still a calendar.
  Future<void> load(DateTime firstDay, DateTime dayAfter) async {
    final loadNumber = ++_loadCount;
    for (final month in listMonths(firstDay, dayAfter)) {
      if (_isOn == false) return;
      if (_freshMonths.contains(month)) continue;
      final answer = await _ask(month);
      if (answer == null || loadNumber != _loadCount) return;
      _isOn = answer.isOn;
      website = answer.website;
      _tasksByMonth[month] = [...answer.tasks];
      _freshMonths.add(month);
    }
  }

  /// Null when home can't be reached, which says nothing about the tasks.
  Future<DayTasks?> _ask(DateTime month) async {
    try {
      return await _api.tasks(month, addMonths(month, 1));
    } on NotHome {
      return null;
    } on SignInAgain {
      return null;
    } on CalendarRefused {
      // An older server doesn't know this call.
      return const DayTasks(isOn: false);
    }
  }

  /// Makes a task, and shows it at once.
  Future<void> add(
    String title,
    DateTime day, {
    String? time,
    String notes = '',
    required String key,
  }) async {
    final task = await _api.addTask(title, day, time: time, notes: notes, key: key);
    _tasksByMonth.putIfAbsent(monthOf(task.day), () => []).add(task);
  }

  /// Finishes a task, and takes it away at once. Returns the id to reopen it.
  Future<String> finish(DayTask task) async {
    final finishedId = await _api.finishTask(task.id, task.day, key: newEventId());
    _tasksByMonth[monthOf(task.day)]?.removeWhere((it) => it.id == task.id);
    return finishedId;
  }

  /// The tasks from [firstDay] until before [dayAfter].
  List<DayTask> between(DateTime firstDay, DateTime dayAfter) {
    if (!isOn) return const [];
    final found = <DayTask>[];
    for (final month in listMonths(firstDay, dayAfter)) {
      for (final task in _tasksByMonth[month] ?? const <DayTask>[]) {
        final isInDays = !task.day.isBefore(firstDay) && task.day.isBefore(dayAfter);
        if (isInDays) found.add(task);
      }
    }
    return found;
  }
}
