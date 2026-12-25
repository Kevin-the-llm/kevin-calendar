// Passes the result of a test in the browser back to "flutter drive".
import 'package:integration_test/integration_test_driver.dart';

/// Prints why the test failed, as _failWith in qa_test.dart reported it.
void _printReason(Map<String, dynamic>? reportData) {
  final reason = reportData?['reason'];
  // ignore: avoid_print
  if (reason != null) print('Reason: $reason');
}

Future<void> main() {
  return integrationDriver(
    responseDataCallback: _printReason,
    writeResponseOnFailure: true,
  );
}
