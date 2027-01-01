import 'package:web/web.dart' as web;

/// Opens [address] in a new tab of the browser.
bool openNewTab(String address) {
  // The other site can't reach this page or learn its address. The browser
  // then never says whether it worked.
  web.window.open(address, '_blank', 'noopener,noreferrer');
  return true;
}
