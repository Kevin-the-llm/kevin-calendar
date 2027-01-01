// The files at an event.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/calendar_file.dart';
import 'package:kevincalendar/data/event_draft.dart';
import 'package:kevincalendar/data/models.dart';
import 'package:kevincalendar/platform/file_picker.dart';
import 'package:kevincalendar/ui/attachments.dart';

import 'app_for_tests.dart';

/// Gives a ticket, or says that the file can't be read.
class _FakePicker implements FilePicker {
  bool canRead = true;
  CalendarFile? saved;

  @override
  Future<CalendarFile?> choose() async => null;

  @override
  Future<CalendarFile?> chooseAny() async {
    if (!canRead) throw const FileNotReadable();
    return CalendarFile('Ticket.pdf', utf8.encode('Row 4'));
  }

  @override
  Future<SaveOutcome> save(CalendarFile file) async {
    saved = file;
    return SaveOutcome.saved;
  }
}

void main() {
  late _FakePicker picker;

  setUp(() {
    final realPicker = filePicker;
    picker = _FakePicker();
    filePicker = picker;
    addTearDown(() => filePicker = realPicker);
  });

  testWidgets('an event gets a file, gives it back and loses it', (tester) async {
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.text('Call Grandma'));
    await tapOn(tester, find.byTooltip('Edit'));
    await tapOn(tester, find.text('Add a file'));
    expect(find.text('Ticket.pdf'), findsOneWidget);
    await tapOn(tester, find.text('Save'));

    await tapOn(tester, find.text('Call Grandma'));
    await tapOn(tester, find.text('Ticket.pdf (5 bytes)'));
    expect(utf8.decode(picker.saved!.bytes), 'Row 4');

    await tapOn(tester, find.byTooltip('Edit'));
    await tapOn(tester, find.byTooltip('Remove Ticket.pdf'));
    await tapOn(tester, find.text('Save'));
    await tapOn(tester, find.text('Call Grandma'));
    expect(find.textContaining('Ticket.pdf'), findsNothing);
  });

  testWidgets('a file that cannot be read is not added', (tester) async {
    picker.canRead = false;
    await openDemo(tester, phoneSize);
    await tapOn(tester, find.byTooltip('Create event'));
    await tapOn(tester, find.text('Add a file'));

    expect(find.textContaining("This file can't be read"), findsOneWidget);
  });

  test('files that stay the same are not a change', () {
    const event = Event(
      id: 'e',
      calendarId: 'c',
      allDay: true,
      start: '2026-12-25',
      end: '2026-12-26',
      attachments: [Attachment(id: 'f_1', name: 'Ticket.pdf', size: 5)],
    );
    final draft = EventDraft.of(Event.fromJson(event.toJson()), ownTimeZone: 'UTC');
    expect(draft.changesFrom(event), isEmpty);

    draft.attachments = [];
    expect(draft.changesFrom(event), {'attachments': isEmpty});
  });

  test('sizes are short', () {
    expect(fileSizeWords(1), '1 byte');
    expect(fileSizeWords(48213), '47 KB');
    expect(fileSizeWords(2516582), '2.4 MB');
  });
}
