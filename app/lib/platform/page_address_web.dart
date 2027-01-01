import 'package:web/web.dart' as web;

/// What comes after the # in the page's address. It is taken out of the address,
/// so that loading the page again doesn't open the same event again, and the
/// browser's history doesn't keep its words.
String takePageFragment() {
  final address = web.window.location;
  final fragment = address.hash;
  // Flutter's own places in the app start with #/.
  if (fragment.isEmpty || fragment.startsWith('#/')) return '';
  web.window.history.replaceState(null, '', address.pathname);
  return fragment.substring(1);
}
