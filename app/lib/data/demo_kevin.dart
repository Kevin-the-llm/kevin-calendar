// What Kevin says in the demo, which has no model. The ready-made questions get
// answers that fit the demo's events.
import 'days.dart';
import 'kevin.dart';
import 'models.dart';

const sumUpMyDay = 'Sum up my day';
const sumUpMyWeek = 'Sum up my week';
const whenAmIFree = 'When am I next free for two hours?';

const _twoHours = Duration(hours: 2);

/// Reads the sentence that the demo suggests. Of others it only takes the words.
KevinDraft readDemoSentence(String sentence, DateTime today) {
  if (sentence.toLowerCase().contains('dinner with sam')) {
    final daysToFriday = (DateTime.friday - today.weekday - 1) % 7 + 1;
    final friday = writeDay(addDays(today, daysToFriday));
    return KevinDraft(
      title: 'Dinner with Sam',
      allDay: false,
      start: '${friday}T19:00',
      end: '${friday}T20:00',
      location: "Luigi's",
      unsure: const {DraftPart.end},
    );
  }
  final tomorrow = writeDay(addDays(today, 1));
  return KevinDraft(
    title: sentence,
    allDay: false,
    start: '${tomorrow}T12:00',
    end: '${tomorrow}T13:00',
    unsure: const {DraftPart.day, DraftPart.start, DraftPart.end},
  );
}

/// One event of the demo with its time on the person's clock.
typedef DemoTime = ({Instance instance, DateTime start, DateTime end});

/// Answers a ready-made question. [times] are the events from today on, the
/// first one first.
KevinAnswer answerInDemo(String question, List<DemoTime> times, DateTime now) {
  final today = dayOf(now);
  switch (question.trim()) {
    case sumUpMyDay:
      return _listEvents('Today you have', times, today, addDays(today, 1));
    case sumUpMyWeek:
      return _listEvents('In the next 7 days you have', times, today, addDays(today, 7));
    case whenAmIFree:
      return _findTwoFreeHours(times, now);
  }
  return const KevinAnswer(
    answer: 'This is the demo, so I only know the answers to the questions below.',
    sources: [],
  );
}

KevinAnswer _listEvents(
  String opening,
  List<DemoTime> times,
  DateTime firstDay,
  DateTime dayAfter,
) {
  final asked = [
    for (final time in times)
      if (time.start.isBefore(dayAfter) && time.end.isAfter(firstDay)) time,
  ];
  if (asked.isEmpty) return KevinAnswer(answer: '$opening nothing.', sources: const []);
  final lines = [for (final time in asked) '- ${time.instance.title}, ${_when(time, firstDay)}'];
  return KevinAnswer(
    answer: ['$opening:', ...lines].join('\n'),
    sources: [for (final time in asked) time.instance],
  );
}

KevinAnswer _findTwoFreeHours(List<DemoTime> times, DateTime now) {
  var freeFrom = now;
  Instance? before;
  for (final time in times) {
    if (time.instance.allDay || !time.end.isAfter(freeFrom)) continue;
    if (time.start.difference(freeFrom) >= _twoHours) break;
    freeFrom = time.end;
    before = time.instance;
  }
  if (before == null) {
    return const KevinAnswer(answer: 'You are free for the next two hours.', sources: []);
  }
  final day = dayOf(freeFrom) == dayOf(now) ? 'today' : _weekday(freeFrom);
  return KevinAnswer(
    answer: 'You are free $day from ${_clock(freeFrom)}, after ${before.title}.',
    sources: [before],
  );
}

String _when(DemoTime time, DateTime today) {
  final day = dayOf(time.start) == today ? 'today' : _weekday(time.start);
  return time.instance.allDay ? day : '$day at ${_clock(time.start)}';
}

String _weekday(DateTime day) => const [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
][day.weekday - 1];

/// Like "2:30 pm".
String _clock(DateTime time) {
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final minutes = time.minute.toString().padLeft(2, '0');
  return '$hour:$minutes ${time.hour < 12 ? 'am' : 'pm'}';
}
