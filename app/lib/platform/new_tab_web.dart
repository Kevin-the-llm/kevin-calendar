import 'package:web/web.dart' as web;

/// Opens [address] in a new tab of the browser.
bool openNewTab(String address) {
  // With noopener the browser never says whether it worked.
  web.window.open(address, '_blank', 'noopener');
  return true;
}
