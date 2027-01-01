import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import 'data/app_log.dart';
import 'data/event_link.dart';
import 'platform/channel.dart';
import 'platform/crashes.dart';
import 'platform/home.dart';
import 'platform/page_address.dart';
import 'platform/vault.dart';
import 'ui/app.dart';

/// Without it a screen reader finds an empty page, with a button to turn it on. It
/// is held while the page is open. The QA test has to let go of it.
SemanticsHandle? webSemantics;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Before Flutter takes it for a place in the app.
  final eventLink = EventLink.read(takePageFragment());
  if (kIsWeb) webSemantics = SemanticsBinding.instance.ensureSemantics();
  catchErrors();
  if (onAndroid) {
    await AppLog.instance.keepIn(const AndroidSealedBox());
    await takeAndroidCrashes(AppLog.instance);
  }
  logEvent('started');
  final home = await Home.start();
  final isSignedIn = await home.hasLogin();
  runApp(KevinCalendarApp(home: home, isSignedIn: isSignedIn, eventLink: eventLink));
}
