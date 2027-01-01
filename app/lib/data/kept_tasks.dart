import 'calendar_api.dart';
import 'days.dart';
import 'home_http.dart';
import 'kept_months.dart';
import 'models.dart';

/// The open tasks from Kevin Tasks, in the months that a screen showed. Only in
/// memory: Kevin Tasks has them, and the calendar can do without.
class KeptTasks {
  KeptTasks(this._api);

  final CalendarApi _api;
  final _tasksByMonth = <DateTime, List<DayTask>>{};

  /// The months that need no new call.
  final _freshMonths = <DateTime>{};

  /// Null until home said it, and again when it is time for a new try.
  bool? _isOn;

  /// Whether home lets this app add, finish and move tasks.
  bool canChange = false;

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
      canChange = answer.canChange;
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

  /// Shows [task] on its day at once. The next [load] says the rest.
  void put(DayTask task) {
    remove(task.id);
    _tasksByMonth[monthOf(task.day)]?.add(task);
  }

  void remove(String taskId) {
    for (final tasks in _tasksByMonth.values) {
      tasks.removeWhere((task) => task.id == taskId);
    }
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
