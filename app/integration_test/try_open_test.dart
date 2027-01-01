import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kevincalendar/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('open', (tester) async {
    app.main();
    Future<bool> wait(Finder finder) async {
      for (var i = 0; i < 300 && finder.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      return finder.evaluate().isNotEmpty;
    }

    await wait(find.textContaining('Try the demo'));
    await tester.ensureVisible(find.textContaining('Try the demo'));
    await tester.tap(find.textContaining('Try the demo'));
    await wait(find.text('Call Grandma'));
    // ignore: avoid_print
    print('READY');
    expect(await wait(find.text('Import 1 event')), isTrue);
  });
}
