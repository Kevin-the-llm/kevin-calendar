import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kevincalendar/data/home_http.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('tls', (tester) async {
    await tester.runAsync(() async {
      Object? answer;
      try {
        answer = (await HomeHttp.create().send('GET', Uri.parse('https://localhost:8443/'))).status;
      } catch (error) {
        answer = error;
      }
      // ignore: avoid_print
      print('ANSWER $answer');
      const isTrusted = bool.fromEnvironment('TRUSTED');
      expect(answer, isTrusted ? 200 : isA<UntrustedServer>());
    });
  });
}
