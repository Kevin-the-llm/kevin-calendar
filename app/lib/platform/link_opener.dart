// Opening a link or a place outside the app: by Android (Bridge.kt), or in a
// new tab of the browser. Tests put their own functions here.
import 'channel.dart';
import 'new_tab.dart';

/// Opens a web [address]. Returns false when nothing could open it.
Future<bool> Function(Uri address) openInBrowser = _openInBrowser;

/// Shows [place] on a map. Returns false when there is no app with maps.
Future<bool> Function(String place) openOnMap = _openOnMap;

Future<bool> _openInBrowser(Uri address) async {
  if (!onAndroid) return openNewTab(address.toString());
  final isOpened = await platformChannel.invokeMethod<bool>('openWebsite', {
    'address': address.toString(),
  });
  return isOpened ?? false;
}

Future<bool> _openOnMap(String place) async {
  if (!onAndroid) return openNewTab(mapAddress(place).toString());
  final isOpened = await platformChannel.invokeMethod<bool>('openPlace', {'place': place});
  return isOpened ?? false;
}

/// Where a browser finds [place]. It has no maps app to hand it to.
Uri mapAddress(String place) =>
    Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': place});
