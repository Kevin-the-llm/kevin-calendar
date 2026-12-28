import 'days.dart';
import 'models.dart';

/// The demo's open tasks, as Kevin Tasks would give them.
List<DayTask> demoTasksAround(DateTime today) => [
  DayTask(id: 'demo-books', title: 'Return library books', day: today),
  DayTask(id: 'demo-bins', title: 'Put the bins out', day: today, time: '21:30'),
  DayTask(id: 'demo-form', title: 'Send the school form', day: addDays(today, 3), time: '08:00'),
];
