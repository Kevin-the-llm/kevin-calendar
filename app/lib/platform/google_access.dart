// Google's sign-in on the phone, which lends the server a one-time code to read calendars.
import 'package:flutter/services.dart';

import 'channel.dart';

/// Google's sign-in can't be used on this phone, or it failed.
class GoogleAccessFailed implements Exception {
  const GoogleAccessFailed();
}

abstract class GoogleAccess {
  /// Whether this build can sign in at Google.
  bool get isOffered;

  /// Returns a one-time code to read the person's calendars. Only the server whose
  /// client at Google is [clientId] can use it. Google asks the person the first time
  /// only, or with [alwaysAsks]. Null when they say no. Throws [GoogleAccessFailed].
  Future<String?> askForCode(String clientId, {bool alwaysAsks = false});
}

/// Android's own sign-in (GoogleAccess.kt). The web app has none.
class AndroidGoogleAccess implements GoogleAccess {
  const AndroidGoogleAccess();

  @override
  bool get isOffered => onAndroid;

  @override
  Future<String?> askForCode(String clientId, {bool alwaysAsks = false}) async {
    try {
      return await platformChannel.invokeMethod<String>('askGoogleForCode', {
        'clientId': clientId,
        'alwaysAsks': alwaysAsks,
      });
    } on PlatformException {
      throw const GoogleAccessFailed();
    }
  }
}

/// For the demo, which has made-up calendars and never asks Google.
class DemoGoogleAccess implements GoogleAccess {
  const DemoGoogleAccess();

  @override
  bool get isOffered => true;

  @override
  Future<String?> askForCode(String clientId, {bool alwaysAsks = false}) async => 'demo';
}

/// This build's way. Tests put another one here.
GoogleAccess googleAccess = const AndroidGoogleAccess();
