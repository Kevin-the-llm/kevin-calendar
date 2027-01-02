// The QA test: the real app, used the way a person would, on a test phone and
// in a browser. scripts/qa-phone.sh and scripts/qa-website.sh run it.
//
// Add each new screen as a step in main, in the order a person gets there.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kevincalendar/data/calendar_data.dart';
import 'package:kevincalendar/data/calendar_file.dart';
import 'package:kevincalendar/data/days.dart';
import 'package:kevincalendar/data/fake_calendar_api.dart';
import 'package:kevincalendar/main.dart' as app;
import 'package:kevincalendar/platform/channel.dart';
import 'package:kevincalendar/platform/device_zone.dart';
import 'package:kevincalendar/platform/file_picker.dart';
import 'package:kevincalendar/platform/home_widgets.dart';
import 'package:kevincalendar/platform/link_opener.dart';
import 'package:kevincalendar/platform/printer.dart';
import 'package:kevincalendar/platform/reminder_watch.dart';
import 'package:kevincalendar/ui/app.dart';
import 'package:kevincalendar/ui/ask_kevin.dart';
import 'package:kevincalendar/ui/day_heads.dart';
import 'package:kevincalendar/ui/event_details.dart';
import 'package:kevincalendar/ui/month_grid.dart';
import 'package:kevincalendar/ui/schedule_list.dart';
import 'package:kevincalendar/ui/settings_screen.dart';
import 'package:kevincalendar/ui/time_grid.dart';
import 'package:kevincalendar/ui/title_suggestions.dart';
import 'package:kevincalendar/ui/top_bar.dart';
import 'package:kevincalendar/ui/year_grid.dart';
import 'package:material_ui/material_ui.dart';

/// The words on the screen, so a failed run says where it stopped.
String _wordsOnScreen() {
  final words = <String>[];
  for (final element in find.byType(Text).evaluate()) {
    final text = element.widget as Text;
    if (text.data != null) words.add(text.data!);
  }
  return words.join(' | ');
}

/// Fails with [reason]. A release build of the website drops the words of an
/// error, so test_driver/integration_test.dart gets them separately.
Never _failWith(String reason) {
  _report(reason);
  fail(reason);
}

/// Gives test_driver/integration_test.dart the [reason] to print if the run fails.
/// Null clears it, so a run that passes prints nothing.
void _report(String? reason) {
  IntegrationTestWidgetsFlutterBinding.instance.reportData = {'reason': reason};
}

/// Waits until [isDone]. Fails with [reason] if that never happens. Not
/// pumpAndSettle, which fails while a spinner turns.
Future<void> _waitUntil(WidgetTester tester, bool Function() isDone, String reason) async {
  const timeout = Duration(seconds: 60);
  final deadline = DateTime.now().add(timeout);
  // Another error can come before the wait or right after it.
  _report('An error around this wait: $reason');
  while (!isDone()) {
    if (DateTime.now().isAfter(deadline)) {
      _failWith('$reason after ${timeout.inSeconds} seconds. It shows: ${_wordsOnScreen()}');
    }
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _waitFor(WidgetTester tester, Finder finder) =>
    _waitUntil(tester, () => finder.evaluate().isNotEmpty, 'Not on the screen: $finder');

Future<void> _waitUntilGone(WidgetTester tester, Finder finder) =>
    _waitUntil(tester, () => finder.evaluate().isEmpty, 'Still on the screen: $finder');

/// Taps [finder] once it is on the screen.
Future<void> _tapWhenShown(WidgetTester tester, Finder finder) async {
  // While one screen slides over another, both can have it.
  await _waitUntil(tester, () => finder.evaluate().length == 1, 'Not there once: $finder');
  await tester.ensureVisible(finder);
  await tester.pump();
  // Something else can be over it while a screen or a message slides in.
  final reachable = finder.hitTestable();
  await _waitUntil(tester, () => reachable.evaluate().isNotEmpty, 'Can not be tapped: $finder');
  await tester.tap(finder);
  // Starts what the tap does, or the next step still sees the old screen.
  await tester.pump();
}

/// Taps [words] that are a link in the details of an event.
Future<void> _tapWords(WidgetTester tester, String words) async {
  final details = find.byType(EventDetails);
  await _waitFor(tester, find.descendant(of: details, matching: find.textContaining(words)));
  // A screen that slides in would move away from the tap.
  await tester.pump(const Duration(seconds: 1));
  await tester.tapOnText(find.textRange.ofSubstring(words, descendentOf: details));
}

/// Types [text] in a field, in place of what it holds. Not enterText: in a
/// browser the page's own field stays empty then, and empties this one again.
Future<void> _type(WidgetTester tester, Finder field, String text) async {
  await _tapWhenShown(tester, field);
  await tester.pump();
  final editable = find.descendant(of: field, matching: find.byType(EditableText));
  tester
      .state<EditableTextState>(editable)
      .userUpdateTextEditingValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ),
        SelectionChangedCause.keyboard,
      );
  await tester.pump();
}

/// Taps an icon button once it can be used. Some wait for the whole event.
Future<void> _tapWhenEnabled(WidgetTester tester, Finder iconButton) async {
  await _waitUntil(tester, () {
    final found = iconButton.evaluate();
    return found.isNotEmpty && (found.single.widget as IconButton).onPressed != null;
  }, 'Can not be used: $iconButton');
  await _tapWhenShown(tester, iconButton);
}

/// Starts the app and waits for the sign-in screen.
Future<void> _openApp(WidgetTester tester) async {
  app.main();
  await _waitFor(tester, find.text(appTitle));
  await _waitFor(tester, find.text('Kevin login'));
}

/// Opens the demo, because the QA has no Kevin server to sign in to.
Future<void> _startDemo(WidgetTester tester) async {
  await _tapWhenShown(tester, find.textContaining('Try the demo'));
  await _waitFor(tester, find.text('Call Grandma'));
}

/// Opens an event and reads what is in it.
Future<void> _readAnEvent(WidgetTester tester) async {
  await _tapWhenShown(tester, find.text('Call Grandma'));
  await _waitFor(tester, find.textContaining('11:00 to 11:45 am'));
  await _openALink(tester);
  await _tapWhenShown(tester, find.byTooltip('Close'));
  await _waitUntilGone(tester, find.byTooltip('Close'));
}

/// Opens the video call in a description. Another app or tab is out of a test's
/// reach, so the last step is only noted.
Future<void> _openALink(WidgetTester tester) async {
  Uri? opened;
  openInBrowser = (address) async {
    opened = address;
    return true;
  };
  await _tapWords(tester, 'https://meet.example.com/grandma');
  await _waitFor(tester, find.text('meet.example.com'));
  await _tapWhenShown(tester, find.text('Open link'));
  await _waitUntilGone(tester, find.text('Open link'));
  await _waitUntil(tester, () => opened != null, 'The link was not opened');
}

/// Creates an event with the create button, then deletes it and takes that back.
Future<void> _createAndDeleteAnEvent(WidgetTester tester) async {
  await _tapWhenShown(tester, _createButton());
  await _waitFor(tester, find.text('New event'));
  await _type(tester, find.widgetWithText(TextField, 'Title'), 'Buy stamps');
  await _tapWhenShown(tester, find.text('All day'));
  await _save(tester);
  await _tapWhenShown(tester, find.text('Buy stamps'));
  await _tapWhenEnabled(tester, find.widgetWithIcon(IconButton, Icons.delete_outline));
  await _waitUntilGone(tester, find.text('Buy stamps'));
  await _tapWhenShown(tester, find.text('Undo'));
  await _waitFor(tester, find.text('Buy stamps'));
}

/// Saves in the editor and waits until it is closed.
Future<void> _save(WidgetTester tester) async {
  await _tapWhenShown(tester, find.text('Save'));
  await _waitUntilGone(tester, find.text('Save'));
}

/// Starts a title and takes the suggestion, which comes from a past event.
Future<void> _pickASuggestedTitle(WidgetTester tester) async {
  await _tapWhenShown(tester, _createButton());
  await _type(tester, find.widgetWithText(TextField, 'Title'), 'plann');
  // The calendar behind has one too, until the editor has slid in.
  final suggestions = find.byType(TitleSuggestions);
  final suggestion = find.descendant(of: suggestions, matching: find.text('Planning review'));
  await _tapWhenShown(tester, suggestion);
  await _waitFor(tester, find.widgetWithText(TextField, 'Planning review'));
  await _tapWhenShown(tester, find.byTooltip('Close without saving'));
  await _tapWhenShown(tester, find.text('Discard'));
  await _waitUntilGone(tester, find.byTooltip('Close without saving'));
}

/// Gives an event another name.
Future<void> _renameAnEvent(WidgetTester tester) async {
  await _tapWhenShown(tester, find.text('Buy stamps'));
  await _tapWhenEnabled(tester, find.widgetWithIcon(IconButton, Icons.edit_outlined));
  await _waitFor(tester, find.text('Edit event'));
  await _type(tester, find.widgetWithText(TextField, 'Title'), 'Post cards');
  await _save(tester);
  await _waitFor(tester, find.text('Post cards'));
}

/// Gives an event a colour that is not one of the twelve.
Future<void> _mixAColour(WidgetTester tester) async {
  await _tapWhenShown(tester, find.text('Post cards'));
  await _tapWhenEnabled(tester, find.widgetWithIcon(IconButton, Icons.edit_outlined));
  await _tapWhenShown(tester, find.text('Calendar colour'));
  await _tapWhenShown(tester, find.text('Mix your own…'));
  await _type(tester, find.widgetWithText(TextField, 'Code'), 'C2185B');
  await _tapWhenShown(tester, find.text('Use this colour'));
  await _waitFor(tester, find.text('Your own colour'));
  await _save(tester);
}

/// Makes an event that happens every day, and deletes all of it.
Future<void> _repeatAnEvent(WidgetTester tester) async {
  await _tapWhenShown(tester, _createButton());
  await _waitFor(tester, find.text('New event'));
  await _type(tester, find.widgetWithText(TextField, 'Title'), 'Water plants');
  await _tapWhenShown(tester, find.text('All day'));
  await _tapWhenShown(tester, find.text("Doesn't repeat"));
  await _tapWhenShown(tester, find.widgetWithText(MenuItemButton, 'Every day'));
  await _save(tester);
  await _deleteWaterPlants(tester);
}

/// Deletes the event that happens every day, all of it.
Future<void> _deleteWaterPlants(WidgetTester tester) async {
  await _tapWhenShown(tester, find.text('Water plants').first);
  await _waitFor(tester, find.text('Every day'));
  await _tapWhenEnabled(tester, find.widgetWithIcon(IconButton, Icons.delete_outline));
  await _tapWhenShown(tester, find.text('All events'));
  await _tapWhenShown(tester, find.text('Delete'));
  await _waitUntilGone(tester, find.text('Water plants'));
  await _goToToday(tester);
}

/// Makes a birthday with a year, reads the age, and deletes it.
Future<void> _makeABirthday(WidgetTester tester) async {
  await _tapWhenShown(tester, _createButton());
  await _type(tester, find.widgetWithText(TextField, 'Title'), "Mia's birthday");
  await _tapWhenShown(tester, find.text('Birthday'));
  await _tapWhenShown(tester, find.text('Add the year of birth'));
  final question = find.byType(AlertDialog);
  final year = find.descendant(of: question, matching: find.byType(TextField));
  await _type(tester, year, '1990');
  await _tapWhenShown(tester, find.text('Set'));
  await _waitFor(tester, find.text('Born in 1990'));
  await _save(tester);
  await _tapWhenShown(tester, find.text("Mia's birthday"));
  await _waitFor(tester, find.textContaining('Born in 1990, turns'));
  await _tapWhenEnabled(tester, find.widgetWithIcon(IconButton, Icons.delete_outline));
  await _waitUntilGone(tester, find.text("Mia's birthday"));
  await _goToToday(tester);
}

/// Brings a deleted event back from the trash, and empties the trash.
Future<void> _useTheTrash(WidgetTester tester) async {
  await _openSettings(tester);
  await _tapWhenShown(tester, find.text('Trash'));
  await _tapWhenShown(tester, find.byTooltip('Restore Water plants'));
  await _waitFor(tester, find.textContaining('Nothing here'));
  await _tapWhenShown(tester, find.byTooltip('Back').last);
  await _leaveSettings(tester);
  await _deleteWaterPlants(tester);
  await _openSettings(tester);
  await _tapWhenShown(tester, find.text('Trash'));
  await _tapWhenShown(tester, find.text('Empty trash'));
  final question = find.byType(AlertDialog);
  await _tapWhenShown(tester, find.descendant(of: question, matching: find.text('Empty trash')));
  await _waitFor(tester, find.textContaining('Nothing here'));
  await _tapWhenShown(tester, find.byTooltip('Back').last);
  await _leaveSettings(tester);
}

/// Looks at each view, and goes back to the one that the app starts with.
Future<void> _seeEveryView(WidgetTester tester) async {
  await _pickView(tester, 'Month');
  await _waitFor(tester, find.byType(MonthGrid));
  await _pickView(tester, 'Day');
  await _waitFor(tester, find.byType(TimeGrid));
  if (_hasDrawer()) {
    await _openTheYearOnPhone(tester);
    await _pickView(tester, 'Schedule');
    await _waitFor(tester, find.byType(ScheduleList));
  } else {
    await _pickView(tester, 'Year');
    await _waitFor(tester, find.byType(YearGrid));
    await _pickView(tester, 'Schedule');
    await _waitFor(tester, find.byType(ScheduleList));
    await _pickView(tester, 'Week');
    await _waitFor(tester, find.byType(TimeGrid));
  }
  await _waitFor(tester, find.text('Call Grandma'));
}

/// A new event is on tomorrow from 11:30 pm on, and the schedule stays there
/// after a tap on it.
Future<void> _goToToday(WidgetTester tester) =>
    _tapWhenShown(tester, _hasDrawer() ? find.byTooltip('Go to today') : find.text('Today'));

/// A phone has the year under its pull-down month.
Future<void> _openTheYearOnPhone(WidgetTester tester) async {
  await _tapWhenShown(tester, find.byIcon(Icons.keyboard_arrow_down));
  await _tapWhenShown(tester, find.text('Whole year'));
  await _waitFor(tester, find.byType(YearGrid));
}

Future<void> _pickView(WidgetTester tester, String view) async {
  if (_hasDrawer()) {
    await _openDrawer(tester);
    await _tapWhenShown(tester, find.widgetWithText(ListTile, view));
    await _waitUntilGone(tester, find.byType(Drawer));
  } else {
    await _tapWhenShown(tester, find.byIcon(Icons.keyboard_arrow_down));
    await _tapWhenShown(tester, find.widgetWithText(MenuItemButton, view));
  }
}

/// Adds a reminder to an event.
Future<void> _addAReminder(WidgetTester tester) async {
  await _tapWhenShown(tester, find.text('Post cards'));
  await _tapWhenEnabled(tester, find.widgetWithIcon(IconButton, Icons.edit_outlined));
  await _tapWhenShown(tester, find.text('Add a reminder'));
  await _tapWhenShown(tester, find.textContaining('The day before'));
  await _save(tester);
  await _tapWhenShown(tester, find.text('Post cards'));
  await _waitFor(tester, find.textContaining('The day before'));
  await _tapWhenShown(tester, find.byTooltip('Close'));
  await _waitUntilGone(tester, find.byTooltip('Close'));
}

/// Writes a description with a bold word and a list.
Future<void> _formatADescription(WidgetTester tester) async {
  await _tapWhenShown(tester, find.text('Post cards'));
  await _tapWhenEnabled(tester, find.widgetWithIcon(IconButton, Icons.edit_outlined));
  await _type(tester, find.widgetWithText(TextField, 'Add a description'), 'Stamps');
  await _tapWhenShown(tester, find.byTooltip('Bold'));
  await _waitFor(tester, find.text('**Stamps**'));
  await _tapWhenShown(tester, find.byTooltip('List'));
  await _waitFor(tester, find.text('- **Stamps**'));
  await _save(tester);
  await _tapWhenShown(tester, find.text('Post cards'));
  final details = find.byType(EventDetails);
  await _waitFor(tester, find.descendant(of: details, matching: find.textContaining('•  Stamps')));
  await _tapWhenShown(tester, find.byTooltip('Close'));
  await _waitUntilGone(tester, find.byTooltip('Close'));
}

/// Gives an event a video call, and finds the button to join it.
Future<void> _addAVideoCall(WidgetTester tester) async {
  await _tapWhenShown(tester, find.text('Post cards'));
  await _tapWhenEnabled(tester, find.widgetWithIcon(IconButton, Icons.edit_outlined));
  await _tapWhenShown(tester, find.text('New call'));
  await _waitFor(tester, find.textContaining('https://meet.example.com/'));
  await _save(tester);
  await _tapWhenShown(tester, find.text('Post cards'));
  await _waitFor(tester, find.text('Join video call'));
  await _tapWhenShown(tester, find.byTooltip('Close'));
  await _waitUntilGone(tester, find.byTooltip('Close'));
}

/// Invites someone at home, looks for a time that suits them, and tells them.
Future<void> _inviteSomeone(WidgetTester tester) async {
  await _tapWhenShown(tester, find.text('Call Grandma'));
  await _tapWhenEnabled(tester, find.widgetWithIcon(IconButton, Icons.edit_outlined));
  await _type(tester, find.widgetWithText(TextField, 'Add guests'), 'sam');
  await _tapWhenShown(tester, find.widgetWithText(ListTile, 'Sam'));
  await _tapWhenShown(tester, find.text('Find a time'));
  await _waitFor(tester, find.byType(ChoiceChip));
  await _tapWhenShown(tester, find.byTooltip('Close'));
  await _waitUntilGone(tester, find.text('Use this time'));
  await _save(tester);
  await _tapWhenShown(tester, find.text('Send'));
  await _waitFor(tester, find.text('Sent'));
  await _tapWhenShown(tester, find.text('Call Grandma'));
  await _waitFor(tester, find.text('1 guest: 1 no answer yet'));
  await _tapWhenShown(tester, find.byTooltip('Close'));
  await _waitUntilGone(tester, find.byTooltip('Close'));
}

/// Answers the invitation that waits in the demo.
Future<void> _answerAnInvitation(WidgetTester tester) async {
  await _tapWhenShown(tester, find.byTooltip('1 invitation'));
  await _tapWhenShown(tester, find.text('Yes'));
  await _waitFor(tester, find.text('You answered them all.'));
  await _tapWhenShown(tester, find.byTooltip('Close'));
  await _waitUntilGone(tester, find.byTooltip('1 invitation'));
  await _waitUntilGone(tester, find.byTooltip('Close'));
}

/// Lets the phone itself ring. The demo only reminds in its own page.
Future<void> _ringOnThePhone(WidgetTester tester) async {
  final soon = DateTime.now().add(const Duration(seconds: 3));
  await const AndroidRinger().plan([
    PlannedReminder(
      key: 'qa',
      at: soon,
      eventId: 'qa',
      start: soon,
      overAt: soon.add(const Duration(hours: 1)),
      title: 'Dentist',
      text: 'Today',
    ),
  ]);
  var shownCount = 0;
  Future<void> count() async =>
      shownCount = (await platformChannel.invokeMethod<int>('countShownReminders'))!;
  await _waitUntil(tester, () {
    unawaited(count());
    return shownCount == 1;
  }, 'The phone did not ring');
}

/// Gives the widgets the demo's calendar. scripts/qa-phone.sh then looks at them,
/// because a test can't see the home screen.
Future<void> _fillTheWidgets() async {
  final data = CalendarData(FakeCalendarApi(), onSignInNeeded: () {});
  await data.show(data.today, addDays(data.today, 7));
  await data.start(listens: false);
  final homeWidgets = HomeWidgets(data);
  await homeWidgets.show();
  homeWidgets.stop();
  data.dispose();
}

/// Drags an event an hour down, with a finger on the phone and else a mouse.
Future<void> _dragAnEvent(WidgetTester tester) async {
  await _pickView(tester, 'Day');
  final dayHeads = find.byType(DayHead);
  await _waitUntil(tester, () => dayHeads.evaluate().length == 1, 'Not in the day view');
  final walk = find.text('2:00 to 3:30 pm');
  await _waitFor(tester, walk);
  final hand = await tester.startGesture(
    tester.getCenter(walk),
    kind: onAndroid ? PointerDeviceKind.touch : PointerDeviceKind.mouse,
  );
  if (onAndroid) await tester.pump(const Duration(seconds: 1));
  const anHour = 56.0;
  await hand.moveBy(const Offset(0, anHour / 2));
  await tester.pump();
  await hand.moveBy(const Offset(0, anHour / 2));
  await tester.pump();
  await hand.up();
  await _waitFor(tester, find.text('Event moved'));
  await _waitFor(tester, find.text('3:00 to 4:30 pm'));
  await _tapWhenShown(tester, find.text('Undo'));
  await _waitFor(tester, walk);
  await _pickView(tester, _hasDrawer() ? 'Schedule' : 'Week');
}

/// Finds an event by a part of its place, and opens it.
Future<void> _searchForAnEvent(WidgetTester tester) async {
  await _tapWhenShown(tester, find.byTooltip('Search'));
  await _type(tester, find.byType(TextField), 'dinner lui');
  await _tapWhenShown(tester, find.text('Dinner with Sam'));
  await _openAPlace(tester);
  await _tapWhenShown(tester, find.byTooltip('Close'));
  await _tapWhenShown(tester, find.byTooltip('Close the search'));
  await _waitUntilGone(tester, find.byTooltip('Close the search'));
  await _goToToday(tester);
  await _waitFor(tester, find.text('Call Grandma'));
}

/// Taps the place of an event. The map itself is out of a test's reach.
Future<void> _openAPlace(WidgetTester tester) async {
  String? shown;
  openOnMap = (place) async {
    shown = place;
    return true;
  };
  await _tapWords(tester, "Luigi's");
  await _waitUntil(tester, () => shown == "Luigi's", 'The place was not opened');
}

/// Hides a calendar, which takes its events away, and shows it again.
Future<void> _hideACalendar(WidgetTester tester) async {
  await _openPanel(tester);
  await _tapWhenShown(tester, find.text('Family'));
  await _waitUntilGone(tester, find.text('Call Grandma'));
  await _tapWhenShown(tester, find.text('Family'));
  await _waitFor(tester, find.text('Call Grandma'));
}

/// Completes a task from Kevin Tasks and undoes it, and hides the tasks and shows them again.
Future<void> _seeATask(WidgetTester tester) async {
  await _tapWhenShown(tester, find.text('Return library books'));
  await _waitFor(tester, find.text('Open in Kevin Tasks'));
  await _tapWhenShown(tester, find.text('Mark completed'));
  await _waitUntilGone(tester, find.text('Return library books'));
  await _tapWhenShown(tester, find.text('Undo'));
  await _waitFor(tester, find.text('Return library books'));
  await _openPanel(tester);
  await _tapWhenShown(tester, find.text('Tasks'));
  await _waitUntilGone(tester, find.text('Return library books'));
  await _tapWhenShown(tester, find.text('Tasks'));
  await _waitFor(tester, find.text('Return library books'));
}

/// Makes a calendar, and deletes it again.
Future<void> _addAndDeleteACalendar(WidgetTester tester) async {
  await _openPanel(tester);
  await _tapWhenShown(tester, find.text('Add calendar'));
  if (_hasDrawer()) await _tapWhenShown(tester, find.text('New calendar'));
  await _type(tester, find.widgetWithText(TextField, 'Name'), 'Garden');
  await _tapWhenShown(tester, find.text('Add'));
  await _tapWhenShown(tester, find.text('Delete calendar'));
  await _tapWhenShown(tester, find.text('Delete'));
  await _waitUntilGone(tester, find.text('Delete calendar'));
  // The calendar behind it is only there once that screen has slid away.
  await _waitFor(tester, find.text('My calendars'));
}

/// Adds a country's holidays, and removes them again.
Future<void> _addAndRemoveHolidays(WidgetTester tester) async {
  await _openPanel(tester);
  await _tapWhenShown(tester, find.text('Add calendar'));
  await _tapWhenShown(tester, find.text('Holidays'));
  await _tapWhenShown(tester, find.text('Country'));
  await _type(tester, find.widgetWithText(TextField, 'Country'), 'united');
  await _tapWhenShown(tester, find.text('United Kingdom'));
  await _waitUntilGone(tester, find.widgetWithText(TextField, 'Country'));
  await _tapWhenShown(tester, find.text('Add'));
  await _waitFor(tester, find.text('Other calendars'));
  await _openCalendarSettings(tester, 'Holidays (United Kingdom)');
  await _tapWhenShown(tester, find.text('Remove calendar'));
  await _tapWhenShown(tester, find.text('Remove'));
  await _waitUntilGone(tester, find.text('Remove calendar'));
  await _leaveSettings(tester);
}

/// Lets someone at home change a calendar, and stops that again.
Future<void> _shareAtHome(WidgetTester tester) async {
  await _openCalendarSettings(tester, 'Family');
  await _tapWhenShown(tester, find.text('Share with someone'));
  await _tapWhenShown(tester, find.text('Make changes to events'));
  await _tapWhenShown(tester, find.text('Share'));
  await _waitUntilGone(tester, find.text('Share with'));
  await _tapWhenShown(tester, find.text('Sam'));
  await _tapWhenShown(tester, find.text('Stop sharing'));
  await _waitUntilGone(tester, find.text('Sam'));
  await _tapWhenShown(tester, find.byTooltip('Back').last);
  await _waitUntilGone(tester, find.text('Share with someone'));
  await _leaveSettings(tester);
}

/// Lets other apps read a calendar, and stops that again.
Future<void> _shareWithOtherApps(WidgetTester tester) async {
  await _openCalendarSettings(tester, 'Family');
  await _tapWhenShown(tester, find.text('Make a secret address'));
  await _waitFor(tester, find.textContaining('/feeds/'));
  await _tapWhenShown(tester, find.text('Remove the address'));
  await _tapWhenShown(tester, find.text('Remove'));
  await _waitFor(tester, find.text('Make a secret address'));
  await _tapWhenShown(tester, find.byTooltip('Back').last);
  await _waitUntilGone(tester, find.text('Make a secret address'));
  await _leaveSettings(tester);
}

/// Makes a password for another calendar app, and removes it again.
Future<void> _syncWithOtherApps(WidgetTester tester) async {
  await _openSettings(tester);
  await _tapWhenShown(tester, find.text('Sync with other calendar apps'));
  await _tapWhenShown(tester, find.text('Make a password'));
  await _waitFor(tester, find.byType(AlertDialog));
  await _type(tester, find.byType(TextField).last, 'Thunderbird');
  await _tapWhenShown(tester, find.text('Make password'));
  await _waitFor(tester, find.text('demo-only-opens-nothing'));
  await _tapWhenShown(tester, find.byTooltip('Remove Thunderbird'));
  await _tapWhenShown(tester, find.text('Remove'));
  await _waitUntilGone(tester, find.byTooltip('Remove Thunderbird'));
  await _tapWhenShown(tester, find.byTooltip('Back').last);
  await _waitUntilGone(tester, find.text('Make a password'));
  await _leaveSettings(tester);
}

Future<void> _openCalendarSettings(WidgetTester tester, String calendar) async {
  await _openSettings(tester);
  final settings = find.byType(SettingsScreen);
  await _tapWhenShown(tester, find.descendant(of: settings, matching: find.text(calendar)));
}

/// Shows the time in another city, and takes it away again.
Future<void> _seeTheWorldClock(WidgetTester tester) async {
  await _openSettings(tester);
  await _tapWhenShown(tester, find.text('Add a city'));
  await _tapWhenShown(tester, find.text('Tokyo'));
  await _waitFor(tester, find.byTooltip('Remove Tokyo'));
  await _leaveSettings(tester);
  await _openPanel(tester);
  await _waitFor(tester, find.text('World clock'));
  await _tapWhenShown(tester, _settingsButton());
  await _tapWhenShown(tester, find.byTooltip('Remove Tokyo'));
  await _waitUntilGone(tester, find.byTooltip('Remove Tokyo'));
  await _leaveSettings(tester);
}

/// Picks the dark theme in settings and goes back to the calendar.
Future<void> _chooseDarkTheme(WidgetTester tester) async {
  await _openSettings(tester);
  await _tapWhenShown(tester, find.text('Dark'));
  await _waitFor(tester, _darkSettingsScreen());
  await _leaveSettings(tester);
}

/// The real print window would stay over the app, out of a test's reach.
class _PrinterForQa implements Printer {
  String? printedHtml;

  @override
  Future<bool> printPage(String html, {required String title, required bool isWide}) async {
    printedHtml = html;
    return true;
  }
}

/// Prints the days on the screen, from the drawer on a phone.
Future<void> _printTheDays(WidgetTester tester) async {
  final printerForQa = _PrinterForQa();
  printer = printerForQa;
  if (find.byType(WideTopBar).evaluate().isNotEmpty) {
    await _tapWhenShown(tester, find.byTooltip('Print'));
  } else {
    await _openDrawer(tester);
    await _tapWhenShown(tester, find.text('Print'));
  }
  await _waitUntil(tester, () => printerForQa.printedHtml != null, 'Nothing was printed');
  await _waitUntilGone(tester, find.byType(Drawer));
}

/// Android's and the browser's own file windows are out of a test's reach.
class _FilesForQa implements FilePicker {
  CalendarFile? saved;

  @override
  Future<CalendarFile?> choose() async {
    const lines = [
      'BEGIN:VCALENDAR',
      'X-WR-CALNAME:Choir',
      'BEGIN:VEVENT',
      'SUMMARY:Practice',
      'DTSTART:20270108T190000',
      'DTEND:20270108T200000',
      'END:VEVENT',
      'END:VCALENDAR',
    ];
    return CalendarFile('choir.ics', utf8.encode(lines.join('\r\n')));
  }

  @override
  Future<CalendarFile?> chooseAny() async => CalendarFile('Tickets.pdf', utf8.encode('Row 4'));

  @override
  Future<SaveOutcome> save(CalendarFile file) async {
    saved = file;
    return SaveOutcome.saved;
  }
}

/// Attaches a file to an event, and saves it from there.
Future<void> _attachAFile(WidgetTester tester) async {
  final files = _FilesForQa();
  filePicker = files;
  await _tapWhenShown(tester, find.text('Post cards'));
  await _tapWhenEnabled(tester, find.widgetWithIcon(IconButton, Icons.edit_outlined));
  await _waitFor(tester, find.text('Add a file'));
  await _tapWhenShown(tester, find.text('Add a file'));
  await _waitFor(tester, find.text('Tickets.pdf'));
  await _save(tester);
  await _tapWhenShown(tester, find.text('Post cards'));
  await _tapWhenShown(tester, find.textContaining('Tickets.pdf'));
  await _waitUntil(tester, () => files.saved != null, 'No file was saved');
  await _tapWhenShown(tester, find.byTooltip('Close'));
  await _waitUntilGone(tester, find.byTooltip('Close'));
}

/// Brings a calendar in from a file, and takes it out again.
Future<void> _importAndExport(WidgetTester tester) async {
  final files = _FilesForQa();
  filePicker = files;
  await _openSettings(tester);
  await _tapWhenShown(tester, find.text('Import a file'));
  await _tapWhenShown(tester, find.text('Choose a file'));
  await _tapWhenShown(tester, find.text('Import 1 event'));
  await _waitFor(tester, find.text('1 added.'));
  await _tapWhenShown(tester, find.text('Done'));
  await _waitUntilGone(tester, find.text('Done'));
  await _tapWhenShown(tester, find.text('Choir').last);
  await _tapWhenShown(tester, find.text('Export as a file'));
  await _waitUntil(tester, () => files.saved != null, 'No file was saved');
  // The settings below still have theirs until this screen has slid in.
  await _tapWhenShown(tester, find.byTooltip('Back').last);
  await _waitUntilGone(tester, find.text('Export as a file'));
  await _leaveSettings(tester);
}

/// Brings in the demo's calendars at Google. The real sign-in needs an account.
Future<void> _importFromGoogle(WidgetTester tester) async {
  await _openSettings(tester);
  await _tapWhenShown(tester, find.text('Import from Google'));
  await _waitFor(tester, find.text('2 added.'));
  await _tapWhenShown(tester, find.text('Done'));
  await _waitUntilGone(tester, find.text('Done'));
  await _waitFor(tester, find.text('Football'));
  await _leaveSettings(tester);
}

Future<void> _openSettings(WidgetTester tester) async {
  if (_hasDrawer()) await _openPanel(tester);
  await _tapWhenShown(tester, _settingsButton());
}

Future<void> _leaveSettings(WidgetTester tester) async {
  final back = find.byTooltip('Back');
  // A screen that slides away still has its own.
  await _waitUntil(tester, () => back.evaluate().length == 1, 'Not back in the settings');
  await _tapWhenShown(tester, back);
  await _waitUntilGone(tester, find.byType(SettingsScreen));
  await _waitFor(tester, find.text('Call Grandma'));
}

/// Asks Kevin about the day. The demo has its own answer.
Future<void> _askKevin(WidgetTester tester) async {
  final isOnPhone = _hasDrawer();
  await _tapWhenShown(tester, isOnPhone ? find.byTooltip('Ask Kevin') : find.text('Ask Kevin'));
  await _tapWhenShown(tester, find.text('Sum up my day'));
  await _waitFor(tester, find.textContaining('Call Grandma, today at 11:00 am'));
  await _tapWhenShown(tester, find.byTooltip('Close Ask Kevin'));
  await _waitUntilGone(tester, find.byType(AskKevin));
}

/// Types a sentence, lets Kevin make an event of it, and goes back.
Future<void> _letKevinFillInAnEvent(WidgetTester tester) async {
  await _tapWhenShown(tester, _createButton());
  await _type(tester, find.widgetWithText(TextField, 'Title'), 'Dinner with Sam Friday 7pm');
  await _tapWhenShown(tester, find.text('Let Kevin fill this in'));
  await _waitFor(tester, find.textContaining('Kevin filled this in'));
  await _waitFor(tester, find.text('Kevin guessed the end'));
  await _tapWhenShown(tester, find.byTooltip('Close without saving'));
  await _tapWhenShown(tester, find.text('Discard'));
  await _waitUntilGone(tester, find.byTooltip('Close without saving'));
}

/// Opens the editor as Kevin Email does on a phone, and saves the event.
Future<void> _addAnEventFromAnEmail(WidgetTester tester) async {
  final call = const StandardMethodCodec().encodeMethodCall(
    const MethodCall('openLink', 'add?title=Table+at+Luna&start=2027-06-01T19%3A30'),
  );
  final messenger = tester.binding.defaultBinaryMessenger;
  await messenger.handlePlatformMessage(platformChannel.name, call, (_) {});
  await _waitFor(tester, find.text('Table at Luna'));
  await _save(tester);
}

/// Sends the app's log. The demo keeps it to itself, and has its own answer.
Future<void> _sendDebugLogs(WidgetTester tester) async {
  await _openSettings(tester);
  await _tapWhenShown(tester, find.text('Send debug logs'));
  await _tapWhenShown(tester, find.text('Send'));
  await _waitFor(tester, find.text('Kevin says'));
  await _tapWhenShown(tester, find.byTooltip('Back').last);
  await _leaveSettings(tester);
}

/// A device that has travelled to Tokyo.
class _ZonesForQa implements DeviceZones {
  @override
  Future<DeviceZone?> read() async => const DeviceZone('Asia/Tokyo', Duration(hours: 9));

  @override
  Future<String?> readDeclined() async => null;

  @override
  Future<void> writeDeclined(String? name) async {}
}

/// Opens the demo again in another time zone, and moves the calendar there.
Future<void> _travel(WidgetTester tester) async {
  await _openSettings(tester);
  await _tapWhenShown(tester, find.text('Sign out'));
  deviceZones = _ZonesForQa();
  await _startDemo(tester);
  await _tapWhenShown(tester, find.text('Use Tokyo time'));
  await _waitUntilGone(tester, find.text('Use Tokyo time'));
  await _openSettings(tester);
  await _waitFor(tester, find.text('Tokyo'));
}

/// A phone has the calendars and the settings in a drawer. A wide window shows
/// them all the time.
bool _hasDrawer() => find.byType(PhoneTopBar).evaluate().isNotEmpty;

Future<void> _openPanel(WidgetTester tester) async {
  final isClosed = find.text('My calendars').evaluate().isEmpty;
  if (_hasDrawer() && isClosed) await _openDrawer(tester);
  await _waitFor(tester, find.text('My calendars'));
}

/// Opens the drawer and waits until it is all there. Flutter closes one that is
/// tapped before it is half open.
Future<void> _openDrawer(WidgetTester tester) async {
  await _tapWhenShown(tester, find.byTooltip('Menu'));
  final drawer = find.byType(Drawer);
  await _waitFor(tester, drawer);
  await _waitUntil(tester, () => tester.getTopLeft(drawer).dx == 0, 'The drawer is not open');
}

Finder _createButton() => _hasDrawer() ? find.byTooltip('Create event') : find.text('Create');

Finder _settingsButton() => _hasDrawer() ? find.text('Settings') : find.byTooltip('Settings');

Finder _darkSettingsScreen() => find.byElementPredicate((element) {
  if (element.widget is! SettingsScreen) return false;
  return Theme.of(element).brightness == Brightness.dark;
}, description: 'settings in the dark theme');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a person uses the demo', (tester) async {
    await _openApp(tester);
    await _startDemo(tester);
    await _readAnEvent(tester);
    await _createAndDeleteAnEvent(tester);
    await _renameAnEvent(tester);
    await _pickASuggestedTitle(tester);
    await _mixAColour(tester);
    await _addAReminder(tester);
    await _formatADescription(tester);
    await _addAVideoCall(tester);
    await _attachAFile(tester);
    await _repeatAnEvent(tester);
    await _inviteSomeone(tester);
    await _answerAnInvitation(tester);
    await _useTheTrash(tester);
    await _makeABirthday(tester);
    await _seeEveryView(tester);
    await _printTheDays(tester);
    await _dragAnEvent(tester);
    await _searchForAnEvent(tester);
    await _askKevin(tester);
    await _letKevinFillInAnEvent(tester);
    if (onAndroid) await _addAnEventFromAnEmail(tester);
    await _seeATask(tester);
    await _hideACalendar(tester);
    await _addAndDeleteACalendar(tester);
    await _addAndRemoveHolidays(tester);
    await _shareAtHome(tester);
    await _shareWithOtherApps(tester);
    await _syncWithOtherApps(tester);
    await _seeTheWorldClock(tester);
    await _chooseDarkTheme(tester);
    await _importAndExport(tester);
    await _importFromGoogle(tester);
    await _sendDebugLogs(tester);
    await _travel(tester);
    if (onAndroid) await _ringOnThePhone(tester);
    if (onAndroid) await _fillTheWidgets();
    _report(null);
    // The test fails if the page still holds this at the end.
    app.webSemantics?.dispose();
  }, timeout: const Timeout(Duration(minutes: 10)));
}
