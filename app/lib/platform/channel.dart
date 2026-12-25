// The one line between Dart and the Android side (android/.../Bridge.kt).
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const platformChannel = MethodChannel('io.github.kevin_the_llm.kevincalendar/platform');

/// True on Android, where the Keystore vault exists. False on the web and in
/// plain tests.
bool get onAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
