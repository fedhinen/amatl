import 'dart:io';

import 'package:amatl/app.dart';
import 'package:amatl/block_field.dart';
import 'package:amatl/editor.dart';
import 'package:amatl/model.dart';
import 'package:amatl/storage.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

late Directory dir;
String? clipboard;

final onMac = TargetPlatformVariant.only(TargetPlatform.macOS);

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
  await t.pumpWidget(AmatlApp(dir: dir));
  await t.tap(find.byType(EditableText).last);
  await t.pump();
  controller(t).selection = TextSelection.collapsed(offset: controller(t).text.length);
  await t.pump(kDoubleTapTimeout);
}

void main() {
  setUp(() => dir = Directory.systemTemp.createTempSync('amatl-test-'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('slash filter matches label and keywords', () {
    expect(blockItems('').length, 13);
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
    await press(t, LogicalKeyboardKey.arrowUp); // wraps to the last entry: table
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

  testWidgets('new note takes the focus; delete from the row menu', (t) async {
    await open(t, [(Kind.text, '')]);
    await press(t, LogicalKeyboardKey.keyN, meta: true);
    await type(t, 'Hola');
    expect(loadAll(dir).first.title, 'Hola');
    await t.tap(find.text('⋯').first);
    await t.pump();
    await t.tap(find.text('⋯').first); // clicking the button again closes it
    await t.pump();
    expect(find.text('Eliminar nota'), findsNothing);
    await t.tap(find.text('⋯').first);
    await t.pump();
    await t.tap(find.text('Eliminar nota'));
    await t.pump();
    expect([for (final n in loadAll(dir)) n.id], ['a', 'b']);
    for (var i = 0; i < 2; i++) {
      await t.tap(find.text('⋯').first);
      await t.pump();
      await t.tap(find.text('Eliminar nota'));
      await t.pump();
    }
    expect(find.text('No hay notas'), findsOneWidget);
  }, variant: onMac);
}
