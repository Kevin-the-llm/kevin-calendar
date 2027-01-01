import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_file.dart';
import 'package:kevincalendar/platform/channel.dart';
import 'package:kevincalendar/platform/file_picker.dart';
import 'package:kevincalendar/ui/settings_screen.dart';

import 'app_for_tests.dart';

/// Gives one file, and keeps what is saved.
class _FakePicker implements FilePicker {
  CalendarFile? file;
  final saved = <CalendarFile>[];

  @override
  Future<CalendarFile?> choose() async => file;

  @override
  Future<CalendarFile?> chooseAny() async => CalendarFile('Tickets.pdf', utf8.encode('Row 4'));

  @override
  Future<SaveOutcome> save(CalendarFile file) async {
    saved.add(file);
    return SaveOutcome.saved;
  }
}

CalendarFile _makeFile() {
  const lines = [
    'BEGIN:VCALENDAR',
    'X-WR-CALNAME:Choir',
    'BEGIN:VEVENT',
    'SUMMARY:Practice',
    'DTSTART:20261225T190000',
    'DTEND:20261225T200000',
    'END:VEVENT',
    'END:VCALENDAR',
  ];
  return CalendarFile('choir.ics', utf8.encode(lines.join('\r\n')));
}

void main() {
  late _FakePicker picker;

  setUp(() {
    final realPicker = filePicker;
    picker = _FakePicker();
    filePicker = picker;
    addTearDown(() => filePicker = realPicker);
  });

  for (final (name, size) in [('phone', phoneSize), ('computer', computerSize)]) {
    testWidgets('a file comes in and shows a report on a $name', (tester) async {
      picker.file = _makeFile();
      await openDemo(tester, size);
      if (size == phoneSize) {
        await openSettings(tester);
      } else {
        await tapOn(tester, find.byTooltip('Settings'));
      }
      await tapOn(tester, find.text('Import a file'));
      await tapOn(tester, find.text('Choose a file'));
      expect(find.text('Choir'), findsOneWidget);
      expect(find.text('New calendar'), findsOneWidget);
      await tapOn(tester, find.text('Import 1 event'));
      expect(find.text('1 added.'), findsOneWidget);
      await tapOn(tester, find.text('Done'));
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text('Choir'), findsOneWidget);
    });
  }

  testWidgets('a file can go into a calendar of the person, or nowhere', (tester) async {
    picker.file = _makeFile();
    await openDemo(tester, phoneSize);
    await openSettings(tester);
    await tapOn(tester, find.text('Import a file'));
    await tapOn(tester, find.text('Choose a file'));
    await tapOn(tester, find.text('Choir'));
    await tapOn(tester, find.text("Don't import"));
    expect(find.text('Import 0 events'), findsOneWidget);
    await tapOn(tester, find.text('Choir'));
    await tapOn(tester, find.text('Family').last);
    await tapOn(tester, find.text('Import 1 event'));
    expect(find.text('1 added.'), findsOneWidget);
  });

  testWidgets('a file that is no calendar says so', (tester) async {
    picker.file = CalendarFile('photo.jpg', utf8.encode('hello'));
    await openDemo(tester, phoneSize);
    await openSettings(tester);
    await tapOn(tester, find.text('Import a file'));
    await tapOn(tester, find.text('Choose a file'));
    expect(find.text('The demo can only read simple .ics files.'), findsOneWidget);
    expect(find.text('Choose a file'), findsOneWidget);
  });

  testWidgets('a calendar is saved as a file', (tester) async {
    await openDemo(tester, phoneSize);
    await openSettings(tester);
    await tapOn(tester, find.text('Family'));
    await tapOn(tester, find.text('Export as a file'));
    expect(picker.saved.single.name, 'Family.ics');
    expect(utf8.decode(picker.saved.single.bytes), contains('SUMMARY:Call Grandma'));
  });

  testWidgets('a shared file waits until the person is in', (tester) async {
    await openApp(tester, phoneSize);
    final file = _makeFile();
    final call = const StandardMethodCodec().encodeMethodCall(
      MethodCall('openFile', {'name': file.name, 'bytes': file.bytes}),
    );
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      platformChannel.name,
      call,
      (_) {},
    );
    await tapOn(tester, find.textContaining('Try the demo'));
    expect(find.text('Choir'), findsOneWidget);
    expect(find.text('Import 1 event'), findsOneWidget);
  });
}
