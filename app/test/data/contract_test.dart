// The Dart classes against the examples in shared/api/examples, which the
// server's tests check too.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/models.dart';

Map<String, Object?> _readExample(String name) {
  final text = File('../shared/api/examples/$name.json').readAsStringSync();
  return jsonDecode(text) as Map<String, Object?>;
}

void main() {
  test('Me reads its example', () {
    final example = _readExample('Me');
    final me = Me.fromJson(example);

    expect(me.user.id, (example['user'] as Map)['id']);
    expect(me.household, hasLength((example['household'] as List).length));
  });

  test('Connection reads its example', () {
    final example = _readExample('Connection');
    final connection = Connection.fromJson(example);

    expect(connection.tlsGroup, example['tls_group']);
    expect(connection.viaVpn, example['via'] == 'vpn');
  });

  test('Settings keeps every field of its example', () {
    final example = _readExample('Settings');

    expect(Settings.fromJson(example).toJson(), example);
  });
}
