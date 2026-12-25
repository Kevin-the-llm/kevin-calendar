import 'package:material_ui/material_ui.dart';

import 'platform/home.dart';
import 'ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final home = await Home.start();
  final isSignedIn = await home.hasLogin();
  runApp(KevinCalendarApp(home: home, isSignedIn: isSignedIn));
}
