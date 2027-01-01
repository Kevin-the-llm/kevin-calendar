import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_api.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/data/fake_calendar_api.dart';
import 'package:kevincalendar/data/home_http.dart';
import 'package:kevincalendar/data/models.dart';

final _today = DateTime.utc(2026, 12, 25);
final _tomorrow = DateTime.utc(2026, 12, 26);

DateTime _noon() => DateTime(2026, 12, 25, 12);

/// Answers with [answer], or throws [failure].
class _TasksApi extends FakeCalendarApi {
  _TasksApi() : super(now: _noon);

  DayTasks answer = DayTasks(
    isOn: true,
    website: 'https://tasks.example.com',
    tasks: [
      DayTask(id: 'bread', title: 'Buy bread', day: _today),
      DayTask(id: 'late', title: 'Lock the door', day: _today, time: '23:45'),
    ],
  );
  Exception? failure;
  final askedMonths = <DateTime>[];

  @override
  Future<DayTasks> tasks(DateTime firstDay, DateTime dayAfter) async {
    askedMonths.add(firstDay);
    final failure = this.failure;
    if (failure != null) throw failure;
    return answer;
  }
}

void main() {
  late _TasksApi api;
  late CalendarData data;

  setUp(() {
    api = _TasksApi();
    data = CalendarData(api, onSignInNeeded: () => fail('asked to sign in'), now: _noon);
    addTearDown(data.dispose);
  });

  /// The tasks of today, once everything is loaded.
  Future<List<CalendarEntry>> showToday() async {
    await data.start();
    await data.show(_today, _tomorrow);
    await pumpEventQueue();
    return _tasksOf(data);
  }

  test('a task without a time is above the hours', () async {
    final bread = (await showToday()).first;

    expect(
      (bread.title, bread.isLong, bread.start, bread.end),
      ('Buy bread', true, _today, _tomorrow),
    );
  });

  test('a task with a time stays on its day', () async {
    final late = (await showToday()).last;

    expect(late.isLong, isFalse);
    expect(late.start, DateTime.utc(2026, 12, 25, 23, 45));
    expect(late.end, _tomorrow);
  });

  test('nobody can change a task here', () async {
    final tasks = await showToday();

    expect(tasks.where((task) => task.canChange), isEmpty);
  });

  test('a home without Kevin Tasks shows none and is asked once', () async {
    api.answer = const DayTasks(isOn: false);

    expect(await showToday(), isEmpty);
    expect(data.hasTasks, isFalse);
    final askedCount = api.askedMonths.length;
    await data.show(_today, DateTime.utc(2027, 3));
    expect(api.askedMonths, hasLength(askedCount));
  });

  test('an older server without the call changes nothing', () async {
    api.failure = const CalendarRefused('not found');

    expect(await showToday(), isEmpty);
    expect(data.hasTasks, isFalse);
    expect(data.cantReachHome, isFalse);
  });

  test('away from home the tasks stay as they were', () async {
    await showToday();
    api.failure = const NotHome();
    await data.refresh();
    await pumpEventQueue();

    expect(_tasksOf(data), hasLength(2));
    expect(data.hasTasks, isTrue);
  });

  test('a refresh takes a finished task away', () async {
    await showToday();
    api.answer = const DayTasks(isOn: true);
    await data.refresh();
    await pumpEventQueue();

    expect(_tasksOf(data), isEmpty);
  });

  test('each month is asked for once', () async {
    await showToday();
    api.askedMonths.clear();
    await data.show(_today, DateTime.utc(2027, 1, 5));
    await pumpEventQueue();

    expect(api.askedMonths, [DateTime.utc(2027)]);
  });

  test('the switch hides them, and home keeps that', () async {
    await showToday();
    await data.setShowsTasks(false);

    expect(_tasksOf(data), isEmpty);
    expect(data.hasTasks, isTrue);
    expect(data.settings.showTasks, isFalse);
  });

  test('a task never reminds here', () async {
    await showToday();
    final reminders = data.remindersBetween(_today, DateTime.utc(2026, 12, 27))!;

    expect(reminders.where((reminder) => reminder.entry.title == 'Lock the door'), isEmpty);
  });
}

List<CalendarEntry> _tasksOf(CalendarData data) =>
    data.entriesBetween(_today, _tomorrow).where((entry) => entry.isTask).toList();
