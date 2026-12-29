import 'dart:math';
import 'dart:ui' show Offset, Path, Rect, Size;

import 'package:flutter/foundation.dart';

/// Names are the "type" tag in the note files.
enum KindType {
  text,
  heading,
  bullet,
  numbered,
  todo,
  toggle,
  callout,
  quote,
  divider,

  /// Its text is LaTeX.
  equation,
  table,

  /// A picture or a page of a PDF.
  image,

  /// Legacy block-level link to note `target`; `Note.migrate` turns it into inline `[[#target]]`.
  relation,
}

/// What a block is, plus the data of the types that carry some. Immutable: replace it to change it.
@immutable
class Kind {
  final KindType type;
  final int level;
  final bool checked;
  final bool open;
  final List<List<String>> rows;
  final String target;

  /// Of an image: its name in the folder of images, and its width over its height.
  final String file;
  final double ratio;

  const Kind._(this.type,
      {this.level = 0,
      this.checked = false,
      this.open = false,
      this.rows = const [],
      this.target = '',
      this.file = '',
      this.ratio = 1});

  static const text = Kind._(KindType.text);
  static const bullet = Kind._(KindType.bullet);
  static const numbered = Kind._(KindType.numbered);
  static const callout = Kind._(KindType.callout);
  static const quote = Kind._(KindType.quote);
  static const divider = Kind._(KindType.divider);
  static const equation = Kind._(KindType.equation);
  const Kind.heading(int level) : this._(KindType.heading, level: level);
  const Kind.todo(bool checked) : this._(KindType.todo, checked: checked);
  const Kind.toggle(bool open) : this._(KindType.toggle, open: open);
  const Kind.table(List<List<String>> rows) : this._(KindType.table, rows: rows);
  const Kind.relation(String target) : this._(KindType.relation, target: target);
  const Kind.image(String file, double ratio) : this._(KindType.image, file: file, ratio: ratio);
  static const newTable = Kind.table([
    ['', '', ''],
    ['', '', ''],
  ]);

  factory Kind.fromJson(Map<String, dynamic> j) {
    final type = KindType.values.byName(j['type'] as String);
    switch (type) {
      case KindType.heading:
        return Kind.heading(j['level'] as int);
      case KindType.todo:
        return Kind.todo(j['checked'] as bool);
      case KindType.toggle:
        return Kind.toggle(j['open'] as bool);
      case KindType.relation:
        return Kind.relation(j['target'] as String);
      case KindType.table:
        final rows = [for (final r in j['rows'] as List) (r as List).cast<String>().toList()];
        final cols = rows.fold(0, (n, r) => r.length > n ? r.length : n);
        if (cols == 0) throw const FormatException('tabla vacía');
        // The grid needs every row to have the same number of cells.
        return Kind.table([for (final r in rows) [...r, for (var i = r.length; i < cols; i++) '']]);
      case KindType.image:
        final (file, ratio) = (j['file'] as String, (j['ratio'] as num).toDouble());
        if (file.isEmpty || file.contains('/') || !ratio.isFinite || ratio <= 0) {
          throw const FormatException('imagen no válida');
        }
        return Kind.image(file, ratio);
      default:
        return Kind._(type);
    }
  }

  Map<String, dynamic> toJson() => {
        'type': type.name,
        if (type == KindType.heading) 'level': level,
        if (type == KindType.todo) 'checked': checked,
        if (type == KindType.toggle) 'open': open,
        if (type == KindType.table) 'rows': rows,
        if (type == KindType.relation) 'target': target,
        if (type == KindType.image) ...{'file': file, 'ratio': ratio},
      };

  /// Kinds whose Enter continues the same kind and whose empty Enter exits the list.
  bool get isList => const {KindType.bullet, KindType.numbered, KindType.todo, KindType.toggle}.contains(type);

  bool get hasText => takesCursor && type != KindType.table;

  bool get takesCursor => type != KindType.divider && type != KindType.image;

  /// Kind of the block created by Enter after (or above) this one.
  Kind get continued => switch (type) {
        KindType.bullet || KindType.numbered => this,
        KindType.todo => const Kind.todo(false),
        _ => Kind.text,
      };

  @override
  bool operator ==(Object other) =>
      other is Kind &&
      type == other.type &&
      level == other.level &&
      checked == other.checked &&
      open == other.open &&
      target == other.target &&
      file == other.file &&
      ratio == other.ratio &&
      rows.length == other.rows.length &&
      Iterable<int>.generate(rows.length).every((r) => listEquals(rows[r], other.rows[r]));

  @override
  int get hashCode => Object.hash(type, level, checked, open, target, file, ratio, rows.length);

  @override
  String toString() => 'Kind(${toJson()})';
}

/// A container of blocks placed on the page's canvas; its height follows its content.
@immutable
class Box {
  final int id;

  /// From the canvas origin, just below the title. Never negative.
  final double x, y;
  final double w;
  const Box(this.id, this.x, this.y, this.w);

  static const minWidth = 120.0;

  /// The one a page starts with, and the only one of files from before boxes existed.
  static const first = Box(0, 0, 0, 668);

  /// Bad numbers must not make the whole file count as damaged.
  Box.fromJson(Map<String, dynamic> j)
      : this(j['id'] as int, _size(j['x'], 0, 0), _size(j['y'], 0, 0), _size(j['w'], minWidth, first.w));

  static double _size(Object? json, double min, double fallback) =>
      json is num && json.isFinite ? json.toDouble().clamp(min, double.infinity) : fallback;

  Box copyWith({double? x, double? y, double? w}) => Box(id, x ?? this.x, y ?? this.y, w ?? this.w);

  Map<String, dynamic> toJson() => {'id': id, 'x': x, 'y': y, 'w': w};

  @override
  bool operator ==(Object other) => other is Box && id == other.id && x == other.x && y == other.y && w == other.w;

  @override
  int get hashCode => Object.hash(id, x, y, w);
}

class Block {
  final int id;

  /// Id of its [Box]. The blocks of a box are contiguous in the note.
  int box;
  Kind kind;
  String text;
  int indent;

  Block(this.id, this.kind, this.text, this.indent, {this.box = 0});

  Block.fromJson(Map<String, dynamic> j)
      : id = j['id'] as int,
        kind = Kind.fromJson(j['kind'] as Map<String, dynamic>),
        text = j['text'] as String? ?? '',
        indent = j['indent'] as int? ?? 0,
        box = j['box'] as int? ?? 0;

  Map<String, dynamic> toJson() =>
      {'id': id, 'kind': kind.toJson(), 'text': text, 'indent': indent, if (box != 0) 'box': box};

  bool sameAs(Block o) => id == o.id && kind == o.kind && text == o.text && indent == o.indent && box == o.box;
}

int nowMillis() => DateTime.now().millisecondsSinceEpoch;

/// An inline link in block text: `[[#id]]`, optionally followed (directly or after one space) by `(caption)`.
/// The `#` sets stored ids apart from names typed by hand ("[[Proyecto]]").
// shortcut: a literal "[[#abc]]" typed by hand also counts as a link; escape it if that ever bites.
final linkToken = RegExp(r'\[\[#([0-9A-Za-z]+)\]\]');

/// A caption right after a link, parentheses included.
final linkCaption = RegExp(r' ?(\([^)]*\))');

/// LaTeX inside text: `$x^2$`. The rules on spaces and digits keep prices ("$5 y $10") as text. Never
/// spans a link, which a field shows as a private-use character.
final inlineMath = RegExp(r'(?<![\\$])\$(?![\s$])((?:\\.|[^\\$\uE000-\uF8FF])+)(?<!\s)\$(?![0-9$])');

/// Text of the caption following the link that ends at [end], without its parentheses.
String? captionAt(String text, int end) {
  final c = linkCaption.matchAsPrefix(text, end)?[1];
  return c?.substring(1, c.length - 1);
}

/// `text` with every link token shown as its note's title.
String expand(String text, String? Function(String id) titleOf) =>
    text.replaceAllMapped(linkToken, (m) => titleOf(m[1]!) ?? 'Página eliminada');

typedef Incoming = ({String id, String title, String caption});

/// Blocks of other notes linking to note `id`, with the link's caption or else the raw block text.
List<Incoming> incoming(List<Note> notes, String id) => [
      for (final n in notes)
        if (n.id != id)
          for (final b in n.blocks)
            if (linkToken.allMatches(b.text).where((m) => m[1] == id).toList() case final links when links.isNotEmpty)
              (
                id: n.id,
                title: n.title,
                caption: links.map((m) => captionAt(b.text, m.end)).nonNulls.firstOrNull ?? b.text,
              ),
    ];

typedef Hit = ({Note note, String snippet});

/// Lowercase and without accents. Keeps "ñ", a letter of its own.
String _fold(String s) =>
    s.toLowerCase().replaceAllMapped(RegExp('[áéíóúü]'), (m) => 'aeiouu'['áéíóúü'.indexOf(m[0]!)]);

/// Notes with `query` in the title, then those with it only in a block or table cell. `snippet` is
/// the text around the first match in the content, or empty.
List<Hit> search(List<Note> notes, String query, Map<String, String> titles) {
  final q = _fold(query.trim());
  if (q.isEmpty) return [];
  final (byTitle, byText) = (<Hit>[], <Hit>[]);
  for (final n in notes) {
    var snippet = '';
    for (final raw in n.blocks.expand((b) => b.kind.type == KindType.table ? b.kind.rows.expand((r) => r) : [b.text])) {
      final text = expand(raw, (id) => titles[id]);
      final at = _fold(text).indexOf(q);
      if (at < 0) continue;
      // Start a word or so before the match, so it isn't cut off in a narrow row.
      final from = at <= 12 ? 0 : text.lastIndexOf(' ', (at - 8).clamp(0, text.length)) + 1;
      snippet = from == 0 ? text : '…${text.substring(from)}';
      break;
    }
    if (_fold(n.title).contains(q)) {
      byTitle.add((note: n, snippet: snippet));
    } else if (snippet.isNotEmpty) {
      byText.add((note: n, snippet: snippet));
    }
  }
  return [...byTitle, ...byText];
}

final _numberedPrefix = RegExp(r'[0-9]+\. ');
const _prefixes = {
  '#### ': Kind.heading(4),
  '### ': Kind.heading(3),
  '## ': Kind.heading(2),
  '# ': Kind.heading(1),
  '- [ ] ': Kind.todo(false),
  '- [x] ': Kind.todo(true),
  '- ': Kind.bullet,
  '* ': Kind.bullet,
  '[] ': Kind.todo(false),
  '[ ] ': Kind.todo(false),
  '> ': Kind.quote,
  '---': Kind.divider,
  r'$$': Kind.equation,
};

/// Markdown shortcut typed at the start of a paragraph: (kind, prefix length).
(Kind, int)? markdownPrefix(String text) {
  // Any "N. " starts a numbered list (pasted lists carry 2., 3., …).
  final number = _numberedPrefix.matchAsPrefix(text);
  if (number != null) return (Kind.numbered, number.end);
  for (final MapEntry(key: prefix, value: kind) in _prefixes.entries) {
    if (text.startsWith(prefix)) return (kind, prefix.length);
  }
  return null;
}

/// A whole line of LaTeX: `$$x^2$$`.
final _mathLine = RegExp(r'^\s*\$\$((?:(?!\$\$).)+)\$\$\s*$');

/// `lines` with each formula that spans several, from `$$` to `$$`, joined in one.
List<String> _joinMath(List<String> lines) {
  final out = <String>[];
  for (var i = 0; i < lines.length; i++) {
    final open = lines[i].trim();
    if (open.startsWith(r'$$') && !open.contains(r'$$', 2)) {
      final end = lines.indexWhere((l) => l.trim().endsWith(r'$$'), i + 1);
      final formula = end < 0 ? '' : lines.sublist(i, end + 1).map((l) => l.trim()).join(' ');
      if (_mathLine.hasMatch(formula)) {
        out.add(formula);
        i = end;
        continue;
      }
    }
    out.add(lines[i]);
  }
  return out;
}

/// A pasted line's markdown kind and remaining text. "---" and "$$…$$" count only as the whole line.
(Kind, String)? _markdownLine(String line) {
  if (_mathLine.firstMatch(line) case final m?) return (Kind.equation, m[1]!.trim());
  final md = markdownPrefix(line);
  if (md == null || md.$1 == Kind.equation || (md.$1 == Kind.divider && line.length != md.$2)) return null;
  return (md.$1, line.substring(md.$2));
}

/// Index in `theme.tags` of the color of blocs and sections without one.
const graphite = 7;

/// A bad color must not make the whole file count as damaged.
int _color(Object? json) => json is int && json >= 0 && json <= graphite ? json : graphite;

/// Holds pages; each page (`Note`) names its section, so moving one rewrites only that page.
@immutable
class Section {
  final String id, name;
  final int color;
  const Section(this.id, this.name, {this.color = graphite});

  Section.fromJson(Map<String, dynamic> j) : this(j['id'] as String, j['name'] as String, color: _color(j['color']));

  Section copyWith({String? name, int? color}) => Section(id, name ?? this.name, color: color ?? this.color);

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'color': color};
}

/// A notebook. Always has at least one section.
@immutable
class Bloc {
  final String id, name;
  final List<Section> sections;
  final int color;

  /// Its sections are hidden in the sidebar.
  final bool closed;
  const Bloc(this.id, this.name, this.sections, {this.color = graphite, this.closed = false});

  factory Bloc.fromJson(Map<String, dynamic> j) {
    final sections = [for (final s in j['sections'] as List) Section.fromJson(s as Map<String, dynamic>)];
    if (sections.isEmpty) throw const FormatException('bloc sin secciones');
    return Bloc(j['id'] as String, j['name'] as String, sections,
        color: _color(j['color']), closed: j['closed'] == true);
  }

  Bloc copyWith({String? name, List<Section>? sections, int? color, bool? closed}) =>
      Bloc(id, name ?? this.name, sections ?? this.sections,
          color: color ?? this.color, closed: closed ?? this.closed);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'color': color,
        'closed': closed,
        'sections': [for (final s in sections) s.toJson()],
      };
}

/// Distance from `p` to the segment from `a` to `b`.
double segmentDistance(Offset p, Offset a, Offset b) {
  final (ab, ap) = (b - a, p - a);
  final t = ab == Offset.zero ? 0.0 : ((ap.dx * ab.dx + ap.dy * ab.dy) / ab.distanceSquared).clamp(0.0, 1.0);
  return (ap - ab * t).distance;
}

/// A freehand line or a figure on the page. Compared by identity: copies of a note share their strokes.
class Stroke {
  /// Index in `theme.tags`.
  final int color;
  final bool dotted;

  /// Straight between its points; freehand ones are curves.
  final bool sharp;

  /// Arrowheads: 0 none, 1 at the end, 2 at both ends.
  final int arrows;

  /// From the canvas origin, like boxes, but may be negative (over the title). At least one.
  final List<Offset> points;
  Stroke(this.color, this.points, {this.dotted = false, this.sharp = false, this.arrows = 0});

  late final Rect bounds = points.fold(
      points.first & Size.zero, (r, p) => r.expandToInclude(p & Size.zero));

  /// The same pen over other points.
  Stroke withPoints(List<Offset> points) => Stroke(color, points, dotted: dotted, sharp: sharp, arrows: arrows);

  Stroke shift(Offset by) => withPoints([for (final p in points) p + by]);

  /// Where it is resized from: the ends of a line, or the corners, clockwise.
  late final List<Offset> handles = switch (points.length) {
    1 => const [],
    2 => points,
    _ => [bounds.topLeft, bounds.topRight, bounds.bottomRight, bounds.bottomLeft],
  };

  static const _minSize = 8.0;

  /// With handle `i` at `to`: moves that end, or scales from the opposite corner, past which it flips.
  Stroke resize(int i, Offset to, {bool proportional = false}) {
    if (points.length == 2) return withPoints([i == 0 ? to : points[0], i == 1 ? to : points[1]]);
    final anchor = handles[(i + 2) % 4];
    final (old, now) = (handles[i] - anchor, to - anchor);
    // Never flat, which could not be undone by dragging back. What already is flat stays so.
    double scale(double old, double now) {
      if (old == 0) return 1;
      final size = max(now.abs(), min(old.abs(), _minSize));
      return (now == 0 ? old : now).sign * size / old;
    }

    var (sx, sy) = (scale(old.dx, now.dx), scale(old.dy, now.dy));
    if (proportional) {
      final k = max(old.dx == 0 ? 0.0 : sx.abs(), old.dy == 0 ? 0.0 : sy.abs());
      (sx, sy) = (sx.sign * k, sy.sign * k);
    }
    return withPoints([for (final p in points) anchor + (p - anchor).scale(sx, sy)]);
  }

  /// What is painted. Kept, like the bounds and the text of the points: a page repaints and saves all its strokes at once.
  late final Path path = () {
    final p = points;
    // Curves between the midpoints, so the corners at the points don't show.
    final path = Path()..moveTo(p.first.dx, p.first.dy);
    for (var i = 1; i < p.length - 1; i++) {
      if (sharp) {
        path.lineTo(p[i].dx, p[i].dy);
        continue;
      }
      final mid = (p[i] + p[i + 1]) / 2;
      path.quadraticBezierTo(p[i].dx, p[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(p.last.dx, p.last.dy);
    if (p.length > 1) {
      if (arrows > 0) _addHead(path, p[p.length - 2], p.last);
      if (arrows > 1) _addHead(path, p[1], p.first);
    }
    return path;
  }();

  static void _addHead(Path path, Offset from, Offset tip) {
    if (from == tip) return;
    final back = (from - tip).direction;
    final size = min(12.0, (from - tip).distance / 3);
    final (a, b) = (tip + Offset.fromDirection(back - 0.5, size), tip + Offset.fromDirection(back + 0.5, size));
    path
      ..moveTo(a.dx, a.dy)
      ..lineTo(tip.dx, tip.dy)
      ..lineTo(b.dx, b.dy);
  }

  static const _dotGap = 6.0;

  /// The path as evenly spaced dots.
  late final List<Offset> dots = [
    for (final m in path.computeMetrics())
      for (var at = 0.0; at <= m.length; at += _dotGap) m.getTangentForOffset(at)!.position,
  ];

  /// Whether any part of it is within `radius` of `p`.
  bool touches(Offset p, double radius) {
    if (!bounds.inflate(radius).contains(p)) return false;
    var a = points.first;
    for (final b in points) {
      if (segmentDistance(p, a, b) <= radius) return true;
      a = b;
    }
    return false;
  }

  /// Null if damaged: one bad stroke must not make the whole file count as damaged.
  static Stroke? fromJson(Object? j) {
    if (j is! Map || j['points'] is! String) return null;
    final n = [for (final s in (j['points'] as String).split(' ')) double.tryParse(s) ?? double.nan];
    if (n.length.isOdd || n.any((v) => !v.isFinite)) return null;
    return Stroke(_color(j['color']), [for (var i = 0; i < n.length; i += 2) Offset(n[i], n[i + 1])],
        dotted: j['dotted'] == true,
        sharp: j['sharp'] == true,
        arrows: switch (j['arrows']) { 1 => 1, 2 => 2, _ => 0 });
  }

  /// Points go in one string: as a list, the indented file would have a line per number.
  late final String _points =
      [for (final p in points) '${p.dx.toStringAsFixed(1)} ${p.dy.toStringAsFixed(1)}'].join(' ');

  Map<String, dynamic> toJson() => {
        'color': color,
        'dotted': dotted,
        if (sharp) 'sharp': true,
        if (arrows > 0) 'arrows': arrows,
        'points': _points,
      };
}

/// A page.
class Note {
  String id;

  /// Id of its section; empty in files from before sections existed.
  String section;

  /// Id of the page this one is a subpage of, or empty. A subpage has no subpages.
  String parent;

  /// Place among its siblings, highest first. Files from before it existed use `updatedAt`.
  int order;
  String title;
  int updatedAt;
  List<Block> blocks;
  List<Box> boxes;

  /// Bottom to top. Copies share the list: replace it to change it.
  List<Stroke> strokes;

  Note({
    required this.id,
    this.section = '',
    this.parent = '',
    int? order,
    this.title = '',
    this.updatedAt = 0,
    required this.blocks,
    List<Box>? boxes,
    this.strokes = const [],
  })  : order = order ?? updatedAt,
        boxes = boxes ?? [Box.first];

  factory Note.create() {
    final now = nowMillis();
    return Note(id: now.toRadixString(16), updatedAt: now, blocks: [Block(1, Kind.text, '', 0)]);
  }

  Note.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        section = j['section'] as String? ?? '',
        parent = j['parent'] as String? ?? '',
        order = j['order'] as int? ?? j['updated_at'] as int,
        title = j['title'] as String,
        updatedAt = j['updated_at'] as int,
        blocks = [for (final b in j['blocks'] as List) Block.fromJson(b as Map<String, dynamic>)],
        boxes = [
          if (j['boxes'] case final List boxes)
            for (final b in boxes) Box.fromJson(b as Map<String, dynamic>)
          else
            Box.first,
        ],
        strokes = [
          if (j['strokes'] case final List strokes)
            for (final s in strokes) ?Stroke.fromJson(s),
        ] {
    // Text in a box that isn't listed must still show.
    for (final b in blocks) {
      if (!boxes.any((x) => x.id == b.box)) boxes.add(Box(b.box, 0, 0, Box.first.w));
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        if (section.isNotEmpty) 'section': section,
        if (parent.isNotEmpty) 'parent': parent,
        'order': order,
        'title': title,
        'updated_at': updatedAt,
        'blocks': [for (final b in blocks) b.toJson()],
        if (!listEquals(boxes, const [Box.first])) 'boxes': [for (final b in boxes) b.toJson()],
        if (strokes.isNotEmpty) 'strokes': [for (final s in strokes) s.toJson()],
      };

  Note clone() => Note(
      id: id,
      section: section,
      parent: parent,
      order: order,
      title: title,
      updatedAt: updatedAt,
      blocks: [for (final b in blocks) Block(b.id, b.kind, b.text, b.indent, box: b.box)],
      boxes: [...boxes],
      strokes: strokes);

  /// Same content. Ignores section, parent and order: moving a page is not an edit to undo.
  bool sameAs(Note o) =>
      id == o.id &&
      title == o.title &&
      updatedAt == o.updatedAt &&
      listEquals(boxes, o.boxes) &&
      listEquals(strokes, o.strokes) &&
      blocks.length == o.blocks.length &&
      Iterable<int>.generate(blocks.length).every((i) => blocks[i].sameAs(o.blocks[i]));

  /// Turn legacy `relation` blocks into text blocks with an inline link.
  void migrate() {
    for (final b in blocks) {
      if (b.kind.type != KindType.relation) continue;
      b.text = '[[#${b.kind.target}]]${b.text.isEmpty ? '' : '(${b.text})'}';
      b.kind = Kind.text;
    }
  }

  /// A new block with a free id; the caller inserts it.
  Block block(Kind kind, String text, int indent, {int box = 0}) =>
      Block(blocks.fold(0, (m, b) => b.id > m ? b.id : m) + 1, kind, text, indent, box: box);

  /// Add an empty box and return its id.
  int addBox(double x, double y, double w) {
    final id = boxes.fold(-1, (m, b) => b.id > m ? b.id : m) + 1;
    boxes.add(Box(id, x, y, w));
    return id;
  }

  /// End (exclusive) of the blocks of `box`; the end of the note when it has none.
  int boxEnd(int box) {
    final last = blocks.lastIndexWhere((b) => b.box == box);
    return last < 0 ? blocks.length : last + 1;
  }

  /// Remove the boxes that hold nothing or a lone empty paragraph, except `keep`.
  void dropEmptyBoxes({int? keep}) {
    boxes.removeWhere((x) {
      if (x.id == keep) return false;
      final own = blocks.where((b) => b.box == x.id).toList();
      if (own.length > 1 || own.any((b) => b.kind != Kind.text || b.text.isNotEmpty)) return false;
      blocks.removeWhere((b) => b.box == x.id);
      return true;
    });
  }

  /// Index of the block with this id, or -1.
  int indexOf(int id) => blocks.indexWhere((b) => b.id == id);

  /// End (exclusive) of the block at `idx` plus every following block nested deeper than it.
  int subtreeEnd(int idx) {
    final end = blocks.indexWhere((b) => b.indent <= blocks[idx].indent || b.box != blocks[idx].box, idx + 1);
    return end < 0 ? blocks.length : end;
  }

  /// Indices of blocks not hidden inside a closed toggle.
  List<int> visible() {
    final out = <int>[];
    for (var i = 0; i < blocks.length;) {
      out.add(i);
      i = blocks[i].kind == const Kind.toggle(false) ? subtreeEnd(i) : i + 1;
    }
    return out;
  }

  /// 1-based number of a numbered-list item, counting siblings at the same indent.
  int numberFor(int idx) {
    final indent = blocks[idx].indent;
    var n = 1;
    for (final b in blocks.take(idx).toList().reversed) {
      if (b.box != blocks[idx].box) break;
      if (b.indent > indent) continue;
      if (b.indent < indent || b.kind != Kind.numbered) break;
      n++;
    }
    return n;
  }

  /// Enter pressed in block `idx` with the cursor at `offset`. Returns the block to focus (cursor at
  /// its start), or null when the block changed in place and focus stays.
  int? enter(int idx, int offset) {
    final b = blocks[idx];
    if (b.kind.isList && b.text.isEmpty) {
      if (b.indent > 0) {
        b.indent--;
      } else {
        b.kind = Kind.text;
      }
      return null;
    }
    if (offset == 0 && b.text.isNotEmpty) {
      // Notion-style: Enter at the start pushes an empty paragraph above.
      blocks.insert(idx, block(b.kind.continued, '', b.indent, box: b.box));
      return idx + 1;
    }
    // Half a formula is no formula.
    if (b.kind == Kind.equation) offset = b.text.length;
    var (kind, indent, at) = (b.kind.continued, b.indent, idx + 1);
    if (b.kind.type == KindType.toggle) {
      b.kind = const Kind.toggle(true);
      indent++;
    } else if (b.kind.isList) {
      at = subtreeEnd(idx);
    }
    final tail = b.text.substring(offset);
    b.text = b.text.substring(0, offset);
    blocks.insert(at, block(kind, tail, indent, box: b.box));
    return at;
  }

  /// Backspace at the start of block `idx`. Returns (block to focus, cursor offset), if focus moves.
  (int, int)? backspaceAtStart(int idx) {
    final b = blocks[idx];
    if (b.kind != Kind.text) {
      b.kind = Kind.text;
      return null;
    }
    if (b.indent > 0) {
      b.indent--;
      return null;
    }
    final vis = visible();
    final pos = vis.indexOf(idx);
    if (pos < 1) return null;
    final prev = blocks[vis[pos - 1]];
    if (prev.box != b.box) return null;
    switch (prev.kind.type) {
      case KindType.divider:
        blocks.removeAt(vis[pos - 1]);
        return (idx - 1, 0);
      case KindType.table || KindType.image:
        return null;
      case KindType.equation when b.text.isNotEmpty:
        // Prose must not end up inside the formula.
        return (vis[pos - 1], prev.text.length);
      default:
        blocks.removeAt(idx);
        final cursor = prev.text.length;
        prev.text += b.text;
        return (vis[pos - 1], cursor);
    }
  }

  /// Paste several lines at `offset` of block `idx`: the first joins the block, the rest become new
  /// blocks, and the old tail follows the last line. Markdown prefixes ("# ", "- ", "1. ", "---"…)
  /// set the kind of new blocks, and of the block itself when it is an empty paragraph.
  /// Returns (last block, cursor).
  (int, int) pasteLines(int idx, int offset, List<String> lines) {
    if (lines.isEmpty) return (idx, offset);
    lines = _joinMath(lines);
    final b = blocks[idx];
    final (cont, indent, tail) = (b.kind.continued, b.indent, b.text.substring(offset));
    final first = _markdownLine(lines.first);
    if (first != null && b.kind == Kind.text && b.text.isEmpty) {
      b.kind = first.$1;
      b.text = first.$2;
    } else {
      b.text = b.text.substring(0, offset) + lines.first;
    }
    var last = idx;
    for (final line in lines.skip(1)) {
      final (kind, text) = _markdownLine(line) ?? (cont, line);
      blocks.insert(++last, block(kind, text, indent, box: b.box));
    }
    // A divider can't hold the cursor or the tail, nor a formula the tail: continue in a paragraph after it.
    if (const {KindType.divider, KindType.equation}.contains(blocks[last].kind.type)) blocks.insert(++last, block(Kind.text, '', indent, box: b.box));
    final cursor = blocks[last].text.length;
    blocks[last].text += tail;
    return (last, cursor);
  }

  /// Move block `id` with its nested children before block `before`, taking the target's box and
  /// indent, or to the end of `box` (its own if not given). No-op when the target is the block itself or one of its children.
  void moveBlock(int id, int? before, {int? box}) {
    final from = indexOf(id);
    if (from < 0) return;
    final end = subtreeEnd(from);
    final moved = blocks.sublist(from, end);
    if (moved.any((b) => b.id == before)) return;
    blocks.removeRange(from, end);
    final target = before == null ? -1 : indexOf(before);
    final dest = target < 0 ? box ?? moved.first.box : blocks[target].box;
    final (at, indent) = target < 0 ? (boxEnd(dest), 0) : (target, blocks[target].indent);
    final delta = indent - moved.first.indent;
    for (final b in moved) {
      b.indent += delta;
      b.box = dest;
    }
    blocks.insertAll(at, moved);
  }

  /// Tab / Shift-Tab: moves the block and its nested children together.
  void indent(int idx, {required bool deeper}) {
    final cur = blocks[idx].indent;
    final max = idx == 0 || blocks[idx - 1].box != blocks[idx].box ? 0 : blocks[idx - 1].indent + 1;
    if (deeper ? cur >= max : cur == 0) return;
    for (final b in blocks.sublist(idx, subtreeEnd(idx))) {
      b.indent += deeper ? 1 : -1;
    }
  }
}
