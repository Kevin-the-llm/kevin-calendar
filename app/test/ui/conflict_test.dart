// The question when someone else changed the same event.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_api.dart';
import 'package:kevincalendar/data/calendar_cache.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/data/models.dart';
import 'package:kevincalendar/data/sealed_box.dart';
import 'package:kevincalendar/ui/calendar_screen.dart';
import 'package:kevincalendar/ui/look.dart';
import 'package:material_ui/material_ui.dart';

import '../data/recording_api.dart';
import 'app_for_tests.dart';

void main() {
  late RecordingApi api;
  late CalendarData data;

  /// Opens the calendar on a phone that keeps its own copy.
  Future<void> openCalendar(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = phoneSize;
    addTearDown(tester.view.reset);
    api = RecordingApi();
    data = CalendarData(
      api,
      onSignInNeeded: () {},
      cache: CalendarCache(MemorySealedBox()),
      now: christmasNoon,
    );
    await data.start();
    await tester.pumpWidget(
      MaterialApp(
        theme: calendarTheme(Brightness.light),
        home: CalendarScreen(data: data, onSignOut: () {}),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Renames the walk. At home it is a swim by now.
  Future<void> meetConflict(WidgetTester tester, {bool isDeleted = false}) async {
    await openCalendar(tester);
    await tapOn(tester, find.text('Walk'));
    await tapOn(tester, find.byTooltip('Edit'));
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Long walk');

    final walk = data
        .entriesBetween(data.today, data.today.add(const Duration(days: 1)))
        .firstWhere((entry) => entry.title == 'Walk');
    final event = await data.event(walk.instance);
    final theirs = Event.fromJson({...event.toJson(), 'title': 'Swim', 'revision': 5});
    api.nextFailure = EventConflict('Changed.', event: theirs, isDeleted: isDeleted);
    await tapOn(tester, find.text('Save'));
  }

  testWidgets('both versions are shown, and mine can be kept', (tester) async {
    await meetConflict(tester);

    expect(find.text('This event was changed elsewhere'), findsOneWidget);
    expect(find.text('Swim'), findsOneWidget);
    await tapOn(tester, find.text('Keep mine'));

    expect(find.text('This event was changed elsewhere'), findsNothing);
    expect(find.text('Long walk'), findsOneWidget);
    expect(api.baseRevisions, [1, 5]);
  });

  testWidgets('theirs can be kept', (tester) async {
    await meetConflict(tester);

    await tapOn(tester, find.text('Keep theirs'));

    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Long walk'), findsNothing);
    expect(data.waitingCount, 0);
  });

  testWidgets('a deleted event can stay deleted', (tester) async {
    await meetConflict(tester, isDeleted: true);

    expect(find.text('This event was deleted elsewhere'), findsOneWidget);
    await tapOn(tester, find.text('Leave deleted'));

    expect(data.waitingCount, 0);
  });

  testWidgets('the question can wait', (tester) async {
    await meetConflict(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(data.waitingCount, 1);
  });

  testWidgets('an event that waits says so', (tester) async {
    await openCalendar(tester);
    await tester.runAsync(
      () => data.event(
        data.entriesBetween(data.today, data.today.add(const Duration(days: 1))).last.instance,
      ),
    );
    api.isAway = true;
    await data.refresh();
    await tester.pumpAndSettle();
    expect(find.textContaining("Can't reach home"), findsOneWidget);

    await tapOn(tester, find.text('Walk'));
    await tapOn(tester, find.byTooltip('Edit'));
    await tester.enterText(find.widgetWithText(TextField, 'Title'), 'Long walk');
    await tapOn(tester, find.text('Save'));

    expect(find.textContaining('A change waits to be sent'), findsOneWidget);
    await tapOn(tester, find.text('Long walk'));
    expect(find.textContaining('Not sent yet'), findsOneWidget);
  });
}
