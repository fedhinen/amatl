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
  table,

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

  const Kind._(this.type, {this.level = 0, this.checked = false, this.open = false, this.rows = const [], this.target = ''});

  static const text = Kind._(KindType.text);
  static const bullet = Kind._(KindType.bullet);
  static const numbered = Kind._(KindType.numbered);
  static const callout = Kind._(KindType.callout);
  static const quote = Kind._(KindType.quote);
  static const divider = Kind._(KindType.divider);
  const Kind.heading(int level) : this._(KindType.heading, level: level);
  const Kind.todo(bool checked) : this._(KindType.todo, checked: checked);
  const Kind.toggle(bool open) : this._(KindType.toggle, open: open);
  const Kind.table(List<List<String>> rows) : this._(KindType.table, rows: rows);
  const Kind.relation(String target) : this._(KindType.relation, target: target);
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
      };

  /// Kinds whose Enter continues the same kind and whose empty Enter exits the list.
  bool get isList => const {KindType.bullet, KindType.numbered, KindType.todo, KindType.toggle}.contains(type);

  bool get hasText => type != KindType.divider && type != KindType.table;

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
      rows.length == other.rows.length &&
      Iterable<int>.generate(rows.length).every((r) => listEquals(rows[r], other.rows[r]));

  @override
  int get hashCode => Object.hash(type, level, checked, open, target, rows.length);

  @override
  String toString() => 'Kind(${toJson()})';
}

class Block {
  final int id;
  Kind kind;
  String text;
  int indent;

  Block(this.id, this.kind, this.text, this.indent);

  Block.fromJson(Map<String, dynamic> j)
      : id = j['id'] as int,
        kind = Kind.fromJson(j['kind'] as Map<String, dynamic>),
        text = j['text'] as String? ?? '',
        indent = j['indent'] as int? ?? 0;

  Map<String, dynamic> toJson() => {'id': id, 'kind': kind.toJson(), 'text': text, 'indent': indent};

  bool sameAs(Block o) => id == o.id && kind == o.kind && text == o.text && indent == o.indent;
}

int nowMillis() => DateTime.now().millisecondsSinceEpoch;

/// An inline link in block text: `[[#id]]`, optionally followed (directly or after one space) by `(caption)`.
/// The `#` sets stored ids apart from names typed by hand ("[[Proyecto]]").
// shortcut: a literal "[[#abc]]" typed by hand also counts as a link; escape it if that ever bites.
final linkToken = RegExp(r'\[\[#([0-9A-Za-z]+)\]\]');

/// A caption right after a link, parentheses included.
final linkCaption = RegExp(r' ?(\([^)]*\))');

/// Text of the caption following the link that ends at [end], without its parentheses.
String? captionAt(String text, int end) {
  final c = linkCaption.matchAsPrefix(text, end)?[1];
  return c?.substring(1, c.length - 1);
}

/// `text` with every link token shown as its note's title.
String expand(String text, String? Function(String id) titleOf) =>
    text.replaceAllMapped(linkToken, (m) => titleOf(m[1]!) ?? 'Nota eliminada');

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

/// A pasted line's markdown kind and remaining text. "---" counts only as the whole line.
(Kind, String)? _markdownLine(String line) {
  final md = markdownPrefix(line);
  if (md == null || (md.$1 == Kind.divider && line.length != md.$2)) return null;
  return (md.$1, line.substring(md.$2));
}

class Note {
  String id;
  String title;
  int updatedAt;
  List<Block> blocks;

  Note({required this.id, this.title = '', this.updatedAt = 0, required this.blocks});

  factory Note.create() {
    final now = nowMillis();
    return Note(id: now.toRadixString(16), updatedAt: now, blocks: [Block(1, Kind.text, '', 0)]);
  }

  Note.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        title = j['title'] as String,
        updatedAt = j['updated_at'] as int,
        blocks = [for (final b in j['blocks'] as List) Block.fromJson(b as Map<String, dynamic>)];

  Map<String, dynamic> toJson() =>
      {'id': id, 'title': title, 'updated_at': updatedAt, 'blocks': [for (final b in blocks) b.toJson()]};

  Note clone() => Note(
      id: id, title: title, updatedAt: updatedAt, blocks: [for (final b in blocks) Block(b.id, b.kind, b.text, b.indent)]);

  bool sameAs(Note o) =>
      id == o.id &&
      title == o.title &&
      updatedAt == o.updatedAt &&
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
  Block block(Kind kind, String text, int indent) =>
      Block(blocks.fold(0, (m, b) => b.id > m ? b.id : m) + 1, kind, text, indent);

  /// Index of the block with this id, or -1.
  int indexOf(int id) => blocks.indexWhere((b) => b.id == id);

  /// End (exclusive) of the block at `idx` plus every following block nested deeper than it.
  int subtreeEnd(int idx) {
    final end = blocks.indexWhere((b) => b.indent <= blocks[idx].indent, idx + 1);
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
      blocks.insert(idx, block(b.kind.continued, '', b.indent));
      return idx + 1;
    }
    var (kind, indent, at) = (b.kind.continued, b.indent, idx + 1);
    if (b.kind.type == KindType.toggle) {
      b.kind = const Kind.toggle(true);
      indent++;
    } else if (b.kind.isList) {
      at = subtreeEnd(idx);
    }
    final tail = b.text.substring(offset);
    b.text = b.text.substring(0, offset);
    blocks.insert(at, block(kind, tail, indent));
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
    switch (prev.kind.type) {
      case KindType.divider:
        blocks.removeAt(vis[pos - 1]);
        return (idx - 1, 0);
      case KindType.table:
        return null;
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
      blocks.insert(++last, block(kind, text, indent));
    }
    // A divider can't hold the cursor or the tail: continue in a paragraph after it.
    if (blocks[last].kind == Kind.divider) blocks.insert(++last, block(Kind.text, '', indent));
    final cursor = blocks[last].text.length;
    blocks[last].text += tail;
    return (last, cursor);
  }

  /// Move block `id` with its nested children before block `before` (or to the end), taking the
  /// target's indent. No-op when the target is the block itself or one of its children.
  void moveBlock(int id, int? before) {
    final from = indexOf(id);
    if (from < 0) return;
    final end = subtreeEnd(from);
    final moved = blocks.sublist(from, end);
    if (moved.any((b) => b.id == before)) return;
    blocks.removeRange(from, end);
    final target = before == null ? -1 : indexOf(before);
    final (at, indent) = target < 0 ? (blocks.length, 0) : (target, blocks[target].indent);
    final delta = indent - moved.first.indent;
    for (final b in moved) {
      b.indent += delta;
    }
    blocks.insertAll(at, moved);
  }

  /// Tab / Shift-Tab: moves the block and its nested children together.
  void indent(int idx, {required bool deeper}) {
    final cur = blocks[idx].indent;
    final max = idx == 0 ? 0 : blocks[idx - 1].indent + 1;
    if (deeper ? cur >= max : cur == 0) return;
    for (final b in blocks.sublist(idx, subtreeEnd(idx))) {
      b.indent += deeper ? 1 : -1;
    }
  }
}
