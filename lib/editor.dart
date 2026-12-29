import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderStack;
import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:material_ui/material_ui.dart';

import 'block_field.dart';
import 'images.dart';
import 'ink.dart';
import 'model.dart';
import 'shapes.dart';
import 'storage.dart' show imagesDir;
import 'theme.dart' as theme;
import 'widgets.dart';

/// (block id, row, col). The title is block id 0; text blocks use row/col 0; table cells use their row/col.
typedef FieldId = (int, int, int);
const titleField = (0, 0, 0);

const _indent = 24.0;

/// Room left of the blocks for the drag handle.
const _gutter = 20.0;

/// Canvas: where boxes start from the left, and the free space past the last one.
const _origin = 12.0;
const _margin = 240.0;

/// Boxes: height of the strips to move it and to add below, width of the resize edge, and the width
/// of one made by a click.
const _strip = 12.0;
const _edge = 8.0;
const _boxWidth = 360.0;

/// Air between the text of a box and its strip and right edge. Boxes are drawn this much larger, up and
/// to the right, so the text of saved pages stays under the strokes drawn over it.
const _pad = 12.0;

/// Fingers need more to hold: the strip that moves a box takes the air under it, and the handle of a
/// block, the start of its text.
double get _grip => isTouch ? _strip + _pad : _strip;
const _touchHandle = 32.0;

/// How close to a stroke the eraser or the selection takes it, and to a handle.
const _eraser = 8.0;
const _handle = 12.0;

/// A second finger this soon after the first means both scroll; later, it is a palm.
const _scrollTime = Duration(milliseconds: 300);

/// Holding the pen this long within this distance corrects the stroke.
const _holdTime = Duration(milliseconds: 500);
const _holdSlop = 4.0;

/// Shorter drags than this make a figure of the default size.
const _tapSize = 8.0;
const _shapeSize = 120.0;

/// Table spacing, shared with the drag handle so it centers on the header row.
const _tablePy = 6.0;
const _cellPy = 5.0;
const _cellLh = 22.0;

/// Slash-menu entries: label, search keywords, glyph, kind.
const _items = [
  ('Texto', 'texto text parrafo', 'T', Kind.text),
  ('Título 1', 'titulo h1 heading encabezado', 'H1', Kind.heading(1)),
  ('Título 2', 'titulo h2 heading encabezado', 'H2', Kind.heading(2)),
  ('Título 3', 'titulo h3 heading encabezado', 'H3', Kind.heading(3)),
  ('Título 4', 'titulo h4 heading encabezado', 'H4', Kind.heading(4)),
  ('Lista con viñetas', 'lista vinetas bullet', '•', Kind.bullet),
  ('Lista numerada', 'lista numerada numbered', '1.', Kind.numbered),
  ('Tareas', 'tareas todo checkbox pendiente', '☑', Kind.todo(false)),
  ('Desplegable', 'desplegable toggle', '▸', Kind.toggle(true)),
  ('Destacado', 'destacado callout', '💡', Kind.callout),
  ('Cita', 'cita quote', '❝', Kind.quote),
  ('Divisor', 'divisor divider linea separador', '—', Kind.divider),
  ('Ecuación', 'ecuacion latex formula matematicas math', '∑', Kind.equation),
  ('Tabla', 'tabla table', '▦', Kind.newTable),
];

/// What a menu entry does.
sealed class Pick {}

/// Turn the block into a kind.
class PickKind extends Pick {
  final Kind kind;
  PickKind(this.kind);
}

/// Insert an inline link to a note.
class PickLink extends Pick {
  final String id;
  PickLink(this.id);
}

/// Create a note with this title and link to it.
class PickCreate extends Pick {
  final String title;
  PickCreate(this.title);
}

/// Choose images or PDFs to insert.
class PickFiles extends Pick {}

typedef MenuItem = ({String label, String icon, Pick pick});

/// Entries of the "/" menu.
List<MenuItem> blockItems(String query) {
  final q = query.toLowerCase();
  return [
    for (final (label, words, icon, kind) in _items)
      if (label.toLowerCase().contains(q) || words.contains(q)) (label: label, icon: icon, pick: PickKind(kind)),
    if ('imagen o pdf'.contains(q) || 'image foto archivo picture'.contains(q))
      (label: 'Imagen o PDF', icon: '▣', pick: PickFiles()),
  ];
}

/// Entries of the "[[" menu: notes by title except `self`, plus "Crear «query»" when no title is
/// exactly the query.
List<MenuItem> linkItems(Map<String, String> titles, String self, String query) {
  final name = query.trim();
  final q = name.toLowerCase();
  return [
    for (final MapEntry(key: id, value: title) in titles.entries)
      if (id != self && title.toLowerCase().contains(q)) (label: title, icon: '→', pick: PickLink(id)),
    if (q.isNotEmpty && !titles.values.any((t) => t.toLowerCase() == q))
      (label: 'Crear «$name»', icon: '+', pick: PickCreate(name)),
  ];
}

/// A name typed by hand as "[[name]]" ending at `cursor`: (start of its "[[", trimmed name).
(int, String)? typedLink(String text, int cursor) {
  var before = text.substring(0, cursor);
  if (!before.endsWith(']]')) return null;
  before = before.substring(0, before.length - 2);
  final open = before.lastIndexOf('[[');
  if (open < 0) return null;
  final name = before.substring(open + 2).trim();
  return name.isEmpty || name.startsWith('#') || name.contains(']]') ? null : (open, name);
}

/// Text of a field in `note`: the title, a block's text or a table cell ("" if gone).
String textOf(Note note, FieldId field) {
  if (field == titleField) return note.title;
  final (id, r, c) = field;
  final i = note.indexOf(id);
  if (i < 0) return '';
  final b = note.blocks[i];
  if (b.kind.type != KindType.table) return b.text;
  return b.kind.rows.elementAtOrNull(r)?.elementAtOrNull(c) ?? '';
}

/// Where the cursor goes after undo/redo replaces `before` with `after`: the first visible field
/// whose text changed, at the end of the changed span. Null when no text changed.
// shortcut: undoing an Enter split leaves the cursor at the end of the rejoined line, not at the
// split point; store the caret with each undo entry if that matters.
(FieldId, int)? undoCaret(Note before, Note after) {
  final fields = [
    titleField,
    for (final b in after.visible().map((i) => after.blocks[i]))
      if (b.kind.type == KindType.table)
        for (var r = 0; r < b.kind.rows.length; r++)
          for (var c = 0; c < b.kind.rows[r].length; c++) (b.id, r, c)
      else if (b.kind.takesCursor)
        (b.id, 0, 0),
  ];
  for (final f in fields) {
    final (old, now) = (textOf(before, f), textOf(after, f));
    if (old == now) continue;
    final shorter = old.length < now.length ? old.length : now.length;
    var prefix = 0;
    while (prefix < shorter && old.codeUnitAt(prefix) == now.codeUnitAt(prefix)) {
      prefix++;
    }
    var suffix = 0;
    while (suffix < shorter - prefix && old.codeUnitAt(old.length - 1 - suffix) == now.codeUnitAt(now.length - 1 - suffix)) {
      suffix++;
    }
    return (f, now.length - suffix);
  }
  return null;
}

/// The "/" block menu, or with `at` (offset of the "[[") the note picker for an inline link.
class _Slash {
  final int id;
  final int? at;
  int selected = 0;
  _Slash(this.id, this.at);
}

const _undoLimit = 200;

/// Keystrokes in the same field closer than this are undone together.
const _typingGroupMs = 1000;

/// Holds the page still while a stroke is drawn: the palm that rests with the stylus would scroll it.
class _PenPhysics extends ScrollPhysics {
  final bool Function() drawing;
  const _PenPhysics(this.drawing, {super.parent});

  @override
  _PenPhysics applyTo(ScrollPhysics? ancestor) => _PenPhysics(drawing, parent: buildParent(ancestor));

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) =>
      drawing() ? 0 : super.applyPhysicsToUserOffset(position, offset);

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) =>
      drawing() ? null : super.createBallisticSimulation(position, velocity);
}

/// Edits its own copy of [note]; give it a new key to show another one.
class NoteEditor extends StatefulWidget {
  final Note note;

  /// Where the notes are, and their images.
  final Directory dir;

  /// Titles of every note by id, for "[[" and link labels.
  final Map<String, String> titles;

  /// Links in other notes pointing here.
  final List<Incoming> incoming;
  final void Function(Note note) onChanged;
  final void Function(String id) onOpen;
  final void Function(String error) onError;

  /// A note made from a link to a name that didn't exist yet; the app stores it.
  final void Function(Note note) onCreate;

  /// Changed here, and kept by the app for the next page.
  final Pen pen;

  const NoteEditor({
    super.key,
    required this.note,
    required this.dir,
    required this.titles,
    required this.incoming,
    required this.onChanged,
    required this.onOpen,
    required this.onError,
    required this.onCreate,
    required this.pen,
  });

  @override
  State<NoteEditor> createState() => NoteEditorState();
}

class NoteEditorState extends State<NoteEditor> {
  late Note note;

  /// The note as of the last change; undo/redo hold older and undone ones.
  late Note _saved;
  final _undo = <Note>[];
  final _redo = <Note>[];
  final _fields = <FieldId, FieldState>{};
  _Slash? _slash;

  /// Last field typed in and when, to group keystrokes.
  (FieldId, int)? _lastTyping;

  /// The box being moved or resized as it was, where the drag started, the strokes as they were, and
  /// those that go with the box.
  (Box, Offset, List<Stroke>, Set<Stroke>)? _drag;

  /// Files being imported.
  int _importing = 0;

  Pen get _pen => widget.pen;

  /// The stroke being drawn. Apart from the note, so each move repaints only it.
  final _ink = ValueNotifier<Stroke?>(null);

  /// Last point of the drawing or erasing under way, if any.
  Offset? _penAt;

  /// Where and when the drawing under way started, and its pointer.
  Offset _penFrom = Offset.zero;
  Duration _penSince = Duration.zero;
  int? _penId;

  /// Fingers on the page while they can draw.
  final _fingers = <int>{};

  /// Fingers aim worse: they reach twice as far.
  int get _reach => _fingers.contains(_penId) ? 2 : 1;

  /// Runs while the pen rests at `_restAt`, to correct the stroke.
  Timer? _hold;
  Offset _restAt = Offset.zero;

  /// The stroke chosen with [Tool.select], if it is still on the page.
  Stroke? get _selected => note.strokes.contains(_chosen) ? _chosen : null;
  Stroke? _chosen;

  /// While the selection is dragged: how it was, and the handle held, or null to move it.
  (Stroke, int?)? _grab;

  /// The area box and stroke positions are relative to.
  final _boxesKey = GlobalKey();
  final _horizontal = ScrollController();
  final _vertical = ScrollController();

  @override
  void initState() {
    super.initState();
    note = widget.note.clone();
    _saved = widget.note;
  }

  @override
  void dispose() {
    for (final f in _fields.values) {
      f.dispose();
    }
    _hold?.cancel();
    _ink.dispose();
    _horizontal.dispose();
    _vertical.dispose();
    super.dispose();
  }

  // ---- Fields and focus

  FieldState _field(FieldId id) => _fields.putIfAbsent(id, () {
        final f = FieldState(textOf(note, id));
        f.focus.addListener(() {
          if (!mounted) return;
          // A box left empty goes away. Not an edit by itself: the next one saves it.
          if (f.focus.hasFocus) {
            note.dropEmptyBoxes(keep: note.blocks.where((b) => b.id == id.$1).firstOrNull?.box);
            _prune();
          }
          // The menu only shows while its field has focus.
          setState(() {});
        });
        return f;
      });

  void _focus(FieldId id, int cursor) {
    final f = _field(id);
    f.controller.setRaw(f.controller.raw, cursor);
    f.focus.requestFocus();
  }

  void focusTitle() => _focus(titleField, note.title.length);

  /// Push the model's text into a field after a structural edit.
  void _sync(FieldId id, int cursor) => _field(id).controller.setRaw(textOf(note, id), cursor);

  /// Drop fields whose block or table cell no longer exists.
  void _prune() {
    _fields.removeWhere((id, f) {
      final (block, r, c) = id;
      if (block == 0) return false;
      final i = note.indexOf(block);
      if (i >= 0) {
        final kind = note.blocks[i].kind;
        if (kind.type != KindType.table) {
          if (r == 0 && c == 0) return false;
        } else if (r < kind.rows.length && c < kind.rows[r].length) {
          return false;
        }
      }
      // Its widget is still mounted until the next frame.
      WidgetsBinding.instance.addPostFrameCallback((_) => f.dispose());
      return true;
    });
  }

  /// Focus block `idx`: cursor at start, or at end when coming from below.
  void _focusBlock(int idx, {bool fromBelow = false}) {
    final b = note.blocks[idx];
    if (b.kind.type == KindType.table) {
      _focus((b.id, fromBelow ? b.kind.rows.length - 1 : 0, 0), 0);
    } else {
      _focus((b.id, 0, 0), fromBelow ? b.text.length : 0);
    }
  }

  /// Focus the next/previous visible block of the box that can take it (dividers and images can't), or the title.
  void _moveFocus(int idx, {required bool forward}) {
    final visible = note.visible();
    final pos = visible.indexOf(idx);
    final candidates = forward ? visible.skip(pos + 1) : visible.take(pos).toList().reversed;
    final next = candidates.where((i) => note.blocks[i].box == note.blocks[idx].box && note.blocks[i].kind.takesCursor).firstOrNull;
    if (next != null) {
      _focusBlock(next, fromBelow: !forward);
    } else if (!forward) {
      focusTitle();
    }
  }

  // ---- Changes and undo

  /// Record and publish the edit just made to `note`; `typing` is the field being typed in, if any.
  void _changed({FieldId? typing}) {
    note.boxes.removeWhere((x) => !note.blocks.any((b) => b.box == x.id));
    setState(() {});
    if (note.sameAs(_saved)) return;
    final now = nowMillis();
    final last = _lastTyping;
    if (typing == null || last == null || last.$1 != typing || now - last.$2 >= _typingGroupMs) {
      _undo.add(_saved);
      if (_undo.length > _undoLimit) _undo.removeAt(0);
    }
    _lastTyping = typing == null ? null : (typing, now);
    _redo.clear();
    _publish(now);
  }

  void _publish(int now) {
    note.updatedAt = now;
    _saved = note.clone();
    widget.onChanged(_saved);
  }

  void undo() => _step(_undo, _redo);
  void redo() => _step(_redo, _undo);

  /// Swap the note with the top of `from`, push every field's text back and put the cursor where the
  /// text changed.
  void _step(List<Note> from, List<Note> to) {
    if (from.isEmpty) return;
    final prev = from.removeLast();
    final caret = undoCaret(note, prev);
    to.add(note);
    note = prev.clone();
    _lastTyping = null;
    _slash = null;
    _prune();
    _fields.forEach((id, f) {
      final text = textOf(note, id);
      if (f.controller.raw != text) f.controller.setRaw(text, f.controller.rawCursor);
    });
    if (caret != null) _focus(caret.$1, caret.$2);
    setState(() {});
    _publish(nowMillis());
  }

  // ---- Input from fields

  void _onTitleKey(FieldKey key) {
    if (key != FieldKey.enter && key != FieldKey.down) return;
    final first = note.blocks.indexWhere((b) => b.kind.takesCursor);
    if (first < 0) {
      if (note.boxes.isEmpty) note.boxes.add(Box.first);
      _appendTextBlock(note.boxes.first.id);
    } else {
      _focusBlock(first);
    }
  }

  void _onTextChanged(int id) {
    final idx = note.indexOf(id);
    if (idx < 0) return;
    final block = note.blocks[idx];
    final field = (id, 0, 0);
    final LinkController(raw: text, rawCursor: cursor) = _field(field).controller;
    block.text = text;
    // Neither "[[" nor "/" is a menu in LaTeX.
    if (block.kind == Kind.equation) return _changed(typing: field);
    // "[[name]]" closed by hand: link to the note with that title, creating it if needed.
    if (typedLink(text, cursor) case (final open, final name)) {
      final lower = name.toLowerCase();
      final found = widget.titles.entries.where((e) => e.value.toLowerCase() == lower).firstOrNull?.key;
      return _insertLink(idx, open, cursor, found ?? _createNote(name));
    }
    final slash = _slash;
    final stillOpen = slash != null &&
        slash.id == id &&
        switch (slash.at) {
          null => text.startsWith('/'),
          final at => cursor >= at + 2 && text.startsWith('[[', at),
        };
    if (stillOpen) {
      slash.selected = 0;
    } else if (text == '/') {
      _slash = _Slash(id, null);
    } else if (text.substring(0, cursor).endsWith('[[')) {
      _slash = _Slash(id, cursor - 2);
    } else {
      _slash = null;
    }
    if (block.kind == Kind.text) {
      final md = markdownPrefix(text);
      if (md != null && cursor == md.$2 && (md.$1 != Kind.divider || text.length == md.$2)) {
        return _applyKind(idx, md.$1, md.$2);
      }
    }
    _changed(typing: field);
  }

  void _onTextPaste(int id, List<String> lines) {
    final idx = note.indexOf(id);
    if (idx < 0) return;
    _slash = null;
    if (note.blocks[idx].kind == Kind.equation) {
      return _pasteFlat((id, 0, 0), [for (final l in lines) l.replaceAll(r'$$', '')], () => _onTextChanged(id));
    }
    final (last, cursor) = note.pasteLines(idx, _field((id, 0, 0)).controller.rawCursor, lines);
    _sync((id, 0, 0), note.blocks[idx].text.length);
    _focus((note.blocks[last].id, 0, 0), cursor);
    _changed();
  }

  void _onTextKey(int id, FieldKey key) {
    final idx = note.indexOf(id);
    if (idx < 0 || (_slash?.id == id && _onSlashKey(idx, key))) return;
    switch (key) {
      case FieldKey.enter:
        final target = note.enter(idx, _field((id, 0, 0)).controller.rawCursor);
        final text = textOf(note, (id, 0, 0));
        _sync((id, 0, 0), text.length);
        if (target != null) _focusBlock(target);
        _changed();
      case FieldKey.backspaceAtStart:
        if (note.backspaceAtStart(idx) case (final target, final cursor)) {
          final field = (note.blocks[target].id, 0, 0);
          _prune();
          _sync(field, cursor);
          _focus(field, cursor);
        }
        _changed();
      case FieldKey.up:
        _moveFocus(idx, forward: false);
      case FieldKey.down:
        _moveFocus(idx, forward: true);
      case FieldKey.tab || FieldKey.shiftTab:
        note.indent(idx, deeper: key == FieldKey.tab);
        _changed();
      case FieldKey.escape:
        break;
    }
  }

  /// Keys while the slash menu is open. Returns true when the key was consumed.
  bool _onSlashKey(int idx, FieldKey key) {
    final slash = _slash!;
    final items = _menu(idx);
    if (key == FieldKey.escape) {
      setState(() => _slash = null);
      return true;
    }
    if (items.isNotEmpty) {
      switch (key) {
        case FieldKey.up || FieldKey.down:
          setState(() => slash.selected = (slash.selected + (key == FieldKey.up ? -1 : 1)) % items.length);
          return true;
        case FieldKey.enter:
          _pick(idx, items[slash.selected].pick);
          return true;
        default:
      }
    }
    setState(() => _slash = null);
    return false;
  }

  /// Entries of the open menu over block `idx`, filtered by what was typed after "/" or "[[".
  List<MenuItem> _menu(int idx) {
    final text = note.blocks[idx].text;
    final at = _slash!.at;
    if (at == null) return blockItems(text.isEmpty ? '' : text.substring(1));
    return linkItems(widget.titles, note.id, text.substring(at + 2, _queryEnd(idx, at)));
  }

  /// End of the "[[query" that starts at `at`: the cursor, unless it moved before the query.
  int _queryEnd(int idx, int at) {
    final cursor = _field((note.blocks[idx].id, 0, 0)).controller.rawCursor;
    return cursor >= at + 2 ? cursor : at + 2;
  }

  /// Apply a menu entry to block `idx`: change its kind, or replace "[[query" with a link token.
  void _pick(int idx, Pick pick) {
    if (pick is PickKind) return _applyKind(idx, pick.kind, note.blocks[idx].text.length);
    if (pick is PickFiles) {
      // The paragraph left empty is where they go.
      _applyKind(idx, Kind.text, note.blocks[idx].text.length);
      unawaited(_chooseFiles());
      return;
    }
    final at = _slash?.at;
    if (at == null) return;
    final end = _queryEnd(idx, at);
    _insertLink(idx, at, end, pick is PickCreate ? _createNote(pick.title) : (pick as PickLink).id);
  }

  /// Replace `start..end` of block `idx` with a link token to `target` and put the cursor after it.
  void _insertLink(int idx, int start, int end, String target) {
    _slash = null;
    final b = note.blocks[idx];
    // No trailing space: typing "(" right away starts the caption.
    final link = '[[#$target]]';
    b.text = b.text.replaceRange(start, end, link);
    _sync((b.id, 0, 0), start + link.length);
    _focus((b.id, 0, 0), start + link.length);
    _changed();
  }

  /// Make a new note titled `name`, hand it to the app and return its id.
  String _createNote(String name) {
    final created = Note.create()..title = name;
    // Ids come from the clock: bump past any note made in the same millisecond.
    while (created.id == note.id || widget.titles.containsKey(created.id)) {
      created.id = (int.parse(created.id, radix: 16) + 1).toRadixString(16);
    }
    widget.onCreate(created);
    return created.id;
  }

  /// Convert block `idx` into `kind`, dropping its first `strip` characters ("/query" or a markdown prefix).
  void _applyKind(int idx, Kind kind, int strip) {
    _slash = null;
    final b = note.blocks[idx];
    b.text = b.text.substring(strip);
    b.kind = kind;
    _prune();
    // The block's text field (if any) is reused for table cell (0,0): clear it too.
    _sync((b.id, 0, 0), 0);
    if (kind.hasText) {
      _focus((b.id, 0, 0), 0);
    } else {
      final after = note.subtreeEnd(idx);
      final next = note.blocks.elementAtOrNull(after);
      if (next == null || next.box != b.box || !next.kind.hasText || next.text.isNotEmpty) {
        note.blocks.insert(after, note.block(Kind.text, '', b.indent, box: b.box));
      }
      _focusBlock(kind == Kind.divider ? after : idx);
    }
    _changed();
  }

  void _setRows(int id, List<List<String>> rows, {FieldId? typing}) {
    final idx = note.indexOf(id);
    if (idx < 0) return;
    note.blocks[idx].kind = Kind.table(rows);
    _prune();
    _changed(typing: typing);
  }

  void _onCellChanged(FieldId field, List<List<String>> rows) {
    final (id, r, c) = field;
    final next = [for (final row in rows) [...row]];
    next[r][c] = _field(field).controller.raw;
    _setRows(id, next, typing: field);
  }

  void _onCellKey(FieldId field, List<List<String>> rows, FieldKey key) {
    final (id, r, c) = field;
    final idx = note.indexOf(id);
    if (idx < 0) return;
    final cols = rows[0].length;
    switch (key) {
      case FieldKey.tab when c + 1 < cols:
        _focus((id, r, c + 1), 0);
      case FieldKey.tab:
        if (r + 1 == rows.length) _setRows(id, [...rows, List.filled(cols, '')]);
        _focus((id, r + 1, 0), 0);
      case FieldKey.shiftTab when c > 0:
        _focus((id, r, c - 1), 0);
      case FieldKey.shiftTab when r > 0:
        _focus((id, r - 1, cols - 1), 0);
      case FieldKey.enter || FieldKey.down when r + 1 < rows.length:
        _focus((id, r + 1, c), 0);
      case FieldKey.enter || FieldKey.down:
        _moveFocus(idx, forward: true);
      case FieldKey.up when r > 0:
        _focus((id, r - 1, c), 0);
      case FieldKey.up:
        _moveFocus(idx, forward: false);
      default:
    }
  }

  /// Title and table cells stay single-line: multi-line paste is joined with spaces.
  void _pasteFlat(FieldId field, List<String> lines, VoidCallback onChanged) {
    final c = _field(field).controller;
    final (cursor, text) = (c.rawCursor, lines.join(' '));
    c.setRaw(c.raw.replaceRange(cursor, cursor, text), cursor + text.length);
    onChanged();
  }

  void _setKind(int id, Kind kind) {
    final idx = note.indexOf(id);
    if (idx < 0) return;
    note.blocks[idx].kind = kind;
    _changed();
  }

  void _deleteBlock(int id) {
    note.blocks.removeWhere((b) => b.id == id);
    _prune();
    _changed();
  }

  /// The place of `box` on the canvas.
  Rect _area(Box box) {
    // The box's padding is part of the child, so its size is the bottom right corner.
    final boxes = (_boxesKey.currentContext!.findRenderObject()! as RenderStack).getChildrenAsList();
    final corner = boxes[note.boxes.indexWhere((x) => x.id == box.id)].size;
    return Rect.fromLTRB(box.x, box.y - _pad, corner.width, corner.height - _pad);
  }

  /// Strokes centered on `box`: they go where it goes.
  Set<Stroke> _strokesOn(Box box) {
    final area = _area(box);
    return {for (final s in note.strokes) if (area.contains(s.bounds.center)) s};
  }

  /// Delete `box` with its blocks and strokes, as one edit.
  void _deleteBox(Box box) {
    final gone = _strokesOn(box);
    note.strokes = [for (final s in note.strokes) if (!gone.contains(s)) s];
    note.blocks.removeWhere((b) => b.box == box.id);
    // A new block may reuse the id its menu was open on.
    _slash = null;
    _prune();
    _changed();
  }

  void _moveBlock(int id, int? before, {int? box}) {
    note.moveBlock(id, before, box: box);
    _changed();
  }

  /// Focus a trailing empty paragraph in `box`, creating it if needed.
  void _appendTextBlock(int box) {
    final last = note.blocks.where((b) => b.box == box).lastOrNull;
    if (last == null || last.kind != Kind.text || last.text.isNotEmpty || last.indent > 0) {
      note.blocks.insert(note.boxEnd(box), note.block(Kind.text, '', 0, box: box));
      _changed();
    }
    _focusBlock(note.boxEnd(box) - 1);
  }

  Offset _toCanvas(Offset global) =>
      (_boxesKey.currentContext!.findRenderObject()! as RenderBox).globalToLocal(global) - const Offset(0, _pad);

  /// Add a box whose first line of text is at this point of the window; the caller fills it.
  int _addBox(Offset global) {
    final p = _toCanvas(global);
    return note.addBox(max(0, p.dx - _gutter), max(0, p.dy - _strip * 2), _boxWidth);
  }

  /// Click on the empty canvas: write there. Nothing is saved until something is typed.
  void _writeAt(Offset global) {
    note.dropEmptyBoxes();
    _prune();
    final block = note.block(Kind.text, '', 0, box: _addBox(global));
    note.blocks.add(block);
    _focus((block.id, 0, 0), 0);
    setState(() {});
  }

  // ---- Images

  /// The block with the cursor, if any.
  int? get _focused => _fields.entries.where((e) => e.key != titleField && e.value.focus.hasFocus).firstOrNull?.key.$1;

  Future<void> _chooseFiles() async {
    // The dialog may take the focus.
    final after = _focused;
    final paths = await chooseFiles();
    if (mounted && paths.isNotEmpty) await _insertFiles(paths, after: after);
  }

  Future<void> pasteFiles() async {
    final paths = await pastedFiles();
    if (mounted && paths.isNotEmpty) await _insertFiles(paths);
  }

  /// Files dropped at this point of the window: at the end of the box there, or in a new one.
  void dropFiles(List<String> paths, Offset global) {
    final p = _toCanvas(global);
    final box = note.boxes.where((b) => _area(b).contains(p)).lastOrNull;
    final last = box == null ? null : note.blocks.where((b) => b.box == box.id).lastOrNull;
    _insertFiles(paths, after: last?.id, at: p);
  }

  /// Insert images and PDFs after block `after`, or instead of it if it is an empty paragraph. Without it,
  /// in a new box at `at`, or below everything. All in one edit.
  Future<void> _insertFiles(List<String> paths, {int? after, Offset? at}) async {
    setState(() => _importing++);
    final kinds = <Kind>[];
    String? error;
    for (final path in paths) {
      try {
        kinds.addAll(await importFile(widget.dir, path));
      } on FormatException catch (e) {
        error = e.message;
      }
      if (!mounted) return;
    }
    setState(() => _importing--);
    if (kinds.isNotEmpty) {
      final idx = after == null ? -1 : note.indexOf(after);
      idx < 0 ? _imagesInBox(kinds, at) : _imagesAfter(idx, kinds);
      _changed();
    }
    // Last: saving the page clears the error.
    if (error != null) widget.onError(error);
  }

  void _imagesAfter(int idx, List<Kind> kinds) {
    final b = note.blocks[idx];
    final focused = _focused == b.id;
    var at = note.subtreeEnd(idx);
    for (final k in kinds) {
      note.blocks.insert(at++, note.block(k, '', b.indent, box: b.box));
    }
    // Before removing the paragraph, so that its id isn't reused.
    if (focused) {
      final next = note.blocks.elementAtOrNull(at);
      if (next == null || next.box != b.box || next.kind != Kind.text || next.text.isNotEmpty) {
        note.blocks.insert(at, note.block(Kind.text, '', b.indent, box: b.box));
      }
      _focusBlock(at);
    }
    if (b.kind == Kind.text && b.text.isEmpty) note.blocks.remove(b);
    _prune();
  }

  void _imagesInBox(List<Kind> kinds, Offset? at) {
    final areas = {for (final b in note.boxes) b.id: _area(b)};
    note.dropEmptyBoxes();
    _prune();
    final bottom = [
      for (final b in note.boxes) areas[b.id]!.bottom + _pad * 2,
      for (final s in note.strokes) s.bounds.bottom + _pad * 2,
    ].fold(0.0, max);
    final box = at == null
        ? note.addBox(0, bottom, Box.first.w)
        : note.addBox(max(0, at.dx - _gutter), max(0, at.dy - _strip), Box.first.w);
    for (final k in kinds) {
      note.blocks.add(note.block(k, '', 0, box: box));
    }
    if (at != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final canvas = _boxesKey.currentContext!.findRenderObject()! as RenderBox;
      final top = canvas.localToGlobal(Offset(0, bottom), ancestor: context.findRenderObject()).dy;
      _horizontal.jumpTo(0);
      _vertical.jumpTo((_vertical.offset + top - _pad).clamp(0, _vertical.position.maxScrollExtent));
    });
  }

  /// Whether `box` starts with images and has nothing else: its content scales with its width.
  bool _onlyImages(Box box) {
    final own = note.blocks.where((b) => b.box == box.id);
    return own.first.kind.type == KindType.image &&
        own
            .skipWhile((b) => b.kind.type == KindType.image && b.indent == 0)
            .every((b) => b.kind == Kind.text && b.text.isEmpty);
  }

  /// `s`, drawn over the images of `from`, when the box becomes `to`.
  Stroke _scaled(Stroke s, Box from, Box to) {
    // The images start past the border, the handles and the strip, and leave the same free on every width.
    final origin = Offset(from.x + 1 + _gutter, from.y + 1 + _strip);
    const free = 2 + _gutter + _edge;
    final k = (to.w - free) / (from.w - free);
    return s.withPoints([for (final p in s.points) origin + (p - origin) * k]);
  }

  // ---- Ink

  /// A stylus draws whatever the tool. With the text tool, fingers scroll.
  Set<PointerDeviceKind> get _pens => {
        PointerDeviceKind.stylus,
        if (_pen.tool != Tool.text) ...[PointerDeviceKind.mouse, if (_pen.fingers) PointerDeviceKind.touch],
      };

  void _setTool(Tool tool) => setState(() {
        _pen.tool = tool;
        _chosen = null;
        if (tool == Tool.text) return;
        if (tool == Tool.solid || tool == Tool.dotted) _pen.stroke = tool;
        // A scope has nothing to release: it would pass the focus above the app's shortcuts, killing ⌘Z.
        if (FocusManager.instance.primaryFocus case final f? when f is! FocusScopeNode) f.unfocus();
        _slash = null;
        note.dropEmptyBoxes();
        _prune();
      });

  void _penDown(PointerDownEvent e) {
    if (!_pens.contains(e.kind) || e.buttons & kPrimaryButton == 0) return;
    if (e.kind == PointerDeviceKind.touch) {
      _fingers.add(e.pointer);
      if (_fingers.length > 1 && _fingers.contains(_penId) && e.timeStamp - _penSince < _scrollTime) _dropInk();
      if (_fingers.length > 1) return;
    } else if (e.kind == PointerDeviceKind.stylus && _pen.fingers) {
      if (_fingers.contains(_penId)) _dropInk();
      _fingers.clear();
      setState(() => _pen.fingers = false);
    }
    if (_penAt != null) return;
    if (_pen.tool == Tool.text) _setTool(_pen.stroke);
    _penId = e.pointer;
    _penSince = e.timeStamp;
    final p = _penAt = _penFrom = _toCanvas(e.position);
    // Ends any scrolling under way.
    for (final c in [_horizontal, _vertical]) {
      c.jumpTo(c.offset);
    }
    switch (_pen.tool) {
      case Tool.eraser:
        _erase(p, p);
      case Tool.select:
        _select(p);
      default:
        _ink.value = Stroke(_pen.color, [p], dotted: _pen.stroke == Tool.dotted);
        if (_pen.tool != Tool.shape) _rest(p);
    }
  }

  void _penMove(PointerMoveEvent e) {
    final from = _penAt;
    if (from == null && _fingers.length > 1 && _fingers.contains(e.pointer)) {
      return _scrollBy(e.delta / _fingers.length.toDouble());
    }
    if (from == null || e.pointer != _penId) return;
    final p = _toCanvas(e.position);
    if ((p - from).distance < 2) return;
    _penAt = p;
    switch (_pen.tool) {
      case Tool.eraser:
        _erase(from, p);
      case Tool.select:
        _dragSelected(p);
      case Tool.shape:
        _ink.value = _shapeTo(p);
      default:
        if (_ink.value case final s?) {
          _ink.value = s.withPoints([...s.points, p]);
          if ((p - _restAt).distance > _holdSlop) _rest(p);
        }
    }
  }

  /// Move the page with the fingers: the drawing keeps them from the scrolling.
  // shortcut: it stops when the fingers lift; hand the drag to the scroll positions if a fling is missed.
  void _scrollBy(Offset by) {
    for (final (c, d) in [(_horizontal, by.dx), (_vertical, by.dy)]) {
      c.jumpTo((c.offset - d).clamp(c.position.minScrollExtent, c.position.maxScrollExtent));
    }
  }

  /// Forget the drawing, erasing or dragging under way, as if it had not started.
  void _dropInk() {
    if (_penAt == null) return;
    _hold?.cancel();
    _penAt = null;
    _ink.value = null;
    setState(() {
      note.strokes = _saved.strokes;
      if (_grab case (final was, _)) _chosen = was;
      _grab = null;
    });
  }

  void _penUp(PointerEvent e) {
    final at = _penAt;
    _fingers.remove(e.pointer);
    if (at == null || e.pointer != _penId) return;
    _hold?.cancel();
    _penAt = null;
    _grab = null;
    if (_ink.value case final s?) {
      _ink.value = null;
      if (_pen.tool == Tool.shape) {
        final by = Offset(_shapeSize, _pen.shape.isLine ? 0 : _shapeSize);
        final shape = _shapeTo((at - _penFrom).distance < _tapSize ? _penFrom + by : at);
        note.strokes = [...note.strokes, shape];
        // Ready to adjust.
        _setTool(Tool.select);
        _chosen = shape;
      } else {
        note.strokes = [...note.strokes, s];
      }
    }
    _changed();
  }

  void _rest(Offset p) {
    _restAt = p;
    _hold?.cancel();
    _hold = Timer(_holdTime, _correct);
  }

  /// The pen was held still: end the stroke as the figure it resembles, if any. Two edits, so that
  /// undoing gives back the one drawn.
  void _correct() {
    final drawn = _ink.value;
    final tidied = drawn == null ? null : tidy(drawn);
    if (tidied == null) return;
    _penAt = null;
    _ink.value = null;
    final before = note.strokes;
    note.strokes = [...before, drawn!];
    _changed();
    note.strokes = [...before, tidied];
    _changed();
  }

  /// The chosen figure from where the pen went down to `p`; regular with Shift.
  Stroke _shapeTo(Offset p) {
    var by = p - _penFrom;
    if (!_pen.shape.isLine && HardwareKeyboard.instance.isShiftPressed) {
      final side = max(by.dx.abs(), by.dy.abs());
      by = Offset(by.dx < 0 ? -side : side, by.dy < 0 ? -side : side);
    }
    return _pen.shape.stroke(_pen.color, _penFrom, _penFrom + by, dotted: _pen.stroke == Tool.dotted);
  }

  /// Take what is at `p`: a handle of the selection, the topmost stroke, or the inside of the selection.
  void _select(Offset p) => setState(() {
        final now = _selected;
        // Shorter on small strokes, to leave room to move them.
        final reach = now == null ? 0.0 : (now.bounds.longestSide / 4).clamp(4.0, _handle * _reach);
        final handle = now?.handles.indexWhere((h) => (h - p).distance <= reach) ?? -1;
        if (handle >= 0) {
          _grab = (now!, handle);
          return;
        }
        _chosen = note.strokes.where((s) => s.touches(p, _eraser * _reach)).lastOrNull ??
            (now != null && now.bounds.contains(p) ? now : null);
        _grab = _chosen == null ? null : (_chosen!, null);
      });

  void _dragSelected(Offset p) {
    final (grab, now) = (_grab, _selected);
    if (grab == null || now == null) return;
    final (start, handle) = grab;
    final by = p - _penFrom;
    final next = handle == null
        ? start.shift(by)
        : start.resize(handle, start.handles[handle] + by, proportional: HardwareKeyboard.instance.isShiftPressed);
    setState(() {
      note.strokes = [for (final s in note.strokes) s == now ? next : s];
      _chosen = next;
    });
  }

  /// Remove the strokes touched on the way from `a` to `b`; the whole pass is one edit.
  void _erase(Offset a, Offset b) {
    final steps = ((b - a).distance / _eraser).ceil();
    final left = [
      for (final s in note.strokes)
        if (!Iterable<int>.generate(steps + 1).any((i) => s.touches(Offset.lerp(a, b, steps == 0 ? 0 : i / steps)!, _eraser * _reach))) s,
    ];
    if (left.length < note.strokes.length) setState(() => note.strokes = left);
  }

  Widget _paper(List<Stroke> strokes, [Size size = Size.zero]) => IgnorePointer(
        child: RepaintBoundary(child: CustomPaint(size: size, painter: InkPainter(strokes))),
      );

  /// Around the scrolling, whose content is deaf to the stylus while a palm moves it.
  Widget _inkCapture(Widget child) => Listener(
        onPointerDown: _penDown,
        onPointerMove: _penMove,
        onPointerUp: _penUp,
        onPointerCancel: _penUp,
        // Wins over the scrolling and the text, which would also follow a stylus.
        child: RawGestureDetector(
          gestures: {
            EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
              EagerGestureRecognizer.new,
              (r) => r.supportedDevices = _pens,
            ),
          },
          child: child,
        ),
      );

  // ---- Rendering

  Widget _input(
    FieldId id,
    TextStyle style, {
    String? placeholder,
    bool always = false,
    FieldMath math = FieldMath.inline,
    required VoidCallback onChanged,
    required void Function(FieldKey) onKey,
    void Function(List<String>)? onPaste,
  }) {
    final field = _field(id);
    field.controller
      ..titles = widget.titles
      ..onOpen = widget.onOpen;
    return BlockField(
      field: field,
      style: style,
      placeholder: placeholder,
      alwaysPlaceholder: always,
      math: math,
      onChanged: onChanged,
      onKey: onKey,
      onPaste: onPaste ?? (lines) => _pasteFlat(id, lines, onChanged),
      onFiles: (paths) => _insertFiles(paths, after: id == titleField ? null : id.$1),
    );
  }

  /// A block with its hover drag handle; dropping a block on it moves that block above it.
  Widget _block(int idx) {
    final b = note.blocks[idx];
    final (body, top, lineHeight) = _blockBody(idx);
    final label = switch (b.kind.type) {
      KindType.table => 'Tabla',
      KindType.divider => 'Divisor',
      KindType.image => 'Imagen',
      _ when b.text.isEmpty => 'Bloque vacío',
      _ => String.fromCharCodes(expand(b.text, (id) => widget.titles[id]).runes.take(60)),
    };
    return DragTarget<int>(
      key: ValueKey(b.id),
      onAcceptWithDetails: (d) => _moveBlock(d.data, b.id),
      builder: (context, dragged, _) => Hover(
        builder: (hovered) => Stack(children: [
          Padding(padding: EdgeInsets.only(left: _gutter + b.indent * _indent), child: body),
          Positioned(
            left: b.indent * _indent,
            top: top,
            bottom: isTouch ? 0 : null,
            width: isTouch ? _touchHandle : null,
            child: Draggable<int>(
              data: b.id,
              // Taps go through to the text.
              hitTestBehavior: isTouch ? HitTestBehavior.translucent : HitTestBehavior.deferToChild,
              dragAnchorStrategy: pointerDragAnchorStrategy,
              feedback: dragGhost(label),
              child: Semantics(
                label: 'Mover bloque',
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Hover(
                    cursor: SystemMouseCursors.grab,
                    builder: (onHandle) => Container(
                      width: _gutter,
                      height: lineHeight,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: onHandle ? theme.hover : null,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Opacity(
                        opacity: hovered || isTouch ? 1 : 0,
                        child: Text('⋮⋮', style: theme.text(isTouch ? 16 : 12, color: theme.tertiary)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (dragged.isNotEmpty) _dropMarker,
        ]),
      ),
    );
  }

  static const _dropMarker =
      Positioned(left: _gutter, right: 0, top: 0, height: 2, child: ColoredBox(color: theme.accent));

  /// The block's body, plus the top offset and height of its first line (where the drag handle goes).
  (Widget, double, double) _blockBody(int idx) {
    final b = note.blocks[idx];
    final kind = b.kind;
    if (kind.type == KindType.table) {
      // +1 for the grid's top border.
      return (_table(b.id, kind.rows), _tablePy + 1, _cellPy * 2 + _cellLh);
    }
    if (kind.type == KindType.image) {
      // No space around: strokes over it scale with the box.
      final image = Hover(
        builder: (hovered) => Stack(children: [
          PageImage(
            file: File('${imagesDir(widget.dir).path}/${kind.file}'),
            ratio: kind.ratio,
            scroll: _vertical,
          ),
          Positioned(
            right: 6,
            top: 6,
            child: Opacity(
              opacity: hovered || isTouch ? 1 : 0,
              child: Tap(
                height: 24,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                color: theme.surface,
                hoverColor: theme.dangerSoft,
                onTap: () => _deleteBlock(b.id),
                child: Center(
                  widthFactor: 1,
                  child: Text('Eliminar imagen', style: theme.text(12, color: theme.danger)),
                ),
              ),
            ),
          ),
        ]),
      );
      return (image, 0, 24);
    }
    if (kind == Kind.divider) {
      const line = Padding(
        padding: EdgeInsets.symmetric(vertical: 10),
        child: SizedBox(height: 1, width: double.infinity, child: ColoredBox(color: theme.hairline)),
      );
      return (line, 0, 21);
    }

    var (size, lh, weight, padTop) = (14.0, 24.0, FontWeight.w400, 1.0);
    if (kind.type == KindType.heading) {
      (size, lh, padTop) = const [(18.0, 26.0, 14.0), (16.0, 24.0, 12.0), (15.0, 22.0, 8.0), (14.0, 22.0, 6.0)][kind.level.clamp(1, 4) - 1];
      weight = FontWeight.w600;
    }
    final (placeholder, always) = switch (kind.type) {
      KindType.heading => ('Título ${kind.level}', true),
      KindType.bullet || KindType.numbered => ('Lista', false),
      KindType.todo => ('Tarea', true),
      KindType.toggle => ('Desplegable', true),
      KindType.quote => ('Cita', false),
      KindType.equation => ('Ecuación', true),
      _ => ("Escribe '/' para ver los bloques", false),
    };
    var style = theme.text(size, line: lh, weight: weight);
    if (kind.checked) style = style.copyWith(color: theme.tertiary, decoration: TextDecoration.lineThrough);
    final field = _input(
      (b.id, 0, 0),
      style,
      placeholder: placeholder,
      always: always,
      math: kind == Kind.equation ? FieldMath.block : FieldMath.inline,
      onChanged: () => _onTextChanged(b.id),
      onKey: (k) => _onTextKey(b.id, k),
      onPaste: (lines) => _onTextPaste(b.id, lines),
    );

    // Marker column, vertically centered on the first line.
    Widget marked(Widget marker) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: _indent, height: lh, child: Center(child: marker)),
          Expanded(child: field),
        ]);
    Widget glyph(String s) => Text(s, softWrap: false, overflow: TextOverflow.visible, style: theme.text(14, color: theme.secondary));

    // Callout and quote boxes push the first line down by their margin (+ padding).
    var inset = 0.0;
    final Widget body;
    switch (kind.type) {
      case KindType.bullet:
        body = marked(glyph(const ['•', '◦', '▪'][b.indent % 3]));
      case KindType.numbered:
        body = marked(glyph('${note.numberFor(idx)}.'));
      case KindType.todo:
        body = marked(Semantics(
          checked: kind.checked,
          label: 'Tarea',
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => _setKind(b.id, Kind.todo(!kind.checked)),
              child: Container(
                width: 15,
                height: 15,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: kind.checked ? theme.accent : theme.surface,
                  border: Border.all(color: kind.checked ? theme.accent : theme.border),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: kind.checked ? Text('✓', style: theme.text(11, line: 13, color: theme.surface)) : null,
              ),
            ),
          ),
        ));
      case KindType.toggle:
        body = marked(Tap(
          label: kind.open ? 'Plegar' : 'Desplegar',
          width: 20,
          height: 20,
          radius: 5,
          alignment: Alignment.center,
          onTap: () => _setKind(b.id, Kind.toggle(!kind.open)),
          child: Text(kind.open ? '▾' : '▸', style: theme.text(12, color: theme.secondary)),
        ));
      case KindType.callout:
        inset = 14;
        body = Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: theme.tileNeutral, borderRadius: BorderRadius.circular(9)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
            SizedBox(height: lh, child: Center(child: Text('💡', style: theme.text(16)))),
            Expanded(child: field),
          ]),
        );
      case KindType.quote:
        inset = 2;
        body = Container(
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.only(left: 12),
          decoration: const BoxDecoration(border: Border(left: BorderSide(color: theme.ink, width: 3))),
          child: field,
        );
      default:
        body = field;
    }
    final open = _slash?.id == b.id && _field((b.id, 0, 0)).focus.hasFocus;
    return (
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(height: padTop),
        body,
        if (open) Popup(child: _slashMenu(idx)),
      ]),
      padTop + inset,
      lh,
    );
  }

  Widget _slashMenu(int idx) => SlashMenu(
        title: _slash!.at == null ? 'Bloques' : 'Páginas',
        items: _menu(idx),
        selected: _slash!.selected,
        onPick: (pick) => _pick(idx, pick),
      );

  Widget _table(int id, List<List<String>> rows) {
    final cols = rows[0].length;
    Widget cell(int r, int c) {
      final field = (id, r, c);
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: _cellPy),
        child: _input(
          field,
          theme.text(14, line: _cellLh, weight: r == 0 ? FontWeight.w500 : FontWeight.w400),
          onChanged: () => _onCellChanged(field, rows),
          onKey: (k) => _onCellKey(field, rows, k),
        ),
      );
    }

    Widget button(String label, VoidCallback onTap, {bool danger = false}) => Tap(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          hoverColor: danger ? theme.dangerSoft : theme.hover,
          onTap: onTap,
          child: Center(
            widthFactor: 1,
            child: Text(label, style: theme.text(12, color: danger ? theme.danger : theme.secondary)),
          ),
        );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: _tablePy),
      child: Hover(
        builder: (hovered) => Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 4, children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Table(
                defaultColumnWidth: const FixedColumnWidth(160),
                border: TableBorder.all(color: theme.hairline, borderRadius: BorderRadius.circular(6)),
                children: [
                  for (var r = 0; r < rows.length; r++)
                    TableRow(
                      decoration: r == 0 ? const BoxDecoration(color: theme.tableHeader) : null,
                      children: [for (var c = 0; c < cols; c++) cell(r, c)],
                    ),
                ],
              ),
            ),
          ),
          Opacity(
            opacity: hovered || isTouch ? 1 : 0,
            child: Wrap(spacing: 2, children: [
              button('+ Fila', () => _setRows(id, [...rows, List.filled(cols, '')])),
              button('+ Columna', () => _setRows(id, [for (final r in rows) [...r, '']])),
              if (rows.length > 1) button('− Fila', () => _setRows(id, rows.sublist(0, rows.length - 1))),
              if (cols > 1) button('− Columna', () => _setRows(id, [for (final r in rows) r.sublist(0, cols - 1)])),
              button('Eliminar tabla', () => _deleteBlock(id), danger: true),
            ]),
          ),
        ]),
      ),
    );
  }

  /// "Relaciones entrantes": links other notes point at this one, each opening its source.
  Widget _incoming() => Container(
        margin: const EdgeInsets.only(left: _gutter, top: 24),
        padding: const EdgeInsets.only(top: 12),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: theme.hairline))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 2, children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text('Relaciones entrantes', style: theme.text(11, weight: FontWeight.w600, color: theme.tertiary)),
          ),
          for (final link in widget.incoming)
            Tap(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              onTap: () => widget.onOpen(link.id),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: '← ${link.title}', style: theme.text(13, line: 21, color: theme.accent)),
                if (link.caption.isNotEmpty)
                  TextSpan(text: '  — ${link.caption}', style: theme.text(13, line: 21, color: theme.secondary)),
              ])),
            ),
        ]),
      );

  /// Part of a box that changes it when dragged; the whole drag is one edit.
  Widget _dragHandle(Box box, String label, MouseCursor cursor, Box Function(Box start, Offset by) change, Widget child) {
    void end() {
      _drag = null;
      _changed();
    }

    return Semantics(
      label: label,
      child: MouseRegion(
        cursor: cursor,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // Not the trackpad: two fingers here scroll the canvas.
          supportedDevices: const {PointerDeviceKind.mouse, PointerDeviceKind.touch, PointerDeviceKind.stylus},
          dragStartBehavior: DragStartBehavior.down,
          onPanStart: (d) => _drag = (box, d.globalPosition, note.strokes, _strokesOn(box)),
          onPanUpdate: (d) {
            final (start, from, strokes, carried) = _drag!;
            final i = note.boxes.indexWhere((x) => x.id == box.id);
            if (i < 0) return;
            setState(() {
              final now = note.boxes[i] = change(start, d.globalPosition - from);
              final by = Offset(now.x - start.x, now.y - start.y);
              final scales = now.w != start.w && _onlyImages(now);
              note.strokes = by == Offset.zero && !scales
                  ? strokes
                  : [
                      for (final s in strokes)
                        if (!carried.contains(s)) s else if (scales) _scaled(s, start, now) else s.shift(by),
                    ];
            });
          },
          onPanEnd: (_) => end(),
          child: child,
        ),
      ),
    );
  }

  Widget _box(Box box, List<int> visible) => Padding(
        key: ValueKey(box.id),
        padding: EdgeInsets.only(left: box.x, top: box.y),
        child: SizedBox(
          width: box.w + _pad,
          child: DragTarget<int>(
            onAcceptWithDetails: (d) => _moveBlock(d.data, null, box: box.id),
            // Clicks between the blocks must not reach the canvas.
            builder: (context, dragged, _) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: () {},
              child: Hover(
                builder: (hovered) => Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: hovered ? theme.hairline : Colors.transparent),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Stack(children: [
                    Padding(
                      padding: const EdgeInsets.only(right: _edge + _pad),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        const SizedBox(height: _strip + _pad),
                        for (final i in visible)
                          if (note.blocks[i].box == box.id) _block(i),
                        MouseRegion(
                          cursor: SystemMouseCursors.text,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _appendTextBlock(box.id),
                            child: SizedBox(
                              height: _strip,
                              child: Stack(children: [if (dragged.isNotEmpty) _dropMarker]),
                            ),
                          ),
                        ),
                      ]),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: _grip,
                      child: _dragHandle(
                        box,
                        'Mover caja',
                        SystemMouseCursors.move,
                        (b, by) => b.copyWith(x: max(0, b.x + by.dx), y: max(0, b.y + by.dy)),
                        ColoredBox(
                          color: hovered || isTouch ? theme.hover : Colors.transparent,
                          child: isTouch
                              ? Center(
                                  child: Container(
                                    width: 32,
                                    height: 4,
                                    decoration: BoxDecoration(color: theme.tertiary, borderRadius: BorderRadius.circular(2)),
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                    Positioned(
                      right: 0,
                      top: 0,
                      child: Tap(
                        label: 'Eliminar caja',
                        width: isTouch ? 44 : 24,
                        height: _grip,
                        alignment: Alignment.center,
                        hoverColor: theme.dangerSoft,
                        onTap: () => _deleteBox(box),
                        child: ExcludeSemantics(
                          child: Opacity(
                            opacity: hovered || isTouch ? 1 : 0,
                            child: Text('×', style: theme.text(12, line: _strip, color: theme.danger)),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 0,
                      top: _grip,
                      bottom: 0,
                      width: _edge,
                      child: _dragHandle(
                        box,
                        'Cambiar ancho',
                        SystemMouseCursors.resizeLeftRight,
                        (b, by) => b.copyWith(w: max(Box.minWidth, b.w + by.dx)),
                        const SizedBox.expand(),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );

  /// Everything on the page. Clicking or dropping a block on an empty spot makes a box there.
  Widget _canvas(double minHeight) {
    final visible = note.visible();
    final ink = note.strokes.fold(Size.zero, (m, s) => Size(max(m.width, s.bounds.right), max(m.height, s.bounds.bottom)));
    final page = DragTarget<int>(
      onAcceptWithDetails: (d) => _moveBlock(d.data, null, box: _addBox(d.offset)),
      builder: (context, _, _) => MouseRegion(
        cursor: SystemMouseCursors.text,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapUp: (d) => _writeAt(d.globalPosition),
          child: Container(
            constraints: BoxConstraints(minHeight: minHeight),
            alignment: Alignment.topLeft,
            padding: const EdgeInsets.fromLTRB(_origin, 28, 0, _margin),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: Box.first.w,
                // +1 for the border of the boxes, whose text it lines up with.
                padding: const EdgeInsets.only(left: _gutter + 1, bottom: 4),
                child: _input(
                  titleField,
                  theme.text(20, line: 28, weight: FontWeight.w600),
                  placeholder: 'Sin título',
                  always: true,
                  math: FieldMath.none,
                  onChanged: () {
                    note.title = _field(titleField).controller.raw;
                    _changed(typing: titleField);
                  },
                  onKey: _onTitleKey,
                ),
              ),
              // Not positioned, so the canvas grows with them.
              Stack(key: _boxesKey, children: [
                for (final b in note.boxes) _box(b, visible),
                Padding(
                  padding: const EdgeInsets.only(top: _pad),
                  child: Stack(children: [
                    _paper(note.strokes, ink),
                    ValueListenableBuilder(valueListenable: _ink, builder: (_, s, _) => _paper([?s])),
                    if (_selected case final s?)
                      IgnorePointer(child: RepaintBoundary(child: CustomPaint(painter: SelectionPainter(s)))),
                  ]),
                ),
              ]),
              if (widget.incoming.isNotEmpty) SizedBox(width: Box.first.w, child: _incoming()),
            ]),
          ),
        ),
      ),
    );
    return Stack(fit: StackFit.passthrough, children: [
      page,
      // While drawing, nothing under it reacts.
      if (_pen.tool != Tool.text)
        Positioned.fill(
          child: MouseRegion(
            cursor: _pen.tool == Tool.select ? SystemMouseCursors.basic : SystemMouseCursors.precise,
          ),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        _view(),
        if (_importing > 0)
          Positioned(
            left: 0,
            right: 0,
            top: 12,
            child: Center(
              heightFactor: 1,
              child: MenuBox(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Text('Importando…', style: theme.text(13)),
                ),
              ),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 12,
          child: Center(
            heightFactor: 1,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: InkBar(
                tool: _pen.tool,
                shape: _pen.shape,
                color: _pen.color,
                onTool: _setTool,
                onShape: (s) => setState(() => _pen.shape = s),
                onColor: (c) => setState(() => _pen.color = c),
                onFiles: _chooseFiles,
                onUndo: _undo.isEmpty ? null : undo,
                onRedo: _redo.isEmpty ? null : redo,
              ),
            ),
          ),
        ),
      ]);

  Widget _view() => LayoutBuilder(builder: (context, view) {
        final right = [
          for (final b in note.boxes) b.x + b.w,
          for (final s in note.strokes) s.bounds.right,
        ].fold(Box.first.w, max);
        final still = _PenPhysics(() => _penAt != null);
        // The two-dimensional scrollable brings no scrollbars of its own.
        return Scrollbar(
          controller: _vertical,
          child: Scrollbar(
            controller: _horizontal,
            child: _inkCapture(TwoDimensionalScrollable(
              horizontalDetails: ScrollableDetails.horizontal(controller: _horizontal, physics: still),
              verticalDetails: ScrollableDetails.vertical(controller: _vertical, physics: still),
              diagonalDragBehavior: DiagonalDragBehavior.free,
              viewportBuilder: (context, vertical, horizontal) => Viewport(
                axisDirection: AxisDirection.right,
                offset: horizontal,
                slivers: [
                  SliverToBoxAdapter(
                    child: SizedBox(
                      width: max(view.maxWidth, _origin + right + _margin),
                      child: Viewport(
                        offset: vertical,
                        slivers: [SliverToBoxAdapter(child: _canvas(view.maxHeight))],
                      ),
                    ),
                  ),
                ],
              ),
            )),
          ),
        );
      });
}

/// The floating list of blocks or notes under the block being edited.
class SlashMenu extends StatefulWidget {
  final String title;
  final List<MenuItem> items;
  final int selected;
  final void Function(Pick pick) onPick;
  const SlashMenu({super.key, required this.title, required this.items, required this.selected, required this.onPick});

  @override
  State<SlashMenu> createState() => _SlashMenuState();
}

class _SlashMenuState extends State<SlashMenu> {
  static const _header = 24.0, _row = 32.0, _pad = 5.0;
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(SlashMenu old) {
    super.didUpdateWidget(old);
    // Keep the selected row in view.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final p = _scroll.position;
      final top = widget.selected == 0 ? 0.0 : _pad + _header + widget.selected * _row;
      final bottom = _pad * 2 + _header + (widget.selected + 1) * _row - p.viewportDimension;
      final to = p.pixels > top ? top : (p.pixels < bottom ? bottom : p.pixels);
      if (to != p.pixels) p.jumpTo(to.clamp(0, p.maxScrollExtent));
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MenuBox(
        width: 260,
        maxHeight: 320,
        child: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.all(_pad),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              height: _header,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.centerLeft,
              child: Text(widget.title, style: theme.text(11, weight: FontWeight.w600, color: theme.tertiary)),
            ),
            if (widget.items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Text('Sin resultados', style: theme.text(13, color: theme.secondary)),
              ),
            for (final (i, item) in widget.items.indexed)
              Tap(
                height: _row,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                color: i == widget.selected ? theme.hover : null,
                onTap: () => widget.onPick(item.pick),
                child: Row(spacing: 8, children: [
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: theme.surface,
                      border: Border.all(color: theme.hairline),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(item.icon, style: theme.text(11, color: theme.secondary)),
                  ),
                  Expanded(child: Text(item.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.text(13))),
                ]),
              ),
          ]),
        ),
      );
}
