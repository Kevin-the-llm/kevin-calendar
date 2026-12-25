import 'package:flutter_test/flutter_test.dart';
import 'package:kevintemplate/main.dart' as app;
import 'package:kevintemplate/ui/app.dart';

void main() {
  testWidgets('the app opens on its first screen', (tester) async {
    app.main();
    await tester.pumpAndSettle();

    expect(find.text(appTitle), findsOneWidget);
    expect(find.text('Nothing here yet.'), findsOneWidget);
  });
}
