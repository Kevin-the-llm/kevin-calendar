import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import 'platform/home.dart';
import 'ui/app.dart';

/// Without it a screen reader finds an empty page, with a button to turn it on. It
/// is held while the page is open. The QA test has to let go of it.
SemanticsHandle? webSemantics;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) webSemantics = SemanticsBinding.instance.ensureSemantics();
  final home = await Home.start();
  final isSignedIn = await home.hasLogin();
  runApp(KevinCalendarApp(home: home, isSignedIn: isSignedIn));
}
