// The QA test: the real app, used the way a person would, on a test phone and
// in a browser. scripts/qa-phone.sh and scripts/qa-website.sh run it.
//
// Add each new screen as a step in main, in the order a person gets there.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kevincalendar/main.dart' as app;
import 'package:kevincalendar/ui/app.dart';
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
  IntegrationTestWidgetsFlutterBinding.instance.reportData = {'reason': reason};
  fail(reason);
}

/// Waits until [finder] finds something, and fails with its name if it never
/// does. Not pumpAndSettle, which fails while a spinner turns.
Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  const timeout = Duration(seconds: 60);
  final deadline = DateTime.now().add(timeout);
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(deadline)) {
      _failWith(
        'Not on the screen after ${timeout.inSeconds} seconds: $finder. '
        'It shows: ${_wordsOnScreen()}',
      );
    }
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// Starts the app and waits for its first screen.
Future<void> _openApp(WidgetTester tester) async {
  app.main();
  await _waitFor(tester, find.widgetWithText(AppBar, appTitle));
  await _waitFor(tester, find.text('Nothing here yet.'));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a person opens the app', (tester) async {
    await _openApp(tester);
  }, timeout: const Timeout(Duration(minutes: 10)));
}
