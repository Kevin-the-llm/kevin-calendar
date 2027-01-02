// The video call of an event.
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/models.dart';
import 'package:kevincalendar/data/video_calls.dart';
import 'package:kevincalendar/platform/link_opener.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

Event _makeEvent({String location = '', String description = '', String videoLink = ''}) => Event(
  id: 'e',
  calendarId: 'c',
  allDay: true,
  start: '2026-12-25',
  end: '2026-12-26',
  location: location,
  description: description,
  videoLink: videoLink,
);

/// Opens an event of the demo in the editor. The demo has a site for calls.
Future<Finder> _openEditor(WidgetTester tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await openDemo(tester, phoneSize);
  await tapOn(tester, find.text('Walk'));
  await tapOn(tester, find.byTooltip('Edit'));
  return find.widgetWithText(TextField, 'Add a video call link');
}

void main() {
  testWidgets('a new call is one tap away, and can be joined', (tester) async {
    Uri? opened;
    final realOpener = openInBrowser;
    openInBrowser = (address) async {
      opened = address;
      return true;
    };
    addTearDown(() => openInBrowser = realOpener);

    await _openEditor(tester);
    await tapOn(tester, find.text('New call'));
    expect(find.text('New call'), findsNothing);
    await tapOn(tester, find.text('Save'));

    await tapOn(tester, find.text('Walk'));
    await tapOn(tester, find.text('Join video call'));
    await tapOn(tester, find.text('Open link'));
    expect('$opened', matches(r'^https://meet\.example\.com/[a-z2-9]{20}$'));
  });

  testWidgets('closing asks before a new call is lost', (tester) async {
    await _openEditor(tester);
    await tapOn(tester, find.text('New call'));
    await tapOn(tester, find.byTooltip('Close without saving'));
    expect(find.text('Discard'), findsOneWidget);
  });

  testWidgets('a link that is not https is not saved', (tester) async {
    final field = await _openEditor(tester);
    await tester.ensureVisible(field);
    await tester.enterText(field, 'http://meet.example.com/a');
    await tapOn(tester, find.text('Save'));

    expect(find.text('The video call needs an https:// link.'), findsOneWidget);
  });

  test('a call is found where older events have it', () {
    expect(
      findVideoCall(_makeEvent(videoLink: 'https://a.example/x')).toString(),
      'https://a.example/x',
    );
    expect(
      findVideoCall(_makeEvent(location: 'https://us02web.zoom.us/j/1')).toString(),
      'https://us02web.zoom.us/j/1',
    );
    expect(
      findVideoCall(_makeEvent(description: 'Hi\n\nVideo call: https://b.example/y')).toString(),
      'https://b.example/y',
    );
    for (final description in [
      'https://a.example',
      'https://notzoom.us/j/1',
      'http://meet.google.com/a',
    ]) {
      expect(findVideoCall(_makeEvent(description: description)), isNull, reason: description);
    }
  });

  test('a typed link may leave out https', () {
    expect(readVideoLink('zoom.us/j/1'), 'https://zoom.us/j/1');
    expect(readVideoLink('the usual room'), isNull);
  });
}
