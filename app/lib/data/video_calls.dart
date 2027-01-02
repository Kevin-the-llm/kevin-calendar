// Finding the link of a video call in an event, and making a new one.
import 'dart:math';

import 'models.dart';
import 'web_links.dart';

/// The service takes no longer ones.
const _longestLink = 2000;

/// Where the calls of well-known services are. Their links are often only in
/// the place or the description.
const _callHosts = [
  'meet.google.com',
  'zoom.us',
  'teams.microsoft.com',
  'teams.live.com',
  'webex.com',
  'whereby.com',
  'meet.jit.si',
  'facetime.apple.com',
];

/// What an import from Google wrote before events had a field for the link.
const _wordsBeforeLink = 'Video call: ';

/// Where to join the video call of [event]. Null when it has none.
Uri? findVideoCall(Event event) {
  if (event.videoLink.isNotEmpty) return _readHttps(event.videoLink);
  for (final text in [event.location, event.description]) {
    for (final link in findWebLinks(text)) {
      if (link.address.scheme != 'https') continue;
      final isNamed = text.substring(0, link.start).endsWith(_wordsBeforeLink);
      if (isNamed || _isCallHost(link.address.host)) return link.address;
    }
  }
  return null;
}

bool _isCallHost(String host) =>
    _callHosts.any((callHost) => host == callHost || host.endsWith('.$callHost'));

Uri? _readHttps(String text) {
  final address = readTypedWebAddress(text);
  return address?.scheme == 'https' ? address : null;
}

/// The link that a person typed, as the service wants it. Null when it is none.
String? readVideoLink(String typed) {
  final address = _readHttps(typed);
  if (address == null) return null;
  final link = '$address';
  return link.length <= _longestLink ? link : null;
}

/// A link for a new call at [site]. Nobody can guess it, and it says nothing
/// about the event.
String makeVideoLink(String site) {
  const letters = 'abcdefghijkmnpqrstuvwxyz23456789';
  final random = Random.secure();
  final name = StringBuffer();
  for (var index = 0; index < 20; index++) {
    name.write(letters[random.nextInt(letters.length)]);
  }
  return '$site$name';
}
