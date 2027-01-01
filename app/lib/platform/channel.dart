// The one line between Dart and the phone: android/.../Bridge.kt, and
// ios/Runner/Bridge.swift.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const platformChannel = MethodChannel('io.github.kevin_the_llm.kevincalendar/platform');

/// For what only Android has, like the login of other Kevin apps.
bool get onAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

bool get onIPhone => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

/// True where the app keeps things sealed and rings by itself. False on the web
/// and on a computer.
bool get onPhone => onAndroid || onIPhone;
