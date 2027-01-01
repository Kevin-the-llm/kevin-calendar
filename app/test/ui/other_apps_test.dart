// The passwords for other calendar apps.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_for_tests.dart';

void main() {
  for (final (device, size) in [('computer', computerSize), ('phone', phoneSize)]) {
    testWidgets('a $device makes a password, copies it and removes it', (tester) async {
      final copied = <Object?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (
        call,
      ) async {
        if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text']);
        return null;
      });
      await openDemo(tester, size);
      if (size == phoneSize) await openSettings(tester);
      if (size == computerSize) await tapOn(tester, find.byTooltip('Settings'));
      await tapOn(tester, find.text('Sync with other calendar apps'));
      expect(find.text('https://calendar.example.com/dav/'), findsOneWidget);
      expect(find.text('alex@example.com'), findsOneWidget);

      await tapOn(tester, find.text('Make a password'));
      await tester.enterText(find.byType(TextField), 'Kitchen iPad');
      await tapOn(tester, find.text('Make password'));
      await tapOn(tester, find.byTooltip('Copy').first);
      expect(copied, ['demo-only-opens-nothing']);
      expect(find.text('Not used yet'), findsOneWidget);

      await tapOn(tester, find.byTooltip('Remove Kitchen iPad'));
      await tapOn(tester, find.text('Remove'));
      expect(find.text('Kitchen iPad'), findsNothing);
      expect(find.text('demo-only-opens-nothing'), findsNothing);
    });
  }
}
