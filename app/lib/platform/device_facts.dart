// Which version of the app this is, and on what, for a debug report.
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/home_http.dart';
import 'channel.dart';

typedef DeviceFacts = ({String appVersion, String platform});

const _unknown = 'unknown';

Future<DeviceFacts> readDeviceFacts() async {
  if (kIsWeb) return (appVersion: await _readWebVersion(), platform: 'web');
  if (!onAndroid) return (appVersion: _unknown, platform: defaultTargetPlatform.name);
  final facts = await platformChannel.invokeMapMethod<String, String>('deviceFacts');
  return (appVersion: facts!['app_version']!, platform: facts['platform']!);
}

/// Flutter puts this file next to the website.
Future<String> _readWebVersion() async {
  try {
    final response = await HomeHttp.create().send('GET', Uri.base.resolve('version.json'));
    final facts = jsonDecode(response.body) as Map<String, Object?>;
    return facts['version'] as String? ?? _unknown;
  } on Exception {
    return _unknown;
  }
}
