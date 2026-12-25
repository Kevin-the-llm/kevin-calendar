// The search, on both sizes. The demo has a team sync every week.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/ui/event_details.dart';
import 'package:kevincalendar/ui/schedule_list.dart';
import 'package:kevincalendar/ui/search_view.dart';
import 'package:kevincalendar/ui/settings_screen.dart';
import 'package:kevincalendar/ui/time_grid.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

Future<void> _search(WidgetTester tester, String words) async {
  await tapOn(tester, find.byTooltip('Search'));
  await tester.enterText(find.byType(TextField), words);
  // It waits for the next letter.
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('what was found opens on its day', (tester) async {
    await openDemo(tester, computerSize);
    await _search(tester, 'dinner lui');

    await tapOn(tester, find.text('Dinner with Sam'));
    expect(find.byType(EventDetails), findsOneWidget);
    await tapOn(tester, find.byTooltip('Close'));
    await tapOn(tester, find.byTooltip('Close the search'));

    expect(find.byType(TimeGrid), findsOneWidget);
    expect(find.text('Dinner with Sam'), findsOneWidget);
  });

  testWidgets('letters go to the search after its button had the focus', (tester) async {
    await openDemo(tester, computerSize);
    Focus.of(tester.element(find.byIcon(Icons.search))).requestFocus();
    await tapOn(tester, find.byTooltip('Search'));

    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.pumpAndSettle();

    expect(find.byType(SearchView), findsOneWidget);
    expect(find.byType(SettingsScreen), findsNothing);
  });

  testWidgets('Esc closes the search while its field has the focus', (tester) async {
    await openDemo(tester, computerSize);
    await tapOn(tester, find.byTooltip('Search'));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.byType(SearchView), findsNothing);
    expect(find.byType(TimeGrid), findsOneWidget);
  });

  testWidgets('earlier events are under their own heading', (tester) async {
    await openDemo(tester, phoneSize);
    await _search(tester, 'football');

    expect(find.byType(EntryCard), findsAtLeastNWidgets(3));
    await tester.scrollUntilVisible(find.text('Earlier'), 300, scrollable: _results());
    expect(find.text('Earlier'), findsOneWidget);
  });

  testWidgets('one calendar can be searched, and nothing found is said', (tester) async {
    await openDemo(tester, computerSize);
    await _search(tester, 'lunch');
    expect(find.text('Lunch'), findsOneWidget);

    await tapOn(tester, find.widgetWithText(OutlinedButton, 'All calendars'));
    await tapOn(tester, find.widgetWithText(MenuItemButton, 'Work'));

    expect(find.text('Lunch'), findsNothing);
    expect(find.text('Nothing found.'), findsOneWidget);
  });
}

Finder _results() => find
    .descendant(
      of: find.descendant(of: find.byType(SearchView), matching: find.byType(ListView)),
      matching: find.byType(Scrollable),
    )
    .first;
