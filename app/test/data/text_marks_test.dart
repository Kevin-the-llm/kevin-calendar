import 'package:flutter_test/flutter_test.dart';
import 'package:kevincalendar/data/text_marks.dart';
import 'package:kevincalendar/data/web_links.dart';

/// Each part that a reader sees, with a word for its look.
List<String> _describe(String text) {
  final parts = <String>[];
  for (final run in readMarks(text)) {
    if (run.words.isEmpty) continue;
    final looks = [
      if (run.isBold) 'bold',
      if (run.isItalic) 'italic',
      if (run.link != null) 'to ${run.link}',
    ];
    parts.add(looks.isEmpty ? run.words : '${run.words} (${looks.join(', ')})');
  }
  return parts;
}

void main() {
  test('marks become looks', () {
    expect(_describe('Bring **the _big_ plan** now'), [
      'Bring ',
      'the  (bold)',
      'big (bold, italic)',
      ' plan (bold)',
      ' now',
    ]);
    expect(_describe('See [the map](https://a.example/(x)).'), [
      'See ',
      'the map (to https://a.example/(x))',
      '.',
    ]);
    expect(_describe('- Milk\n- Eggs'), ['•  ', 'Milk', '\n', '•  ', 'Eggs']);
  });

  test('the words of a link can have marks', () {
    expect(_describe('[**Two** _tickets_](https://a.example)'), [
      'Two (bold, to https://a.example)',
      '  (to https://a.example)',
      'tickets (italic, to https://a.example)',
    ]);
    expect(_describe('[https://b.example](https://a.example)'), [
      'https://b.example (to https://a.example)',
    ]);
  });

  test('text that only looks like marks stays as it is', () {
    for (final text in [
      'snake_case_name',
      '2 ** 3 ** 4',
      '**not\nclosed**',
      '5 - 3',
      '-5 degrees',
      '[a](javascript:run)',
      '[a](https://)',
      '____',
    ]) {
      expect(withoutMarks(text), text);
      expect(readMarks(text).any((run) => run.link != null), isFalse);
    }
  });

  test('an address keeps its underscores', () {
    expect(_describe('https://a.example/_x_ and **https://b.example**'), [
      'https://a.example/_x_ (to https://a.example/_x_)',
      ' and ',
      'https://b.example (bold, to https://b.example)',
    ]);
  });

  test('all parts together are the text', () {
    const text = '- **a** [b](https://c.example) _d\n\n1. https://e.example.\n- ';
    expect(readMarks(text).map((run) => run.text).join(), text);
  });

  test('a long line of half marks is read quickly', () {
    final watch = Stopwatch()..start();
    for (final half in ['_a ', '**a', '[a', '[a](https://a(', '**_a']) {
      readMarks(half * (20000 ~/ half.length));
    }
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('a typed address may leave out https', () {
    expect(readTypedWebAddress(' a.example/x ').toString(), 'https://a.example/x');
    expect(readTypedWebAddress('http://a.example').toString(), 'http://a.example');
    for (final typed in ['', 'two words', 'javascript://a', 'https://']) {
      expect(readTypedWebAddress(typed), isNull, reason: typed);
    }
  });
}
