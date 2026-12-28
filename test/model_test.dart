import 'dart:convert';
import 'dart:io';

import 'package:amatl/model.dart';
import 'package:flutter_test/flutter_test.dart';

Note note(List<(Kind, String, int)> blocks) {
  final n = Note(id: 't', blocks: []);
  for (final (k, t, i) in blocks) {
    n.blocks.add(n.block(k, t, i));
  }
  return n;
}

List<(Kind, String, int)> dump(Note n) => [for (final b in n.blocks) (b.kind, b.text, b.indent)];

void main() {
  test('enter splits and continues lists', () {
    var n = note([(Kind.bullet, 'hola mundo', 0)]);
    expect(n.enter(0, 4), 1);
    expect(dump(n), [(Kind.bullet, 'hola', 0), (Kind.bullet, ' mundo', 0)]);

    n = note([(const Kind.heading(1), 'T', 0)])..enter(0, 1);
    expect(n.blocks[1].kind, Kind.text);

    n = note([(const Kind.todo(true), 'x', 0)])..enter(0, 1);
    expect(n.blocks[1].kind, const Kind.todo(false));
  });

  test('enter at the start pushes an empty block above', () {
    final n = note([(Kind.text, 'x', 0)]);
    expect(n.enter(0, 0), 1);
    expect(dump(n), [(Kind.text, '', 0), (Kind.text, 'x', 0)]);
  });

  test('enter on an empty list item exits the list', () {
    final n = note([(Kind.bullet, '', 1)]);
    expect(n.enter(0, 0), null);
    expect(dump(n), [(Kind.bullet, '', 0)]);
    n.enter(0, 0);
    expect(n.blocks[0].kind, Kind.text);
  });

  test('enter in a toggle adds a child and opens it', () {
    final n = note([(const Kind.toggle(false), 't', 0)])..enter(0, 1);
    expect(n.blocks[0].kind, const Kind.toggle(true));
    expect(n.blocks[1].indent, 1);
  });

  test('backspace converts, outdents, then merges', () {
    final n = note([(Kind.text, 'ab', 0), (Kind.quote, 'cd', 1)]);
    expect(n.backspaceAtStart(1), null);
    expect(n.blocks[1].kind, Kind.text);
    expect(n.backspaceAtStart(1), null);
    expect(n.blocks[1].indent, 0);
    expect(n.backspaceAtStart(1), (0, 2));
    expect(dump(n), [(Kind.text, 'abcd', 0)]);
    expect(n.backspaceAtStart(0), null);
  });

  test('backspace removes a divider but never a table', () {
    var n = note([(Kind.divider, '', 0), (Kind.text, 'x', 0)]);
    expect(n.backspaceAtStart(1), (0, 0));
    expect(n.blocks.length, 1);

    n = note([(Kind.newTable, '', 0), (Kind.text, 'x', 0)]);
    expect(n.backspaceAtStart(1), null);
    expect(n.blocks.length, 2);
  });

  test('a closed toggle hides its children', () {
    final n = note([(const Kind.toggle(false), 't', 0), (Kind.text, 'c', 1), (Kind.text, 'g', 2), (Kind.text, 'a', 0)]);
    expect(n.visible(), [0, 3]);
  });

  test('numbering restarts and skips children', () {
    final n = note([
      (Kind.numbered, 'a', 0),
      (Kind.numbered, 'a.1', 1),
      (Kind.numbered, 'b', 0),
      (Kind.text, 'p', 0),
      (Kind.numbered, 'c', 0),
    ]);
    expect([0, 1, 2, 4].map(n.numberFor), [1, 1, 2, 1]);
  });

  test('indent moves the subtree and is bounded', () {
    final n = note([(Kind.text, 'a', 0), (const Kind.toggle(true), 't', 0), (Kind.text, 'c', 1)]);
    n.indent(1, deeper: true);
    expect([n.blocks[1].indent, n.blocks[2].indent], [1, 2]);
    n.indent(1, deeper: true); // can't go deeper than prev + 1
    expect(n.blocks[1].indent, 1);
    n.indent(0, deeper: true); // first block can't indent
    expect(n.blocks[0].indent, 0);
  });

  test('markdown prefixes', () {
    expect(markdownPrefix('## x'), (const Kind.heading(2), 3));
    expect(markdownPrefix('#### '), (const Kind.heading(4), 5));
    expect(markdownPrefix('- '), (Kind.bullet, 2));
    expect(markdownPrefix('[ ] '), (const Kind.todo(false), 4));
    expect(markdownPrefix('---'), (Kind.divider, 3));
    expect(markdownPrefix('#x'), null);
    expect(markdownPrefix('12. x'), (Kind.numbered, 4));
    expect(markdownPrefix('- [ ] x'), (const Kind.todo(false), 6));
    expect(markdownPrefix('2.x'), null);
  });

  test('pasted lines split into blocks', () {
    final n = note([(Kind.bullet, 'abXY', 1), (Kind.text, 'z', 0)]);
    expect(n.pasteLines(0, 2, ['1', '2', '3']), (2, 1));
    expect(dump(n), [(Kind.bullet, 'ab1', 1), (Kind.bullet, '2', 1), (Kind.bullet, '3XY', 1), (Kind.text, 'z', 0)]);
  });

  test('pasted markdown lines become blocks', () {
    var n = note([(Kind.text, '', 0)]);
    expect(n.pasteLines(0, 0, ['# h', '- a', '- [x] t', '2. n', 'plain', '---']), (6, 0));
    expect(dump(n), [
      (const Kind.heading(1), 'h', 0),
      (Kind.bullet, 'a', 0),
      (const Kind.todo(true), 't', 0),
      (Kind.numbered, 'n', 0),
      (Kind.text, 'plain', 0),
      (Kind.divider, '', 0),
      (Kind.text, '', 0),
    ]);
    // Into a non-empty block the first line stays literal; "---x" isn't a divider.
    n = note([(Kind.text, 'ab', 0)])..pasteLines(0, 2, ['# x', '---x']);
    expect(dump(n), [(Kind.text, 'ab# x', 0), (Kind.text, '---x', 0)]);
  });

  test('moving a block carries its subtree and reindents it', () {
    final n = note([(Kind.text, 'a', 0), (const Kind.toggle(true), 't', 1), (Kind.text, 'c', 2), (Kind.text, 'd', 0)]);
    final [a, t, c, d] = [for (final b in n.blocks) b.id];
    n.moveBlock(t, c); // into itself: no-op
    expect(n.blocks[1].id, t);
    n.moveBlock(t, null);
    expect([for (final b in n.blocks) (b.id, b.indent)], [(a, 0), (d, 0), (t, 0), (c, 1)]);
    n.moveBlock(d, a);
    expect(n.blocks[0].id, d);
  });

  test('reads and writes the files of the Rust version', () {
    final json = jsonDecode(File('test/fixtures/rust_note.json').readAsStringSync()) as Map<String, dynamic>;
    final n = Note.fromJson(json);
    (json['blocks'] as List).last.addAll({'text': '', 'indent': 0}); // defaults
    expect(jsonDecode(jsonEncode(n.toJson())), json);
    expect(n.clone().sameAs(n), true);

    n.migrate();
    expect((n.blocks[6].kind, n.blocks[6].text), (Kind.text, '[[#b]](depende)'));
    expect(() => Kind.fromJson({'type': 'nuevo'}), throwsArgumentError);
  });

  test('table rows are padded to the same length', () {
    final k = Kind.fromJson({
      'type': 'table',
      'rows': [
        ['a'],
        ['b', 'c'],
      ],
    });
    expect(k.rows, [
      ['a', ''],
      ['b', 'c'],
    ]);
    expect(() => Kind.fromJson({'type': 'table', 'rows': []}), throwsFormatException);
  });

  test('incoming lists inline links from other notes', () {
    final a = note([
      (Kind.text, 'usa [[#b]]', 0),
      (Kind.text, 'x [[b]]', 0),
      (Kind.text, '[[#c]](no)', 0),
      (Kind.bullet, 'cita [[#b]] y [[#b]] (depende de)', 0),
    ])
      ..id = 'a'
      ..title = 'A';
    final b = note([(Kind.text, 'yo mismo [[#b]]', 0)])..id = 'b';
    expect(incoming([a, b], 'b'), [
      (id: 'a', title: 'A', caption: 'usa [[#b]]'),
      (id: 'a', title: 'A', caption: 'depende de'),
    ]);
  });

  test('links, captions and expand', () {
    const t = 'ñ [[#ab1]](usa) [[#c]] (cita) [[#d]]  (no) [[#e]](abierto [[ab1]] [[#]] [[[#f]] fin';
    expect([for (final m in linkToken.allMatches(t)) (m[1], captionAt(t, m.end))],
        [('ab1', 'usa'), ('c', 'cita'), ('d', null), ('e', null), ('f', null)]);
    expect(expand('ver [[#ab1]](usa) y [[#zz]]', (id) => id == 'ab1' ? 'Proyecto' : null),
        'ver Proyecto(usa) y Nota eliminada');
  });
}
