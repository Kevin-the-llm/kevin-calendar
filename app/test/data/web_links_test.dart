import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/web_links.dart';

List<String> _addressesIn(String text) => [for (final link in findWebLinks(text)) link.words];

void main() {
  test('an address ends before the marks of the sentence', () {
    expect(_addressesIn('See https://a.example/x?id=7. Or (http://b.example), ok?'), [
      'https://a.example/x?id=7',
      'http://b.example',
    ]);
  });

  test('an address keeps its own brackets', () {
    const address = 'https://en.wikipedia.org/wiki/Mercury_(planet)';
    expect(_addressesIn('$address.'), [address]);
    expect(_addressesIn('(see $address)'), [address]);
  });

  test('a link of an import is in brackets after its words', () {
    final link = findWebLinks('The menu (https://a.example/menu)').single;
    expect(link.start, 10);
    expect(link.end, 32);
  });

  test('other kinds of address are only words', () {
    expect(
      _addressesIn('javascript:alert(1) file:///etc/hosts intent://x https:// tel:123'),
      isEmpty,
    );
  });
}
