import 'dart:ui';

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

  test('inline math is told from prices', () {
    List<String?> math(String s) => [for (final m in inlineMath.allMatches(s)) m[1]];
    expect(math(r'si $x^2$ y $\frac{a}{b}$.'), ['x^2', r'\frac{a}{b}']);
    expect(math(r'$a\$b$'), [r'a\$b']);
    for (final s in [r'cuesta $5 y $10', r'$5-$10', r'\$a$', r'$ a$', r'$$x$$', '\$a\uE000\$']) {
      expect(math(s), isEmpty, reason: s);
    }
  });

  test('equations: round trip, paste, Enter and backspace', () {
    expect(Kind.fromJson(Kind.equation.toJson()), Kind.equation);
    expect(markdownPrefix(r'$$'), (Kind.equation, 2));

    var n = note([(Kind.text, '', 0)]);
    expect(n.pasteLines(0, 0, [r'$$x$$', r'$$', 'a', r'+ b$$', 'fin', r'$$c $$']), (4, 0));
    expect(dump(n), [
      (Kind.equation, 'x', 0),
      (Kind.equation, 'a + b', 0),
      (Kind.text, 'fin', 0),
      (Kind.equation, 'c', 0),
      (Kind.text, '', 0),
    ]);
    n = note([(Kind.text, '', 0)])..pasteLines(0, 0, [r'$$ abierta', 'b']);
    expect(dump(n), [(Kind.text, r'$$ abierta', 0), (Kind.text, 'b', 0)]);

    n = note([(Kind.equation, 'a+b', 0)]);
    expect(n.enter(0, 1), 1);
    expect(dump(n), [(Kind.equation, 'a+b', 0), (Kind.text, '', 0)]);
    n.blocks[1].text = 'z';
    expect(n.backspaceAtStart(1), (0, 3));
    expect(dump(n), [(Kind.equation, 'a+b', 0), (Kind.text, 'z', 0)]);
    n.blocks[1].text = '';
    expect(n.backspaceAtStart(1), (0, 3));
    expect(dump(n), [(Kind.equation, 'a+b', 0)]);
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

  test('boxes: round trip, old files, bad data', () {
    Note reload(Note n) => Note.fromJson(jsonDecode(jsonEncode(n.toJson())) as Map<String, dynamic>);
    final n = note([(Kind.text, 'a', 0)]);
    expect(n.toJson().containsKey('boxes'), false);
    expect(reload(n).boxes, [Box.first]);
    final box = n.addBox(500, 40, 360);
    n.blocks.add(n.block(Kind.text, 'b', 0, box: box));
    expect(reload(n).sameAs(n), true);
    expect(n.clone().sameAs(n), true);
    final before = n.clone();
    n.boxes[1] = n.boxes[1].copyWith(x: 10);
    expect(n.sameAs(before), false);

    n.boxes.removeAt(1); // its text still needs a place
    expect([for (final b in reload(n).boxes) b.id], [0, box]);
    expect(Box.fromJson({'id': 3, 'x': -5, 'y': 'z', 'w': 1}), const Box(3, 0, 0, Box.minWidth));
  });

  test('blocks keep to their box', () {
    final n = note([(Kind.numbered, 'a', 0), (Kind.text, 'b', 0)]);
    final box = n.addBox(0, 0, 360);
    n.blocks.add(n.block(Kind.numbered, 'c', 1, box: box));
    n.blocks.insert(1, n.block(Kind.numbered, 'a2', 0));
    n.blocks.removeAt(2);
    expect(n.numberFor(1), 2);
    expect(n.numberFor(2), 1);
    expect(n.subtreeEnd(1), 2); // the next one is deeper, but in another box
    n.indent(2, deeper: true);
    expect(n.blocks[2].indent, 1);
    n.enter(2, 1);
    expect(n.blocks[3].box, box);
    n.blocks.removeAt(3);
    n.blocks[2]
      ..kind = Kind.text
      ..indent = 0;
    expect(n.backspaceAtStart(2), null);
    expect(n.blocks.length, 3);

    final [a, a2, c] = [for (final b in n.blocks) b.id];
    n.moveBlock(c, a2);
    expect([for (final b in n.blocks) (b.id, b.box)], [(a, 0), (c, 0), (a2, 0)]);
    n.moveBlock(a, null, box: box);
    expect([for (final b in n.blocks) (b.id, b.box)], [(c, 0), (a2, 0), (a, box)]);
    n.moveBlock(c, null, box: 0);
    expect([for (final b in n.blocks) (b.id, b.box)], [(a2, 0), (c, 0), (a, box)]);
  });

  test('empty boxes are dropped, except the one in use', () {
    final n = note([(Kind.text, '', 0)]);
    final todo = n.addBox(0, 0, 360);
    n.blocks.add(n.block(const Kind.todo(false), '', 0, box: todo));
    n.dropEmptyBoxes(keep: 0);
    expect(n.boxes.length, 2);
    n.dropEmptyBoxes();
    expect([for (final b in n.boxes) b.id], [todo]);
    expect(n.blocks.length, 1);
  });

  test('parent and order survive the round trip and are not edits', () {
    final n = Note(id: 'a', parent: 'p', order: 7, updatedAt: 9, blocks: []);
    for (final m in [n.clone(), Note.fromJson(jsonDecode(jsonEncode(n.toJson())) as Map<String, dynamic>)]) {
      expect((m.parent, m.order), ('p', 7));
    }
    expect(n.sameAs(n.clone()..parent = ''..order = 1), true);
  });

  test('bloc and section colors: missing or bad ones are graphite', () {
    for (final bad in [null, -1, 8, 'azul']) {
      final b = Bloc.fromJson({
        'id': 'b',
        'name': 'B',
        'color': bad,
        'sections': [{'id': 's', 'name': 'S', 'color': bad}],
      });
      expect((b.color, b.sections.single.color, b.closed), (graphite, graphite, false));
    }
  });

  test('search ignores case and accents; titles first, then text, links and cells', () {
    Note n(String id, String title, Kind kind, String text) => Note(id: id, title: title, blocks: [Block(1, kind, text, 0)]);
    final notes = [
      n('t', 'x', const Kind.table([['', 'Camión azul']]), ''),
      n('l', 'y', Kind.text, 'una frase bastante larga y luego [[#c]] al final'),
      n('c', 'El CAMION', Kind.text, ''),
      n('o', 'Año', Kind.text, ''),
    ];
    final titles = {for (final n in notes) n.id: n.title};
    List<(String, String)> found(String q) => [for (final h in search(notes, q, titles)) (h.note.id, h.snippet)];
    expect(found(' camión '), [('c', ''), ('t', 'Camión azul'), ('l', '…luego El CAMION al final')]);
    expect(found('ano'), isEmpty);
    expect(found('año').single.$1, 'o');
    expect(found('  '), isEmpty);
  });

  test('reads and writes the files of the Rust version', () {
    final json = jsonDecode(File('test/fixtures/rust_note.json').readAsStringSync()) as Map<String, dynamic>;
    final n = Note.fromJson(json);
    (json['blocks'] as List).last.addAll({'text': '', 'indent': 0}); // defaults
    json['order'] = json['updated_at']; // pages start in the order they were shown
    expect(jsonDecode(jsonEncode(n.toJson())), json);
    expect(n.clone().sameAs(n), true);

    n.section = 's1';
    expect(Note.fromJson(jsonDecode(jsonEncode(n.toJson())) as Map<String, dynamic>).section, 's1');
    expect(n.clone().section, 's1');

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
        'ver Proyecto(usa) y Página eliminada');
  });

  test('strokes: round trip, damaged ones skipped, copies are equal', () {
    final n = note([(Kind.text, 'a', 0)]);
    expect(n.toJson().containsKey('strokes'), false);
    expect(Note.fromJson(n.toJson()).strokes, isEmpty);

    final copy = n.clone();
    n.strokes = [Stroke(2, const [Offset(1.25, -3), Offset(40, 5)], dotted: true)];
    expect(copy.strokes, isEmpty);
    expect(n.sameAs(copy), false);
    expect(n.sameAs(n.clone()), true);

    final json = n.toJson();
    expect(Note.fromJson(json).toJson(), json);
    json['strokes'] = [
      ...json['strokes'] as List,
      3,
      for (final points in ['', '1', '1 x', '1 NaN', null]) {'color': 0, 'points': points},
      {'color': 99, 'points': '7 8'},
    ];
    final [first, last] = Note.fromJson(json).strokes;
    expect((first.color, first.dotted, first.points.last), (2, true, const Offset(40, 5)));
    expect((last.color, last.dotted, last.points.single), (graphite, false, const Offset(7, 8)));
  });

  test('a stroke is touched anywhere along it, not only at its points', () {
    final s = Stroke(0, const [Offset(0, 0), Offset(100, 0), Offset(100, 100)]);
    expect(s.touches(const Offset(50, 7), 8), true);
    expect(s.touches(const Offset(50, 9), 8), false);
    expect(s.touches(const Offset(30, 70), 8), false); // inside its bounds
    expect(s.touches(const Offset(-20, 0), 8), false);
    final dot = Stroke(0, const [Offset(5, 5)]);
    expect((dot.touches(const Offset(5, 12), 8), dot.touches(const Offset(5, 14), 8)), (true, false));
  });

  test('figures: round trip, bad values, nothing extra for freehand', () {
    final json = Stroke(1, const [Offset(0, 0), Offset(9, 0)], sharp: true, arrows: 2).toJson();
    final back = Stroke.fromJson(json)!;
    expect((back.sharp, back.arrows), (true, 2));
    final bad = Stroke.fromJson({...json, 'sharp': 1, 'arrows': 'x'})!;
    expect((bad.sharp, bad.arrows), (false, 0));
    expect(Stroke(1, const [Offset.zero]).toJson().keys, ['color', 'dotted', 'points']);
  });

  test('strokes are resized from a corner or an end', () {
    final s = Stroke(1, const [Offset(10, 10), Offset(30, 10), Offset(30, 50)], sharp: true, dotted: true);
    final big = s.resize(2, const Offset(50, 90));
    expect(big.points, const [Offset(10, 10), Offset(50, 10), Offset(50, 90)]);
    expect((big.color, big.sharp, big.dotted), (1, true, true));
    expect(s.resize(2, const Offset(-10, 50)).points, const [Offset(10, 10), Offset(-10, 10), Offset(-10, 50)]);
    expect(s.resize(2, const Offset(50, 50), proportional: true).bounds, const Rect.fromLTRB(10, 10, 50, 90));
    expect(s.resize(2, const Offset(10, 10)).bounds.size, const Size(8, 8)); // never flat

    final flat = Stroke(1, const [Offset(0, 5), Offset(10, 5), Offset(20, 5)]);
    expect(flat.resize(1, const Offset(40, 30)).points, const [Offset(0, 5), Offset(20, 5), Offset(40, 5)]);
    expect(flat.resize(1, const Offset(40, 30), proportional: true).points.last, const Offset(40, 5));

    final line = Stroke(1, const [Offset(0, 0), Offset(10, 0)], arrows: 1);
    expect(line.resize(1, const Offset(3, 9)).points, const [Offset(0, 0), Offset(3, 9)]);
    expect(Stroke(1, const [Offset(5, 5)]).handles, isEmpty);
  });

  test('images: round trip, bad values, backspace after one keeps it', () {
    const kind = Kind.image('a.png', 1.5);
    expect(Kind.fromJson(kind.toJson()), kind);
    expect(kind == const Kind.image('b.png', 1.5), false);
    for (final bad in [{'file': '../a.png'}, {'ratio': 0}, {'file': ''}]) {
      expect(() => Kind.fromJson({...kind.toJson(), ...bad}), throwsFormatException);
    }
    final n = Note(id: 'a', blocks: [Block(1, kind, '', 0), Block(2, Kind.text, 'x', 0)]);
    expect(n.backspaceAtStart(1), null);
    expect(n.blocks.length, 2);
  });
}
