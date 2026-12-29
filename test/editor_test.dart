import 'dart:convert';
import 'dart:io';

import 'package:amatl/app.dart';
import 'package:amatl/block_field.dart';
import 'package:amatl/editor.dart';
import 'package:amatl/images.dart';
import 'package:amatl/model.dart';
import 'package:amatl/storage.dart';
import 'package:amatl/widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

late Directory dir;
String? clipboard;

/// Files on the clipboard, and a PNG twice as wide as high.
var copied = <String>[];
final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAADUlEQVR4nGP4z8AARAAI/gH/xp559wAAAABJRU5ErkJggg==');

final onMac = TargetPlatformVariant.only(TargetPlatform.macOS);
final onAndroid = TargetPlatformVariant.only(TargetPlatform.android);

Note stored(String id) => loadAll(dir).firstWhere((n) => n.id == id);
List<(Kind, String)> blocks([String id = 'a']) => [for (final b in stored(id).blocks) (b.kind, b.text)];

/// The field with the focus.
EditableTextState focused(WidgetTester t) =>
    t.stateList<EditableTextState>(find.byType(EditableText)).singleWhere((s) => s.widget.focusNode.hasFocus);
LinkController controller(WidgetTester t) => focused(t).widget.controller as LinkController;

/// Type at the cursor, one character at a time.
Future<void> type(WidgetTester t, String s) async {
  for (final ch in s.characters) {
    final v = focused(t).textEditingValue;
    t.testTextInput.updateEditingValue(v.replaced(v.selection, ch));
    await t.pump();
  }
}

Future<void> press(WidgetTester t, LogicalKeyboardKey key, {bool meta = false, bool shift = false}) async {
  if (meta) await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyEvent(key);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (meta) await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
  await t.pump();
  await t.pump();
}

/// Open the app on note "a" (the newest) and focus its last block.
Future<void> open(WidgetTester t, List<(Kind, String)> blocks) async {
  final a = Note(id: 'a', title: 'A', updatedAt: 2, blocks: []);
  for (final (k, s) in blocks) {
    a.blocks.add(a.block(k, s, 0));
  }
  save(dir, a);
  save(dir, Note.create()
    ..id = 'b'
    ..title = 'Compras'
    ..updatedAt = 1);
  t.view.physicalSize = const Size(1180, 760);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') clipboard = call.arguments['text'] as String;
    if (call.method == 'Clipboard.getData') return {'text': clipboard};
    return null;
  });
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(filesChannel, (call) async {
    if (call.method == 'paste') return copied;
    final {'dir': String to, 'name': String name} = call.arguments as Map;
    for (final i in [1, 2]) {
      File('$to/$name-$i.jpg').writeAsBytesSync(png);
    }
    return [for (final i in [1, 2]) {'file': '$name-$i.jpg', 'ratio': 2.0}];
  });
  await t.pumpWidget(AmatlApp(dir: dir));
  await t.tap(find.byType(EditableText).last);
  await t.pump();
  controller(t).selection = TextSelection.collapsed(offset: controller(t).text.length);
  await t.pump(kDoubleTapTimeout);
}

/// Let an import read and decode its files, which takes real time.
Future<void> imported(WidgetTester t) async {
  for (var i = 0; i < 50 && (i < 2 || find.text('Importando…').evaluate().isNotEmpty); i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump();
  }
  await t.pump();
}

Future<void> drop(WidgetTester t, List<String> paths, Offset at) async {
  t.binding.defaultBinaryMessenger.handlePlatformMessage(filesChannel.name,
      filesChannel.codec.encodeMethodCall(MethodCall('drop', {'paths': paths, 'x': at.dx, 'y': at.dy})), (_) {});
  await imported(t);
}

/// Tap a button by its label.
Future<void> tool(WidgetTester t, String label) async {
  await t.tap(find.bySemanticsLabel(label));
  await t.pump();
}

/// Press, move in two steps and release.
Future<void> draw(WidgetTester t, Offset from, Offset to, [PointerDeviceKind kind = PointerDeviceKind.mouse]) async {
  final pen = await t.startGesture(from, kind: kind);
  await pen.moveTo((from + to) / 2);
  await pen.moveTo(to);
  await pen.up();
  await t.pump();
}

/// Row of a bloc, section or page.
Finder row(String id) => find.byKey(ValueKey(id));

/// Open a row's ⋯ menu and pick an entry, if given.
Future<void> menu(WidgetTester t, String id, String? entry) async {
  await t.tap(find.descendant(of: row(id), matching: find.text('⋯')));
  await t.pump();
  await t.pump();
  if (entry == null) return;
  await t.tap(find.descendant(of: find.byType(MenuBox), matching: find.text(entry)));
  await t.pump();
  await t.pump();
}

/// Drag a row onto the upper (or lower) half of another, or with null below the last row of its column.
Future<void> drag(WidgetTester t, String from, String? to, {bool lower = false}) async {
  final start = t.getCenter(row(from));
  final target = to == null ? Offset(start.dx, 740) : t.getCenter(row(to)) + Offset(0, lower ? 8 : -8);
  final mouse = await t.startGesture(start, kind: PointerDeviceKind.mouse);
  await mouse.moveBy(const Offset(0, 5));
  await mouse.moveTo(target);
  await t.pump();
  await mouse.up();
  await t.pump();
}

/// Open the app with empty pages shown in this order. Their timestamps leave no gaps, so moves must push others down.
Future<void> pages(WidgetTester t, List<String> ids) async {
  for (final (i, id) in ids.indexed) {
    save(dir, Note(id: id, title: id, updatedAt: ids.length - i, blocks: [Block(1, Kind.text, '', 0)]));
  }
  t.view.physicalSize = const Size(1180, 760);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(AmatlApp(dir: dir));
}

/// Ids in the pages column from top to bottom, subpages with a "-".
List<String> shown(WidgetTester t) {
  final ids = {for (final n in loadAll(dir)) n.id};
  final rows = [
    for (final e in find.byWidgetPredicate((w) => w is Padding && w.key is ValueKey<String>).evaluate())
      if ((e.widget as Padding, (e.widget.key! as ValueKey<String>).value) case (final p, final id) when ids.contains(id))
        (t.getTopLeft(find.byWidget(p)).dy, p.padding == EdgeInsets.zero ? id : '-$id'),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final r in rows) r.$2];
}

void main() {
  setUp(() {
    dir = Directory.systemTemp.createTempSync('amatl-test-');
    copied = [];
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('slash filter matches label and keywords', () {
    expect(blockItems('').length, 15);
    expect(blockItems('titulo').length, 4);
    expect(blockItems('Tabla').single.label, 'Tabla');
    expect((blockItems('h2').single.pick as PickKind).kind, const Kind.heading(2));
    expect(blockItems('zzz'), isEmpty);
  });

  test('typed link finds names closed by hand', () {
    const s = 'ver [[ Proyecto Ñ ]]';
    expect(typedLink(s, s.length), (4, 'Proyecto Ñ'));
    expect(typedLink('a [[b]] c]]', 11), null);
    expect(typedLink('[[#ab]]', 7), null); // a stored token, not a name
    expect(typedLink('[[]]', 4), null);
    expect(typedLink('[[x]] y', 7), null);
  });

  test('link menu filters titles', () {
    const titles = {'me': 'Yo', 'a': 'Proyecto Ñandú', 'b': 'Compras'};
    List<String> labels(String q) => [for (final i in linkItems(titles, 'me', q)) i.label];
    expect(labels('ñan'), ['Proyecto Ñandú', 'Crear «ñan»']);
    expect(labels(' compras '), ['Compras']); // exact title: nothing to create
    expect(labels(''), ['Proyecto Ñandú', 'Compras']);
  });

  test('undo caret lands on the change', () {
    Note n(String text) => Note(id: 'a', blocks: [Block(1, Kind.text, text, 0)]);
    const f = (1, 0, 0);
    expect(undoCaret(n('hola mundo cruel'), n('hola mundo')), (f, 10));
    expect(undoCaret(n('hola mundo'), n('hola mundo cruel')), (f, 16));
    expect(undoCaret(n('hola ndo'), n('hola mundo')), (f, 7));
    expect(undoCaret(n('ñ'), n('ó')), (f, 1));
    // No text change (indent/checkbox): leave focus alone.
    expect(undoCaret(n('x')..blocks[0].indent = 1, n('x')), null);
  });

  test('links are one character in the field and survive the round trip', () {
    final c = LinkController();
    const raw = 'x\uE000 [[#a1]](usa) y [[#zz]] [[#a1]]';
    c.setRaw(raw, 11);
    expect(c.raw, raw); // private-use text of the note is kept
    expect(c.text.length, raw.length - 6 - 6 - 6);
    expect(c.rawCursor, 11);
    c.setRaw(raw, 6); // inside the token: after it
    expect(c.rawCursor, 10);
    c.setRaw(raw, 99);
    expect(c.rawCursor, raw.length);
    c.setRaw('😀', 1); // never between the halves of a character
    expect(c.rawCursor, 0);
  });

  testWidgets('typing and Enter create a block; undo restores', (t) async {
    await open(t, [(Kind.text, 'hola')]);
    await type(t, ' ñu');
    await press(t, LogicalKeyboardKey.enter);
    await type(t, 'dos');
    expect(blocks(), [(Kind.text, 'hola ñu'), (Kind.text, 'dos')]);
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect(blocks(), [(Kind.text, 'hola ñu')]);
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect(blocks(), [(Kind.text, 'hola')]);
    await press(t, LogicalKeyboardKey.keyZ, meta: true, shift: true);
    expect(blocks(), [(Kind.text, 'hola ñu')]);
    expect(controller(t).rawCursor, 7);
  }, variant: onMac);

  testWidgets('keys belong to the IME while it composes', (t) async {
    await open(t, [(Kind.text, '')]);
    t.testTextInput.updateEditingValue(const TextEditingValue(
        text: 'ni', selection: TextSelection.collapsed(offset: 2), composing: TextRange(start: 0, end: 2)));
    await t.pump();
    await press(t, LogicalKeyboardKey.enter);
    expect(blocks(), [(Kind.text, 'ni')]);
  }, variant: onMac);

  testWidgets('markdown and slash menu change the kind and keep the keyboard', (t) async {
    await open(t, [(Kind.text, '')]);
    await type(t, '## Uno');
    await press(t, LogicalKeyboardKey.enter);
    await type(t, '/tar');
    expect(find.text('Tareas'), findsOneWidget);
    await press(t, LogicalKeyboardKey.enter);
    await type(t, 'x');
    expect(blocks(), [(const Kind.heading(2), 'Uno'), (const Kind.todo(false), 'x')]);
    await press(t, LogicalKeyboardKey.enter);
    await press(t, LogicalKeyboardKey.enter);
    await type(t, '/');
    await press(t, LogicalKeyboardKey.arrowUp); // wraps to the last entry
    await press(t, LogicalKeyboardKey.arrowUp);
    await t.pump();
    expect(t.getRect(find.text('Tabla')).bottom, lessThan(760));
    await press(t, LogicalKeyboardKey.enter);
    await type(t, 'a');
    await press(t, LogicalKeyboardKey.tab);
    await type(t, 'b');
    expect(stored('a').blocks[2].kind.rows, [
      ['a', 'b', ''],
      ['', '', ''],
    ]);
    await t.tap(find.text('− Columna'));
    await t.pump();
    expect(stored('a').blocks[2].kind.rows[0], ['a', 'b']);
    await t.tap(find.text('Eliminar tabla'));
    await t.pump();
    await press(t, LogicalKeyboardKey.keyZ, meta: true); // works although the focused cell is gone
    expect(stored('a').blocks[2].kind.type, KindType.table);
  }, variant: onMac);

  testWidgets('links: pick, delete whole, copy, create, open', (t) async {
    await open(t, [(Kind.text, 'ver ')]);
    await type(t, '[[comp');
    await press(t, LogicalKeyboardKey.enter);
    await type(t, '(cita)');
    expect(blocks(), [(Kind.text, 'ver [[#b]](cita)')]);
    expect(controller(t).text.length, 'ver '.length + 1 + '(cita)'.length);

    await press(t, LogicalKeyboardKey.keyA, meta: true);
    await press(t, LogicalKeyboardKey.keyC, meta: true);
    expect(clipboard, 'ver [[#b]](cita)');

    controller(t).selection = const TextSelection.collapsed(offset: 5);
    await press(t, LogicalKeyboardKey.backspace);
    expect(blocks(), [(Kind.text, 'ver (cita)')]);
    // Typed and deleted within a second: one undo step.
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect(blocks(), [(Kind.text, 'ver [[#b]]')]);
    await type(t, '(cita)');

    controller(t).selection = TextSelection.collapsed(offset: controller(t).text.length);
    await type(t, ' [[Nueva]]');
    final created = loadAll(dir).singleWhere((n) => n.title == 'Nueva');
    expect(blocks(), [(Kind.text, 'ver [[#b]](cita) [[#${created.id}]]')]);

    final label = find.descendant(of: find.byType(NoteEditor), matching: find.text('Compras'));
    await t.tap(label); // plain click only moves the cursor
    await t.pump();
    expect(find.text('Relaciones entrantes'), findsNothing);
    await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await t.tap(label);
    await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await t.pump(kDoubleTapTimeout);
    expect(find.text('Relaciones entrantes'), findsOneWidget);
    expect(find.textContaining('— cita'), findsOneWidget);
  }, variant: onMac);

  testWidgets('paste splits lines into blocks', (t) async {
    await open(t, [(Kind.text, '')]);
    clipboard = '# T\n- [[#b]]\nfin';
    await press(t, LogicalKeyboardKey.keyV, meta: true);
    expect(blocks(), [(const Kind.heading(1), 'T'), (Kind.bullet, '[[#b]]'), (Kind.text, 'fin')]);
    await press(t, LogicalKeyboardKey.arrowUp);
    expect(controller(t).raw, '[[#b]]');
    await press(t, LogicalKeyboardKey.arrowUp);
    await press(t, LogicalKeyboardKey.arrowUp);
    expect(controller(t).raw, 'A'); // the title
    clipboard = 'uno\ndos';
    await press(t, LogicalKeyboardKey.keyV, meta: true);
    expect(stored('a').title, 'Auno dos');
  }, variant: onMac);

  testWidgets('formulas show their code only while edited', (t) async {
    await open(t, [(const Kind.heading(1), r'Si $x^2$ vale'), (Kind.text, '')]);
    final math = find.byType(Math);
    expect(math, findsOneWidget);
    expect(find.text(r'Si $x^2$ vale'), findsNothing);
    // On the formula, the cursor goes to the end of its code; on the text, where clicked.
    await t.tap(math);
    await t.pump(kDoubleTapTimeout);
    expect(math, findsNothing);
    await type(t, '+1');
    expect(blocks().first.$2, r'Si $x^2+1$ vale');
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(math, findsOneWidget);
    await t.tapAt(t.getRect(math).centerRight + const Offset(300, 0));
    await t.pump(kDoubleTapTimeout);
    await type(t, '!');
    expect(blocks().first.$2, r'Si $x^2+1$ vale!');
    await press(t, LogicalKeyboardKey.arrowDown);
    await t.tapAt(t.getRect(math).centerLeft - const Offset(1, 0));
    await t.pump(kDoubleTapTimeout);
    await type(t, 'a ');
    expect(blocks().first.$2, r'Si a $x^2+1$ vale!');

    // The title stays as typed.
    await t.tap(find.byType(EditableText).at(1));
    await t.pump(kDoubleTapTimeout);
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(t.takeException(), null);
  }, variant: onMac);

  testWidgets('equation blocks: made by typing or from the menu, brackets are not links', (t) async {
    await open(t, [(Kind.text, '')]);
    await type(t, r'$$[[1,2]]');
    expect(blocks(), [(Kind.equation, '[[1,2]]')]);
    expect(loadAll(dir).length, 2);
    clipboard = '\$\$\n+ 1\n\$\$';
    await press(t, LogicalKeyboardKey.keyV, meta: true);
    expect(blocks().single.$1, Kind.equation);
    expect(blocks().single.$2, contains('+ 1'));
    expect(blocks().single.$2, isNot(contains(r'$')));
    await press(t, LogicalKeyboardKey.enter);
    expect(find.byType(Math), findsOneWidget);
    await type(t, '/ecu');
    await press(t, LogicalKeyboardKey.enter);
    await type(t, r'\frac{');
    await press(t, LogicalKeyboardKey.enter);
    // Invalid: the code, still clickable.
    expect(find.byType(Math), findsOneWidget);
    await t.tap(find.text(r'\frac{').hitTestable());
    await t.pump(kDoubleTapTimeout);
    await type(t, '1}{2}');
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(find.byType(Math), findsNWidgets(2));
    // Far wider than the box: shrinks.
    await t.tap(find.byType(Math).last);
    await t.pump(kDoubleTapTimeout);
    await type(t, '+x' * 100);
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(t.takeException(), null);
    expect(t.getRect(find.byType(Math).last).width, lessThan(668));
  }, variant: onMac);

  testWidgets('formulas in table cells, next to links, but not in the title', (t) async {
    final a = Note(id: 'a', title: r'$t$', updatedAt: 2, blocks: []);
    a.blocks
      ..add(a.block(const Kind.table([[r'$c$', 'x']]), '', 0))
      ..add(a.block(Kind.text, r'[[#a]](ver) y $z$', 0));
    save(dir, a);
    await t.pumpWidget(AmatlApp(dir: dir));
    expect(find.byType(Math), findsNWidgets(2));
    expect(t.takeException(), null);
    await t.tap(find.byType(Math).first);
    await t.pump(kDoubleTapTimeout);
    await type(t, '2');
    expect(stored('a').blocks[0].kind.rows, [[r'$c2$', 'x']]);
  }, variant: onMac);

  testWidgets('arrows leave a wrapped block only from its edge lines', (t) async {
    await open(t, [(Kind.text, 'arriba'), (Kind.text, 'palabra ' * 40)]);
    await press(t, LogicalKeyboardKey.arrowUp);
    expect(controller(t).raw, startsWith('palabra'));
    for (var i = 0; i < 10; i++) {
      await press(t, LogicalKeyboardKey.arrowUp);
      if (controller(t).raw == 'arriba') break;
    }
    expect(controller(t).raw, 'arriba');
  }, variant: onMac);

  testWidgets('dragging the handle moves the block', (t) async {
    await open(t, [(Kind.text, 'uno'), (Kind.text, 'dos')]);
    final mouse = await t.startGesture(t.getCenter(find.text('⋮⋮').last), kind: PointerDeviceKind.mouse);
    await mouse.moveBy(const Offset(0, -10));
    await mouse.moveTo(t.getCenter(find.text('⋮⋮').first) + const Offset(40, 0));
    await t.pump();
    await mouse.up();
    await t.pump();
    expect(blocks(), [(Kind.text, 'dos'), (Kind.text, 'uno')]);
  }, variant: onMac);

  testWidgets('a click on the empty canvas writes there; left empty, nothing stays', (t) async {
    await open(t, [(Kind.text, 'hola')]);
    await t.tapAt(const Offset(800, 500));
    await t.pump(kDoubleTapTimeout);
    await t.tapAt(const Offset(700, 400));
    await t.pump(kDoubleTapTimeout);
    expect(stored('a').boxes, [Box.first]);
    expect(find.descendant(of: find.byType(NoteEditor), matching: find.byType(EditableText)), findsNWidgets(3));
    expect(t.getRect(find.byType(EditableText).last).contains(const Offset(701, 400)), true);
    await type(t, 'nota');
    expect(blocks(), [(Kind.text, 'hola'), (Kind.text, 'nota')]);
    final box = stored('a').boxes.last;
    expect(stored('a').blocks.last.box, box.id);

    await press(t, LogicalKeyboardKey.arrowUp); // not into the other box
    expect(controller(t).raw, 'A');
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect(stored('a').boxes, [Box.first]);
  }, variant: onMac);

  testWidgets('boxes move and resize, one undo each', (t) async {
    await open(t, [(Kind.text, 'hola')]);
    final area = t.getRect(find.byKey(const ValueKey(0)));
    Future<void> dragBy(Offset from, Offset by) async {
      final mouse = await t.startGesture(from, kind: PointerDeviceKind.mouse);
      await mouse.moveBy(by / 2);
      await t.pump();
      await mouse.moveBy(by / 2);
      await mouse.up();
      await t.pump();
    }

    await dragBy(area.topCenter + const Offset(0, 6), const Offset(100, 60));
    expect(stored('a').boxes, const [Box(0, 100, 60, 668)]);
    await dragBy(area.topCenter + const Offset(100, 66), const Offset(-150, 0)); // stops at the edge
    expect(stored('a').boxes, const [Box(0, 0, 60, 668)]);
    await dragBy(area.topRight + const Offset(-4, 80), const Offset(-200, 0));
    expect(stored('a').boxes, const [Box(0, 0, 60, 468)]);
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect(stored('a').boxes, const [Box(0, 100, 60, 668)]);
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect(stored('a').boxes, [Box.first]);
  }, variant: onMac);

  testWidgets('a block dropped on the canvas gets its own box, and can go back', (t) async {
    await open(t, [(Kind.text, 'uno'), (Kind.text, 'dos')]);
    Future<void> dropAt(Offset to) async {
      final mouse = await t.startGesture(t.getCenter(find.text('⋮⋮').last), kind: PointerDeviceKind.mouse);
      await mouse.moveBy(const Offset(0, 10));
      await mouse.moveTo(to);
      await t.pump();
      await mouse.up();
      await t.pump();
    }

    await dropAt(const Offset(700, 400));
    expect([for (final b in stored('a').blocks) (b.text, b.box)], [('uno', 0), ('dos', 1)]);
    final first = t.getRect(find.byKey(const ValueKey(0)).first);
    await dropAt(first.bottomCenter - const Offset(0, 6));
    expect([for (final b in stored('a').blocks) (b.text, b.box)], [('uno', 0), ('dos', 0)]);
    expect(stored('a').boxes, [Box.first]);
  }, variant: onMac);

  testWidgets('two fingers scroll the canvas diagonally, also over a box handle', (t) async {
    await open(t, [(Kind.text, 'hola')]);
    // Reaches past the window on both sides.
    final area = t.getRect(find.byKey(const ValueKey(0)));
    final mouse = await t.startGesture(area.topCenter + const Offset(0, 6), kind: PointerDeviceKind.mouse);
    await mouse.moveBy(const Offset(200, 500));
    await mouse.up();
    await t.pump();
    final title = find.descendant(of: find.byType(NoteEditor), matching: find.text('A'));
    for (final at in [const Offset(800, 300), area.topCenter + const Offset(100, 500)]) {
      final before = t.getTopLeft(title);
      final pad = await t.createGesture(kind: PointerDeviceKind.trackpad);
      await pad.panZoomStart(at);
      await pad.panZoomUpdate(at, pan: const Offset(-30, -30));
      await pad.panZoomUpdate(at, pan: const Offset(-60, -60));
      await pad.panZoomEnd();
      await t.pump();
      final moved = t.getTopLeft(title) - before;
      expect(moved.dx, lessThan(-20));
      expect(moved.dy, lessThan(-20));
    }
    expect(stored('a').boxes, const [Box(0, 200, 500, 668)]);
  }, variant: onMac);

  testWidgets('a short page scrolls sideways, and the canvas follows the cursor', (t) async {
    await open(t, [(Kind.text, 'hola')]);
    final title = find.descendant(of: find.byType(NoteEditor), matching: find.text('A'));
    final before = t.getTopLeft(title);
    final pad = await t.createGesture(kind: PointerDeviceKind.trackpad);
    await pad.panZoomStart(const Offset(800, 400));
    await pad.panZoomUpdate(const Offset(800, 400), pan: const Offset(-40, 0));
    await pad.panZoomUpdate(const Offset(800, 400), pan: const Offset(-80, 0));
    await pad.panZoomEnd();
    await t.pump();
    expect(t.getTopLeft(title).dx, lessThan(before.dx - 20));
    expect(t.getTopLeft(title).dy, before.dy);

    await t.tapAt(const Offset(1100, 740));
    await t.pump(kDoubleTapTimeout);
    await type(t, 'palabras que no caben');
    for (var i = 0; i < 4; i++) {
      await press(t, LogicalKeyboardKey.enter);
      await type(t, 'otra');
    }
    await t.pumpAndSettle();
    final render = focused(t).renderEditable;
    final caret = render.localToGlobal(render.getLocalRectForCaret(render.selection!.extent).bottomRight);
    expect(caret.dx, lessThan(1180));
    expect(caret.dy, lessThan(760));
  }, variant: onMac);

  testWidgets('strokes are drawn over the text, erased whole, and undone one by one', (t) async {
    await open(t, [(Kind.text, 'hola')]);
    final box = t.getRect(find.byKey(const ValueKey(0)));
    await tool(t, 'Trazo sólido');
    await draw(t, box.topLeft + const Offset(50, 6), box.topLeft + const Offset(250, 6)); // over the move strip
    await tool(t, 'Trazo punteado');
    await tool(t, 'Verde');
    await draw(t, const Offset(600, 400), const Offset(800, 400), PointerDeviceKind.stylus);
    await t.tapAt(const Offset(600, 500), kind: PointerDeviceKind.mouse);
    await t.pump();
    await draw(t, const Offset(600, 300), const Offset(800, 300), PointerDeviceKind.touch); // a palm: scrolls
    await t.pumpAndSettle();
    expect([for (final s in stored('a').strokes) (s.color, s.dotted, s.points.length)],
        [(graphite, false, 3), (6, true, 3), (6, true, 1)]);
    expect(stored('a').strokes.first.points, const [Offset(50, -6), Offset(150, -6), Offset(250, -6)]);
    expect(stored('a').boxes, [Box.first]);
    expect(t.stateList<EditableTextState>(find.byType(EditableText)).any((s) => s.widget.focusNode.hasFocus), false);

    // Fast across the second one: no event falls on it.
    await tool(t, 'Borrar trazos');
    await draw(t, const Offset(700, 340), const Offset(700, 470));
    expect([for (final s in stored('a').strokes) s.points.length], [3, 1]);
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect(stored('a').strokes.length, 3);
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect(stored('a').strokes.length, 2);
    await press(t, LogicalKeyboardKey.keyZ, meta: true, shift: true);
    expect(stored('a').strokes.length, 3);

    final title = find.descendant(of: find.byType(NoteEditor), matching: find.text('A'));
    final before = t.getTopLeft(title).dx;
    final pad = await t.createGesture(kind: PointerDeviceKind.trackpad);
    await pad.panZoomStart(const Offset(800, 400));
    await pad.panZoomUpdate(const Offset(800, 400), pan: const Offset(-40, 0));
    await pad.panZoomUpdate(const Offset(800, 400), pan: const Offset(-80, 0));
    await pad.panZoomEnd();
    await t.pump();
    expect(t.getTopLeft(title).dx, lessThan(before - 20));

    await tool(t, 'Escribir texto');
    await t.tapAt(const Offset(600, 400)); // the ink lets clicks through
    await t.pump(kDoubleTapTimeout);
    await type(t, 'nota');
    expect(blocks(), [(Kind.text, 'hola'), (Kind.text, 'nota')]);
    expect(stored('a').strokes.length, 3);
  }, variant: onMac);

  testWidgets('holding the pen still corrects the stroke; undo gives it back', (t) async {
    await open(t, [(Kind.text, 'hola')]);
    await tool(t, 'Trazo punteado');
    Future<TestGesture> wobbly(double y) async {
      final pen = await t.startGesture(Offset(600, y), kind: PointerDeviceKind.stylus);
      for (final (dx, dy) in const [(50.0, 4.0), (100.0, -3.0), (150.0, 4.0), (200.0, 2.0)]) {
        await pen.moveTo(Offset(600 + dx, y + dy));
      }
      return pen;
    }

    final quick = await wobbly(300);
    await t.pump(const Duration(milliseconds: 400));
    await quick.up();
    await t.pump(const Duration(seconds: 1));
    expect(stored('a').strokes.single.points.length, 5);

    final held = await wobbly(400);
    await t.pump(const Duration(milliseconds: 300));
    await held.moveBy(const Offset(2, 1)); // a shaky hand
    await t.pump(const Duration(milliseconds: 300));
    await held.moveBy(const Offset(60, 60)); // already done
    await held.up();
    await t.pump();
    final fixed = stored('a').strokes.last;
    expect((fixed.points.length, fixed.sharp, fixed.dotted), (2, true, true));
    expect(fixed.points[0].dy, fixed.points[1].dy);
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect([for (final s in stored('a').strokes) s.points.length], [5, 6]);
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect(stored('a').strokes.length, 1);
  }, variant: onMac);

  testWidgets('figures are made by dragging or tapping, then moved and resized', (t) async {
    await open(t, [(Kind.text, 'hola')]);
    Rect last() => stored('a').strokes.last.bounds;
    await tool(t, 'Figuras');
    await tool(t, 'Triángulo');
    await tool(t, 'Verde');
    await draw(t, const Offset(600, 300), const Offset(700, 380));
    expect((stored('a').strokes.single.color, last().size), (6, const Size(100, 80)));
    final made = last();

    // Selected already: its corner resizes, its inside moves, each with its undo.
    await draw(t, const Offset(702, 381), const Offset(752, 401));
    expect(last(), made.topLeft & const Size(150, 100));
    await draw(t, const Offset(675, 360), const Offset(685, 380));
    expect(last(), made.topLeft + const Offset(10, 20) & const Size(150, 100));
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect(last(), made.topLeft & const Size(150, 100));
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect(last(), made);
    await draw(t, const Offset(650, 350), const Offset(660, 350)); // no longer selected: only its outline
    expect(last(), made);
    await draw(t, const Offset(650, 380), const Offset(660, 380));
    expect(last(), made.shift(const Offset(10, 0)));

    await tool(t, 'Figuras');
    await tool(t, 'Elipse');
    await t.tapAt(const Offset(800, 300), kind: PointerDeviceKind.mouse);
    await t.pump();
    expect(last().size, const Size(120, 120));
    await tool(t, 'Figuras');
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await draw(t, const Offset(800, 500), const Offset(860, 520));
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(last().size, const Size(60, 60));

    // Freehand too, and the stylus still draws over the text.
    await tool(t, 'Escribir texto');
    await draw(t, const Offset(600, 600), const Offset(700, 640), PointerDeviceKind.stylus);
    expect((stored('a').strokes.last.sharp, stored('a').strokes.last.points.length), (false, 3));
    await tool(t, 'Seleccionar');
    await t.tapAt(const Offset(650, 620), kind: PointerDeviceKind.mouse);
    await t.pump();
    await draw(t, const Offset(700, 640), const Offset(720, 680));
    expect(last().size, const Size(120, 80));
    expect(t.takeException(), null);
  }, variant: onMac);

  testWidgets('a box takes along the strokes centered on it, in one undo', (t) async {
    await open(t, [(Kind.text, 'hola')]);
    await tool(t, 'Trazo sólido');
    final box = t.getRect(find.byKey(const ValueKey(0)));
    await draw(t, box.topLeft + const Offset(50, 20), box.topLeft + const Offset(150, 20));
    await draw(t, const Offset(600, 500), const Offset(700, 500));
    await tool(t, 'Escribir texto');
    final [inside, outside] = [for (final s in stored('a').strokes) s.points];

    // Up and left it stops at the edge, and the stroke with it.
    await draw(t, box.topCenter + const Offset(0, 6), box.topCenter + const Offset(100, 66));
    await draw(t, box.topCenter + const Offset(100, 66), box.topCenter + const Offset(-50, 66));
    expect(stored('a').boxes, const [Box(0, 0, 60, 668)]);
    expect([for (final s in stored('a').strokes) s.points], [
      [for (final p in inside) p + const Offset(0, 60)],
      outside,
    ]);
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect(stored('a').boxes, [Box.first]);
    expect([for (final s in stored('a').strokes) s.points], [inside, outside]);

    await draw(t, box.topRight + const Offset(-4, 20), box.topRight + const Offset(-204, 20));
    expect(stored('a').boxes.single.w, 468);
    expect([for (final s in stored('a').strokes) s.points], [inside, outside]);
  }, variant: onMac);

  testWidgets('a box has even margins, and its text stays where strokes expect it', (t) async {
    await open(t, [(Kind.text, 'hola')]);
    final box = t.getRect(find.byKey(const ValueKey(0)));
    final field = t.getRect(find.byType(EditableText).last);
    // 1 px is the border; at the top, 12 of strip, 12 of air and 1 of the block.
    expect((field.left - box.left, box.right - field.right), (21, 21));
    expect((field.top - box.top, box.bottom - field.bottom), (26, 13));
    // Strokes are saved from the canvas origin, where the text has always been at (21, 14).
    await tool(t, 'Trazo sólido');
    await draw(t, field.topLeft, field.topLeft + const Offset(100, 0));
    expect(stored('a').strokes.single.points.first, const Offset(21, 14));
  }, variant: onMac);

  testWidgets('the menu folds; searching opens it, and folding keeps the name being typed', (t) async {
    await open(t, [(Kind.text, 'hola')]);
    final wide = t.getSize(find.byType(NoteEditor)).width;
    await tool(t, 'Ocultar menú');
    expect(find.text('Blocs'), findsNothing);
    expect(t.getSize(find.byType(NoteEditor)).width, wide + 452);

    await press(t, LogicalKeyboardKey.keyK, meta: true);
    expect(find.text('Blocs'), findsOneWidget);
    expect(focused(t).widget.focusNode, t.widget<SearchField>(find.byType(SearchField)).focus);

    await menu(t, 'general', 'Cambiar nombre');
    await t.enterText(find.descendant(of: row('general'), matching: find.byType(EditableText)), 'Ideas');
    await tool(t, 'Ocultar menú');
    await t.pump();
    await tool(t, 'Mostrar menú');
    expect(loadBlocs(dir).single.sections.single.name, 'Ideas');
    expect(find.byType(RenameField), findsNothing);
  }, variant: onMac);

  testWidgets('on a phone the menu floats and closes on choosing a page, outside it or going back', (t) async {
    await open(t, [(Kind.text, 'hola')]);
    t.view.physicalSize = const Size(360, 740);
    await t.pump();
    final blocs = find.text('Blocs');
    expect(blocs, findsNothing);
    expect(t.getSize(find.byType(NoteEditor)).width, 360);

    await tool(t, 'Mostrar menú');
    expect(t.getSize(find.byType(NoteEditor)).width, 360);
    await t.pump();
    expect(t.testTextInput.isVisible, false);
    await t.tap(row('general'));
    await t.pump();
    expect(blocs, findsOneWidget);
    await t.tap(row('a')); // already open
    await t.pump();
    expect(blocs, findsNothing);

    await tool(t, 'Mostrar menú');
    await t.binding.handlePopRoute();
    await t.pump();
    expect(blocs, findsNothing);

    t.view.physicalSize = const Size(600, 740);
    await t.pump();
    await tool(t, 'Mostrar menú');
    await t.tapAt(const Offset(550, 400));
    await t.pump();
    expect(blocs, findsNothing);
  }, variant: onAndroid);

  testWidgets('a box is deleted with its text and strokes, in one undo', (t) async {
    await open(t, [(const Kind.toggle(false), 'hola')]);
    await t.tapAt(const Offset(700, 400));
    await t.pump(kDoubleTapTimeout);
    await type(t, 'nota');
    await tool(t, 'Trazo sólido');
    final box = t.getRect(find.byKey(const ValueKey(0)));
    await draw(t, box.topLeft + const Offset(50, 20), box.topLeft + const Offset(150, 20));
    await draw(t, const Offset(600, 600), const Offset(700, 600));
    await tool(t, 'Escribir texto');
    final before = stored('a');

    await t.tap(find.bySemanticsLabel('Eliminar caja').first);
    await t.pump();
    expect(blocks(), [(Kind.text, 'nota')]);
    expect(stored('a').boxes, [before.boxes.last]);
    expect(stored('a').strokes.single.points, before.strokes.last.points);
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect(blocks(), [(const Kind.toggle(false), 'hola'), (Kind.text, 'nota')]);
    expect(stored('a').boxes, before.boxes);
    expect(stored('a').strokes.length, 2);

    // Also the one being written in, and the last one.
    await t.tap(find.text('nota'));
    await t.pump(kDoubleTapTimeout);
    await t.tap(find.bySemanticsLabel('Eliminar caja').last);
    await t.pump();
    await t.tap(find.bySemanticsLabel('Eliminar caja'));
    await t.pump();
    expect(blocks(), isEmpty);
    expect(stored('a').boxes, isEmpty);
    await t.tapAt(const Offset(700, 400));
    await t.pump(kDoubleTapTimeout);
    await type(t, 'otra');
    expect(blocks(), [(Kind.text, 'otra')]);
  }, variant: onMac);

  testWidgets('images and PDFs are pasted and dropped, one undo each', (t) async {
    await open(t, [(Kind.text, 'hola')]);
    final image = File('${dir.path}/foto.png')..writeAsBytesSync(png);
    final pdf = File('${dir.path}/doc.pdf')..writeAsStringSync('%PDF-1.4');
    List<KindType> kinds() => [for (final (k, _) in blocks()) k.type];

    copied = [image.path];
    await press(t, LogicalKeyboardKey.keyV, meta: true);
    await imported(t);
    expect(kinds(), [KindType.text, KindType.image, KindType.text]);
    final kind = blocks()[1].$1;
    expect(kind.ratio, 2);
    expect(File('${dir.path}/images/${kind.file}').readAsBytesSync(), png);
    final shown = t.getSize(find.byType(PageImage));
    expect(shown.width, shown.height * 2);
    await type(t, 'x'); // the cursor went below it
    expect(blocks().last.$2, 'x');
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect(kinds(), [KindType.text]);

    // While drawing, below everything.
    await tool(t, 'Trazo sólido');
    await press(t, LogicalKeyboardKey.keyV, meta: true);
    await imported(t);
    expect(stored('a').boxes.length, 2);
    expect(stored('a').boxes.last.y, greaterThan(0));
    await press(t, LogicalKeyboardKey.keyZ, meta: true);

    // On an empty spot, a box; on a box, at its end.
    await drop(t, [pdf.path], const Offset(600, 400));
    expect(kinds(), [KindType.text, KindType.image, KindType.image]);
    expect(stored('a').boxes.length, 2);
    await drop(t, [image.path], t.getCenter(find.text('hola')));
    expect([for (final b in stored('a').blocks) b.box], [0, 0, 1, 1]);
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect(kinds(), [KindType.text]);

    // The good ones go in, and the bad one is told.
    final bad = File('${dir.path}/mala.png')..writeAsStringSync('no');
    await drop(t, [bad.path, image.path], const Offset(600, 400));
    expect(kinds(), [KindType.text, KindType.image]);
    expect(find.textContaining('mala.png'), findsOneWidget);
  }, variant: onMac);

  testWidgets('strokes over images scale with their box', (t) async {
    await open(t, [(Kind.text, '')]);
    final pdf = File('${dir.path}/doc.pdf')..writeAsStringSync('%PDF-1.4');
    await drop(t, [pdf.path], t.getCenter(find.byType(EditableText).last));
    Rect last() => t.getRect(find.byType(PageImage).last);
    final before = last();
    await tool(t, 'Trazo sólido');
    await draw(t, before.topLeft, before.bottomRight);
    final start = stored('a').strokes.single.points.first;
    await tool(t, 'Escribir texto');
    final box = stored('a').boxes.single;
    final area = t.getRect(find.byKey(ValueKey(box.id)));
    await draw(t, area.topRight + const Offset(-4, 60), area.topRight + const Offset(-204, 60));
    expect(stored('a').boxes.single.w, box.w - 200);
    // Still from corner to corner of the second page.
    final ink = stored('a').strokes.single.bounds;
    expect(ink.width, moreOrLessEquals(last().width, epsilon: 0.2));
    expect(ink.height, moreOrLessEquals(last().height, epsilon: 0.2));
    expect((ink.topLeft - start - (last().topLeft - before.topLeft)).distance, lessThan(0.2));
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect(stored('a').boxes.single, box);
  }, variant: onMac);

  testWidgets('images far from the visible part are not loaded', (t) async {
    await open(t, [(Kind.text, ''), for (var i = 0; i < 12; i++) (Kind.image('$i.png', 1), '')]);
    await t.pump();
    final loaded = find.byType(Image).evaluate().length;
    expect(loaded, inInclusiveRange(1, 6));
    expect(find.byType(PageImage), findsNWidgets(12));
  }, variant: onMac);

  testWidgets('tool and color stay when changing page; the bar undoes', (t) async {
    await open(t, [(Kind.text, 'hola')]);
    await tool(t, 'Trazo punteado');
    await tool(t, 'Verde');
    await t.tap(row('b'));
    await t.pump();
    await draw(t, const Offset(600, 400), const Offset(700, 400));
    expect([for (final s in stored('b').strokes) (s.color, s.dotted)], [(6, true)]);
    await tool(t, 'Deshacer');
    expect(stored('b').strokes, isEmpty);
    await tool(t, 'Deshacer'); // nothing left: does nothing
    await tool(t, 'Rehacer');
    expect(stored('b').strokes.length, 1);
  }, variant: onMac);

  testWidgets('a stylus draws with the text tool, and the palm does not scroll', (t) async {
    await open(t, [(Kind.text, 'hola')]);
    final title = find.descendant(of: find.byType(NoteEditor), matching: find.text('A'));
    final at = t.getTopLeft(title);
    // The palm lands first, already scrolling, and keeps moving with the pen.
    final palm = await t.startGesture(const Offset(900, 600), kind: PointerDeviceKind.touch);
    await palm.moveBy(const Offset(-40, 0));
    await palm.moveBy(const Offset(-40, 0));
    await t.pump();
    final scrolled = t.getTopLeft(title);
    expect(scrolled.dx, lessThan(at.dx));
    final pen = await t.startGesture(t.getCenter(find.text('hola')), kind: PointerDeviceKind.stylus);
    final late = await t.startGesture(const Offset(800, 600), pointer: 99, kind: PointerDeviceKind.touch);
    for (var i = 0; i < 4; i++) {
      await pen.moveBy(const Offset(20, 0));
      await palm.moveBy(const Offset(-20, 0));
      await late.moveBy(const Offset(-20, 0));
      await t.pump();
    }
    await palm.up();
    await late.up();
    await t.pump(const Duration(milliseconds: 100));
    expect(t.getTopLeft(title), scrolled);
    await pen.up();
    await t.pump();
    expect(stored('a').strokes.single.points.length, 5);

    // The next finger does scroll, and never draws.
    await draw(t, const Offset(900, 600), const Offset(1000, 600), PointerDeviceKind.touch);
    await t.pumpAndSettle();
    expect(t.getTopLeft(title).dx, greaterThan(scrolled.dx));
    expect(stored('a').strokes.length, 1);
  }, variant: onAndroid);

  testWidgets('a finger draws, erases, and makes and moves figures; not with the text tool', (t) async {
    await open(t, [(Kind.text, 'hola')]);
    const touch = PointerDeviceKind.touch;
    await draw(t, const Offset(700, 300), const Offset(800, 300), touch);
    await t.pumpAndSettle();
    expect(stored('a').strokes, isEmpty);

    await tool(t, 'Trazo sólido');
    await draw(t, const Offset(700, 300), const Offset(800, 300), touch);
    expect(stored('a').strokes.single.points.length, 3);
    await tool(t, 'Borrar trazos');
    await draw(t, const Offset(750, 312), const Offset(760, 312), touch); // near is enough
    expect(stored('a').strokes, isEmpty);
    await tool(t, 'Figuras');
    await draw(t, const Offset(700, 300), const Offset(800, 400), touch);
    final made = stored('a').strokes.single.bounds;
    await draw(t, const Offset(750, 350), const Offset(770, 380), touch);
    expect(stored('a').strokes.single.bounds, made.shift(const Offset(20, 30)));
  }, variant: onAndroid);

  testWidgets('two fingers scroll while drawing and leave no trace; a late one is a palm', (t) async {
    await open(t, [for (var i = 0; i < 24; i++) (Kind.text, 'línea $i')]);
    final title = find.descendant(of: find.byType(NoteEditor), matching: find.text('A'));
    final start = t.getTopLeft(title).dy;
    Future<TestGesture> finger(Offset at, int ms) async {
      final f = await t.createGesture(kind: PointerDeviceKind.touch);
      await f.down(at, timeStamp: Duration(milliseconds: ms));
      return f;
    }

    await tool(t, 'Trazo sólido');
    await draw(t, const Offset(700, 300), const Offset(800, 300), PointerDeviceKind.touch);
    final kept = stored('a').strokes.single.points;
    for (final label in ['Borrar trazos', 'Trazo sólido']) {
      await tool(t, label);
      final before = t.getTopLeft(title).dy;
      final one = await finger(const Offset(750, 300), 1000);
      final two = await finger(const Offset(850, 300), 1100);
      for (final f in [one, two, one, two]) {
        await f.moveBy(const Offset(0, -40));
      }
      await one.up();
      await two.moveBy(const Offset(0, -40)); // the one left does nothing
      await two.up();
      await t.pump();
      expect(t.getTopLeft(title).dy, before - 80);
      expect(stored('a').strokes.single.points, kept);
      // Back, for the next one to start on the stroke.
      final (a, b) = (await finger(const Offset(750, 220), 2000), await finger(const Offset(850, 220), 2100));
      await a.moveBy(const Offset(0, 80));
      await b.moveBy(const Offset(0, 80));
      await a.up();
      await b.up();
      await t.pump();
      expect(t.getTopLeft(title).dy, start);
    }

    final pen = await finger(const Offset(700, 400), 3000);
    await pen.moveBy(const Offset(50, 0));
    final palm = await finger(const Offset(900, 600), 3500);
    await palm.moveBy(const Offset(0, 50));
    await pen.moveBy(const Offset(50, 0));
    await pen.up();
    await palm.up();
    await t.pump();
    expect(stored('a').strokes.length, 2);
    expect(stored('a').strokes.last.points.length, 3);
    expect(t.getTopLeft(title).dy, start);

    // The stylus takes over from a palm that got there first, and fingers no longer draw.
    final first = await finger(const Offset(900, 600), 5000);
    await draw(t, const Offset(700, 500), const Offset(800, 500), PointerDeviceKind.stylus);
    await first.moveBy(const Offset(0, 30));
    await first.up();
    await draw(t, const Offset(700, 600), const Offset(800, 600), PointerDeviceKind.touch);
    await t.pumpAndSettle();
    expect(stored('a').strokes.length, 3);
  }, variant: onAndroid);

  testWidgets('a finger moves a box and a block from around their handles; a tap there writes', (t) async {
    await open(t, [(Kind.text, 'uno'), (Kind.text, 'dos')]);
    final box = t.getRect(find.byKey(const ValueKey(0)));
    await draw(t, box.topCenter + const Offset(0, 20), box.topCenter + const Offset(100, 80), PointerDeviceKind.touch);
    expect(stored('a').boxes.single, const Box(0, 100, 60, 668));
    await t.pumpAndSettle();

    final uno = t.getRect(find.byType(EditableText).at(t.widgetList(find.byType(EditableText)).length - 2));
    final dos = t.getRect(find.byType(EditableText).last);
    await t.tapAt(uno.centerLeft + const Offset(6, 0));
    await t.pump(kDoubleTapTimeout);
    expect(controller(t).text, 'uno');
    await draw(t, dos.centerLeft + const Offset(6, 0), uno.centerLeft + const Offset(6, 0), PointerDeviceKind.touch);
    await t.pumpAndSettle();
    expect(blocks(), [(Kind.text, 'dos'), (Kind.text, 'uno')]);
  }, variant: onAndroid);

  testWidgets('Enter on the on-screen keyboard makes a block; the row menu shows without hover', (t) async {
    await open(t, [(Kind.text, 'uno')]);
    await t.testTextInput.receiveAction(TextInputAction.next);
    await t.pump();
    await type(t, 'dos');
    expect(blocks(), [(Kind.text, 'uno'), (Kind.text, 'dos')]);
    final dots = find.descendant(of: row('a'), matching: find.text('⋯'));
    expect(t.widget<Opacity>(find.ancestor(of: dots, matching: find.byType(Opacity)).first).opacity, 1);
  }, variant: onAndroid);

  testWidgets('a heavy page is saved after a pause or on hiding, and stays deleted', (t) async {
    await open(t, [(Kind.text, 'hola')]);
    save(dir, stored('a')..strokes = [for (var i = 0; i < heavyPage; i++) Stroke(0, [Offset(700, i * 1.0)])]);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(AmatlApp(dir: dir));
    await tool(t, 'Trazo sólido');
    int saved() => stored('a').strokes.length - heavyPage;

    await draw(t, const Offset(600, 400), const Offset(700, 400));
    expect(saved(), 0);
    await t.pump(const Duration(seconds: 1));
    expect(saved(), 1);

    await draw(t, const Offset(600, 450), const Offset(700, 450));
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }
    expect(saved(), 2);
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(s);
    }

    await draw(t, const Offset(600, 500), const Offset(700, 500));
    await menu(t, 'a', 'Eliminar página');
    await t.pump(const Duration(seconds: 2));
    expect(loadAll(dir).map((n) => n.id), ['b']);
  }, variant: onMac);

  testWidgets('new note takes the focus; delete from the row menu', (t) async {
    await open(t, [(Kind.text, '')]);
    await press(t, LogicalKeyboardKey.keyN, meta: true);
    await type(t, 'Hola');
    expect(loadAll(dir).first.title, 'Hola');
    await t.tap(find.text('⋯').at(2));
    await t.pump();
    await t.tap(find.text('⋯').at(2)); // clicking the button again closes it
    await t.pump();
    expect(find.text('Eliminar página'), findsNothing);
    await t.tap(find.text('⋯').at(2));
    await t.pump();
    await t.tap(find.text('Eliminar página'));
    await t.pump();
    expect([for (final n in loadAll(dir)) n.id], ['a', 'b']);
    for (var i = 0; i < 2; i++) {
      await t.tap(find.text('⋯').at(2));
      await t.pump();
      await t.tap(find.text('Eliminar página'));
      await t.pump();
    }
    expect(find.text('No hay páginas'), findsOneWidget);
  }, variant: onMac);

  testWidgets('pages without a section show in the default one', (t) async {
    await open(t, [(Kind.text, '')]);
    expect(find.text('Mi bloc'), findsOneWidget);
    expect(row('general'), findsOneWidget);
    expect(row('a'), findsOneWidget);
    expect(row('b'), findsOneWidget);
    expect(stored('a').section, ''); // not rewritten until saved
    await type(t, 'x');
    expect(stored('a').section, 'general');
  }, variant: onMac);

  testWidgets('create and rename a bloc and sections, with a page inside', (t) async {
    await open(t, [(Kind.text, 'x')]);
    await type(t, 'y');
    await t.tap(find.text('+').first);
    await t.pump();
    await t.pump();
    await t.enterText(find.byType(TextField).first, 'Trabajo');
    await press(t, LogicalKeyboardKey.keyZ, meta: true); // not the page's undo
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    var bloc = loadBlocs(dir).last;
    expect((bloc.name, bloc.sections.single.name), ('Trabajo', 'Nueva sección'));
    expect(blocks(), [(Kind.text, 'xy')]);
    expect(find.text('No hay páginas'), findsOneWidget);

    await press(t, LogicalKeyboardKey.keyN, meta: true);
    await type(t, 'Acta');
    expect(loadAll(dir).first.title, 'Acta');
    expect(loadAll(dir).first.section, bloc.sections.single.id);

    await menu(t, bloc.id, 'Nueva sección');
    await t.enterText(find.byType(TextField).first, 'Ideas');
    await t.tap(find.text('Mi bloc')); // losing the focus saves
    await t.pump();
    await t.pump();
    bloc = loadBlocs(dir).last;
    expect([for (final s in bloc.sections) s.name], ['Nueva sección', 'Ideas']);

    await menu(t, bloc.sections.last.id, 'Cambiar nombre');
    await t.enterText(find.byType(TextField).first, 'Otra');
    await press(t, LogicalKeyboardKey.escape);
    expect(loadBlocs(dir).last.sections.last.name, 'Ideas');

    // With pages: explained, not offered. Empty: deleted, and another section opens.
    await menu(t, bloc.sections.first.id, null);
    expect(find.text('Tiene 1 página'), findsOneWidget);
    await t.tap(find.text('Eliminar sección'));
    await t.pump();
    expect(loadBlocs(dir).last.sections.length, 2);
    await t.tapAt(const Offset(900, 700));
    await t.pump();
    await menu(t, bloc.sections.last.id, 'Eliminar sección');
    expect(loadBlocs(dir).last.sections.single.name, 'Nueva sección');
    expect(find.text('No hay páginas'), findsNothing);
  }, variant: onMac);

  testWidgets('a moved page stays moved through edits and undo; links follow it', (t) async {
    saveBlocs(dir, const [
      Bloc('b1', 'Uno', [Section('s1', 'Primera')]),
      Bloc('b2', 'Dos', [Section('s2', 'Segunda')]),
    ]);
    await open(t, [(Kind.text, '[[#b]]')]);
    await type(t, 'x');
    await menu(t, 'a', 'Dos / Segunda');
    expect(stored('a').section, 's2');
    expect(row('a'), findsOneWidget); // the open page takes the column with it
    expect(row('b'), findsNothing);
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect(blocks(), [(Kind.text, '[[#b]]')]);
    expect(stored('a').section, 's2');

    await t.tap(find.text('Uno')); // closed; following the link opens it
    await t.pump();
    expect(row('s1'), findsNothing);
    await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await t.tap(find.descendant(of: find.byType(NoteEditor), matching: find.text('Compras')));
    await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await t.pump(kDoubleTapTimeout);
    expect(row('s1'), findsOneWidget);
    expect(row('b'), findsOneWidget);
    expect(row('a'), findsNothing);
  }, variant: onMac);

  testWidgets('dragging reorders blocs and moves sections between them', (t) async {
    saveBlocs(dir, const [
      Bloc('b1', 'Uno', [Section('s1', 'Primera'), Section('s2', 'Segunda')], color: 3),
      Bloc('b2', 'Dos', [Section('s3', 'Tercera')]),
    ]);
    await open(t, [(Kind.text, '')]);
    List<String> shape() => [for (final b in loadBlocs(dir)) '${b.id}:${b.sections.map((s) => s.id).join(',')}'];

    await drag(t, 's3', 's1'); // the only section of its bloc
    await drag(t, 'a', 's3'); // a page
    expect(shape(), ['b1:s1,s2', 'b2:s3']);
    await drag(t, 's2', 's1');
    expect(shape(), ['b1:s2,s1', 'b2:s3']);
    await drag(t, 's2', 'b2');
    expect(shape(), ['b1:s1', 'b2:s3,s2']);
    await drag(t, 's2', 's3');
    expect(shape(), ['b1:s1', 'b2:s2,s3']);
    await drag(t, 'b2', 'b1');
    expect(shape(), ['b2:s2,s3', 'b1:s1']);
    await drag(t, 'b2', null);
    expect(shape(), ['b1:s1', 'b2:s2,s3']);
    expect(loadBlocs(dir).first.color, 3);
  }, variant: onMac);

  testWidgets('dragging orders and nests pages; edits and undo keep their place', (t) async {
    await pages(t, ['a', 'b', 'c', 'd']);
    expect(shown(t), ['a', 'b', 'c', 'd']);
    await drag(t, 'c', 'a');
    expect(shown(t), ['c', 'a', 'b', 'd']);
    await drag(t, 'c', null);
    expect(shown(t), ['a', 'b', 'd', 'c']);

    await drag(t, 'd', 'a', lower: true);
    await drag(t, 'c', 'a', lower: true);
    expect(shown(t), ['a', '-d', '-c', 'b']);
    await drag(t, 'a', 'd'); // into its own subpage
    expect(shown(t), ['a', '-d', '-c', 'b']);
    await drag(t, 'a', 'b', lower: true); // has subpages: goes before, not inside
    expect(shown(t), ['a', '-d', '-c', 'b']);
    await drag(t, 'c', 'd');
    expect(shown(t), ['a', '-c', '-d', 'b']);

    // The editor's history is from before the move.
    await t.tap(row('b'));
    await t.pump();
    await t.tap(find.byType(EditableText).last);
    await t.pump();
    await type(t, 'x');
    await drag(t, 'b', 'c');
    await press(t, LogicalKeyboardKey.keyZ, meta: true);
    expect(blocks('b'), [(Kind.text, '')]);
    expect(shown(t), ['a', '-b', '-c', '-d']);
    await drag(t, 'b', null);
    expect(shown(t), ['a', '-c', '-d', 'b']);

    // The same after a restart.
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(AmatlApp(dir: dir));
    expect(shown(t), ['a', '-c', '-d', 'b']);
  }, variant: onMac);

  testWidgets('subpages follow their page, and take its place when it is deleted', (t) async {
    saveBlocs(dir, const [
      Bloc('bloc', 'Uno', [Section('general', 'Primera'), Section('s2', 'Segunda')]),
    ]);
    await pages(t, ['a', 'b', 'c', 'd']);
    await drag(t, 'c', 'b', lower: true);
    await drag(t, 'd', 'b', lower: true);
    expect(shown(t), ['a', 'b', '-c', '-d']);
    await t.tap(row('c'));
    await t.pump();
    await menu(t, 'b', 'Uno / Segunda');
    expect(shown(t), ['b', '-c', '-d']); // the open subpage brings the column along
    expect(stored('c').section, 's2');
    await menu(t, 'b', 'Uno / Primera');
    expect(shown(t), ['b', '-c', '-d', 'a']);
    await menu(t, 'b', 'Eliminar página');
    expect(shown(t), ['c', 'd', 'a']);
    expect(stored('c').parent, '');

    await menu(t, 'd', 'Nueva subpágina');
    await type(t, 'Hija');
    final child = loadAll(dir).firstWhere((n) => n.title == 'Hija');
    expect(child.parent, 'd');
    expect(shown(t), ['c', 'd', '-${child.id}', 'a']);
    // Deleted outside the app: its subpage must not disappear.
    delete(dir, 'd');
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(AmatlApp(dir: dir));
    expect(shown(t), containsAll(['a', 'c', child.id]));
  }, variant: onMac);

  testWidgets('a click with a shaky hand still selects', (t) async {
    await pages(t, ['a', 'b']);
    final mouse = await t.startGesture(t.getCenter(row('b')), kind: PointerDeviceKind.mouse);
    await mouse.moveBy(const Offset(3, 0));
    await t.pump();
    await mouse.up();
    await t.pump();
    expect(find.descendant(of: find.byType(NoteEditor), matching: find.text('b')), findsOneWidget);
    expect(shown(t), ['a', 'b']);
  }, variant: onMac);

  testWidgets('search finds pages anywhere; Enter opens the first, Esc leaves', (t) async {
    saveBlocs(dir, const [
      Bloc('b1', 'Uno', [Section('s1', 'Primera')]),
      Bloc('b2', 'Dos', [Section('s2', 'Segunda')], closed: true),
    ]);
    save(dir, Note(id: 'z', section: 's2', title: 'Viaje', blocks: [Block(1, Kind.text, 'Reservar avión', 0)]));
    await open(t, [(Kind.text, 'hola')]);
    await type(t, 'x');
    await press(t, LogicalKeyboardKey.keyK, meta: true);
    await t.enterText(find.byType(TextField).first, 'AVION');
    await t.pump();
    expect(find.text('1 resultado'), findsOneWidget);
    expect(find.text('Dos / Segunda  ·  Reservar avión'), findsOneWidget);
    await press(t, LogicalKeyboardKey.keyZ, meta: true); // not the page's undo
    expect(blocks(), [(Kind.text, 'holax')]);
    await press(t, LogicalKeyboardKey.escape);
    expect(shown(t), containsAll(['a', 'b']));

    await press(t, LogicalKeyboardKey.keyF, meta: true);
    await t.enterText(find.byType(TextField).first, 'nada de esto');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(find.text('Sin resultados'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'avion');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    await t.pump();
    expect(shown(t), ['z']);
    expect(row('s2'), findsOneWidget); // its bloc was closed
  }, variant: onMac);

  testWidgets('colors and closed blocs are remembered', (t) async {
    await open(t, [(Kind.text, '')]);
    await menu(t, 'general', null);
    await t.tap(find.bySemanticsLabel('Verde'));
    await t.pump();
    expect(loadBlocs(dir).single.sections.single.color, 6);
    await t.tap(find.text('Mi bloc'));
    await t.pump();
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(AmatlApp(dir: dir));
    expect(row('general'), findsNothing);
    await t.tap(find.text('Mi bloc'));
    await t.pump();
    expect(t.widget<Emblem>(find.descendant(of: row('general'), matching: find.byType(Emblem))).color, 6);
  }, variant: onMac);
}
