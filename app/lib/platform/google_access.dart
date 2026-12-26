// Google's sign-in on the phone, which lends a token to read calendars.
import 'package:flutter/services.dart';

import 'channel.dart';

/// Google's sign-in can't be used on this phone, or it failed.
class GoogleAccessFailed implements Exception {
  const GoogleAccessFailed();
}

abstract class GoogleAccess {
  /// Whether this build can sign in at Google.
  bool get isOffered;

  /// Returns a token that can read the person's calendars for about an hour.
  /// Google asks the person the first time only. Null when they say no. Throws
  /// [GoogleAccessFailed].
  Future<String?> askForToken();

  /// Makes the phone forget a token that Google refused.
  Future<void> forgetToken(String token);
}

/// Android's own sign-in (GoogleAccess.kt). The web app has none.
class AndroidGoogleAccess implements GoogleAccess {
  const AndroidGoogleAccess();

  @override
  bool get isOffered => onAndroid;

  @override
  Future<String?> askForToken() async {
    try {
      return await platformChannel.invokeMethod<String>('askGoogleForToken');
    } on PlatformException {
      throw const GoogleAccessFailed();
    }
  }

  @override
  Future<void> forgetToken(String token) async {
    try {
      await platformChannel.invokeMethod<void>('forgetGoogleToken', {'token': token});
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
  Future<String?> askForToken() async => 'demo';

  @override
  Future<void> forgetToken(String token) async {}
}

/// This build's way. Tests put another one here.
GoogleAccess googleAccess = const AndroidGoogleAccess();
