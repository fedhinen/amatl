import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'editor.dart';
import 'images.dart';
import 'ink.dart';
import 'model.dart';
import 'storage.dart' as storage;
import 'theme.dart' as theme;
import 'widgets.dart';

/// Pages with this many strokes are saved after a pause: writing them takes long enough to notice.
const heavyPage = 500;

/// The menu: widths of the blocs and pages columns, and the space above them, where its button is.
const _blocsWidth = 232.0;
const _pagesWidth = 220.0;
const _menuTop = 38.0;

class AmatlApp extends StatefulWidget {
  final Directory dir;
  const AmatlApp({super.key, required this.dir});

  @override
  State<AmatlApp> createState() => _AmatlAppState();
}

class _AmatlAppState extends State<AmatlApp> {
  late final List<Note> _notes;
  late List<Bloc> _blocs;

  /// Section shown in the pages column; the open page is always one of its pages.
  late String _section;
  late String? _selected;
  var _editor = GlobalKey<NoteEditorState>();
  final _pen = Pen();

  /// Heavy pages with changes not on disk, since when, and the wait to write them.
  final _unsaved = <String>{};
  int _unsavedSince = 0;
  Timer? _saveTimer;
  late final AppLifecycleListener _lifecycle;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  String? _menuFor;
  String? _renaming;
  String? _error;

  /// Whether the menu is open; null until the button is used, when it depends on the width.
  bool? _menu;

  @override
  void initState() {
    super.initState();
    _blocs = storage.loadBlocs(widget.dir);
    _notes = storage.loadAll(widget.dir);
    storage.sweepImages(widget.dir, _notes);
    filesChannel.setMethodCallHandler((call) async {
      if (call.method != 'drop') throw MissingPluginException();
      final {'paths': List<Object?> paths, 'x': double x, 'y': double y} = call.arguments as Map;
      _editor.currentState?.dropFiles(paths.cast(), Offset(x, y));
    });
    final known = {for (final b in _blocs) for (final s in b.sections) s.id};
    final first = _blocs.first.sections.first.id;
    // Pages from before sections, or whose section is gone. Their files change only when next saved.
    for (final n in _notes) {
      if (!known.contains(n.section)) n.section = first;
    }
    // A subpage whose parent is gone, elsewhere or a subpage itself would never show.
    for (final n in _notes) {
      if (!_notes.any((p) => p.id == n.parent && p.section == n.section && p.parent.isEmpty)) n.parent = '';
    }
    _selected = _notes.firstOrNull?.id;
    _section = _notes.firstOrNull?.section ?? first;
    _lifecycle = AppLifecycleListener(
      onHide: () => setState(_flush),
      onExitRequested: () async {
        _flush();
        return AppExitResponse.exit;
      },
    );
  }

  @override
  void dispose() {
    _flush();
    filesChannel.setMethodCallHandler(null);
    _lifecycle.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  static String _name(String title) => title.trim().isEmpty ? 'Sin título' : title;

  Map<String, String> get _titles => {for (final n in _notes) n.id: _name(n.title)};

  Note? _note(String? id) => _notes.where((n) => n.id == id).firstOrNull;

  Bloc? _blocOf(String section) => _blocs.where((b) => b.sections.any((s) => s.id == section)).firstOrNull;

  /// Subpages of `parent`, or with an empty one the section's main pages, in order.
  List<Note> _level(String section, String parent) =>
      [for (final n in _notes) if (n.section == section && n.parent == parent) n]..sort((a, b) {
          final c = b.order.compareTo(a.order);
          return c != 0 ? c : b.id.compareTo(a.id);
        });

  /// Every page of a section, each followed by its subpages.
  List<Note> _pages(String section) => [
        for (final p in _level(section, '')) ...[p, ..._level(section, p.id)],
      ];

  /// Runs a disk operation; a failure goes to the error box and returns false.
  bool _try(String failure, VoidCallback io) {
    try {
      io();
      _error = null;
      return true;
    } on FileSystemException catch (e) {
      _error = '$failure: $e';
      return false;
    }
  }

  // ---- Menu

  /// Too little room for menu and page side by side: the menu floats over the page.
  bool get _narrow => MediaQuery.sizeOf(context).width < 700;

  bool get _menuOpen => _menu ?? !_narrow;

  void _setMenu(bool open) {
    // Opening over the page, the on-screen keyboard would cover it. Closing, losing the focus saves the
    // name being edited; removing its field would not.
    if (open ? _narrow : _renaming != null || _searchFocus.hasFocus) FocusManager.instance.primaryFocus?.unfocus();
    _menu = open;
  }

  // ---- Pages

  void _open(String? id) {
    _selected = id;
    _editor = GlobalKey();
  }

  void _select(String id) {
    final note = _note(id);
    if (note == null) return;
    setState(() {
      _endSearch();
      if (_narrow) _setMenu(false);
      if (id == _selected) return;
      _section = note.section;
      if (_blocOf(_section) case final b? when b.closed) _setBlocs(_edit(b.id, closed: false));
      _open(id);
    });
  }

  // shortcut: writes the whole note on every change, on the UI thread; if heavy pages still stutter, use an isolate.
  void _save(Note note) => setState(() {
        final i = _notes.indexWhere((n) => n.id == note.id);
        // The editor's copies, undo history included, may predate a move.
        if (i < 0) {
          note.section = _section;
        } else {
          final Note(:section, :parent, :order) = _notes[i];
          note
            ..section = section
            ..parent = parent
            ..order = order;
        }
        if (note.strokes.length >= heavyPage) {
          _saveSoon(note.id);
        } else if (_write(note)) {
          _unsaved.remove(note.id);
        }
        i < 0 ? _notes.insert(0, note) : _notes[i] = note;
        _notes.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      });

  bool _write(Note note) => _try('No se pudo guardar la página', () => storage.save(widget.dir, note));

  /// Writes page `id` after 1 s without changes, or 10 s after the first one.
  void _saveSoon(String id) {
    final now = nowMillis();
    if (_unsaved.isEmpty) _unsavedSince = now;
    _unsaved.add(id);
    _saveTimer?.cancel();
    final wait = (_unsavedSince + 10000 - now).clamp(0, 1000);
    _saveTimer = Timer(Duration(milliseconds: wait), () => setState(_flush));
  }

  /// Writes what is waiting. A page deleted meanwhile is skipped; one that fails keeps waiting.
  void _flush() {
    _saveTimer?.cancel();
    _unsaved.removeWhere((id) => switch (_note(id)) { null => true, final note => _write(note) });
  }

  void _newNote({String parent = ''}) {
    _menuFor = null;
    final note = Note.create()..parent = parent;
    _save(note);
    _select(note.id);
    // While drawing, the title can't be reached and the keyboard would be in the way.
    if (_pen.tool != Tool.text) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _editor.currentState?.focusTitle());
  }

  /// Puts a page before its new sibling `before`, or last. Its subpages follow it to another section.
  bool _place(Note note, {required String section, String parent = '', Note? before}) {
    final old = [for (final n in _notes) (n, n.section, n.parent, n.order)];
    final changed = [note, if (section != note.section) ..._level(note.section, note.id)];
    final siblings = _level(section, parent)..remove(note);
    final at = before == null ? siblings.length : siblings.indexOf(before);
    for (final n in changed) {
      n.section = section;
    }
    note.parent = parent;
    if (at > 0) {
      note.order = siblings[at - 1].order - 1;
    } else if (siblings.isNotEmpty) {
      note.order = siblings.first.order + 1;
    }
    // Orders are timestamps, so there is nearly always a gap; without one, push the next pages down.
    var last = note.order;
    for (final n in siblings.skip(at).takeWhile((n) => n.order >= last)) {
      n.order = --last;
      changed.add(n);
    }
    if (_try('No se pudo mover la página', () {
      for (final n in changed) {
        storage.save(widget.dir, n);
      }
    })) {
      return true;
    }
    for (final (n, section, parent, order) in old) {
      n
        ..section = section
        ..parent = parent
        ..order = order;
    }
    return false;
  }

  void _move(Note note, String section) => setState(() {
        _menuFor = null;
        if (section == note.section) return;
        _place(note, section: section, before: _level(section, '').firstOrNull);
        // The open page, or its parent, may be the one that moved.
        _section = _note(_selected)?.section ?? _section;
      });

  /// Dropping page `id` on `target`: before it, or on its lower half, inside it.
  Drop? _pageDrop(String id, Note target, bool lower) {
    final note = _note(id);
    if (note == null) return null;
    final nests = _level(note.section, id).isEmpty;
    if (!nests && target.parent.isNotEmpty) return null;
    final inside = lower && nests && target.parent.isEmpty;
    return (
      inside: inside,
      run: () => setState(() => inside
          ? _place(note, section: target.section, parent: target.id)
          : _place(note, section: target.section, parent: target.parent, before: target)),
    );
  }

  void _delete(String id) => setState(() {
        _menuFor = null;
        final note = _note(id);
        if (note == null) return;
        // Its subpages take its place.
        for (final n in _level(note.section, id)) {
          if (!_place(n, section: note.section, before: note)) return;
        }
        if (!_try('No se pudo eliminar la página', () => storage.delete(widget.dir, id))) return;
        _notes.removeWhere((n) => n.id == id);
        if (_selected == id) _open(_pages(_section).firstOrNull?.id);
      });

  // ---- Blocs and sections

  /// Replaces the blocs, unless they can't be saved.
  bool _setBlocs(List<Bloc> blocs) {
    if (!_try('No se pudieron guardar los blocs', () => storage.saveBlocs(widget.dir, blocs))) return false;
    _blocs = blocs;
    return true;
  }

  /// The blocs with bloc or section `id` changed.
  List<Bloc> _edit(String id, {String? name, int? color, bool? closed}) => [
        for (final b in _blocs)
          b.id == id
              ? b.copyWith(name: name, color: color, closed: closed)
              : b.copyWith(sections: [
                  for (final s in b.sections) s.id == id ? s.copyWith(name: name, color: color) : s,
                ]),
      ];

  void _openSection(String id) {
    _endSearch();
    if (id == _section) return;
    _section = id;
    _open(_pages(id).firstOrNull?.id);
  }

  void _newBloc() => setState(() {
        final id = nowMillis().toRadixString(16);
        final bloc = Bloc('b$id', 'Nuevo bloc', [Section('s$id', 'Nueva sección')]);
        if (!_setBlocs([..._blocs, bloc])) return;
        _openSection('s$id');
        _renaming = bloc.id;
      });

  void _newSection(Bloc bloc) => setState(() {
        _menuFor = null;
        final section = Section('s${nowMillis().toRadixString(16)}', 'Nueva sección');
        if (!_setBlocs([
          for (final b in _blocs)
            b.id == bloc.id ? b.copyWith(sections: [...b.sections, section], closed: false) : b,
        ])) {
          return;
        }
        _openSection(section.id);
        _renaming = section.id;
      });

  /// Ends the renaming of bloc or section `id`; a null or blank name keeps the old one.
  void _rename(String id, String? typed) => setState(() {
        if (_renaming == id) _renaming = null;
        final name = typed?.trim() ?? '';
        if (name.isEmpty) return;
        _setBlocs(_edit(id, name: name));
      });

  /// Dropping bloc or section `id` on a bloc: a bloc goes before it, a section goes last inside it.
  Drop? _blocDrop(String id, Bloc target) =>
      _blocs.any((b) => b.id == id) ? _blocBefore(id, target.id) : _sectionDrop(id, target);

  /// Puts bloc `id` before bloc `before`, or last.
  Drop? _blocBefore(String id, [String? before]) {
    final bloc = _blocs.where((b) => b.id == id).firstOrNull;
    if (bloc == null) return null;
    return (
      inside: false,
      run: () => setState(() => _setBlocs([
            for (final b in _blocs)
              if (b.id != id) ...[if (b.id == before) bloc, b],
            if (before == null) bloc,
          ])),
    );
  }

  /// Puts section `id` in `target`, before section `before` or last. A bloc can't lose its only section.
  Drop? _sectionDrop(String id, Bloc target, [String? before]) {
    final home = _blocOf(id);
    if (home == null || (home.id != target.id && home.sections.length == 1)) return null;
    final section = home.sections.firstWhere((s) => s.id == id);
    return (
      inside: before == null,
      run: () => setState(() => _setBlocs([
            for (final b in _blocs)
              b.copyWith(sections: [
                for (final s in b.sections)
                  if (s.id != id) ...[if (s.id == before) section, s],
                if (b.id == target.id && before == null) section,
              ]),
          ])),
    );
  }

  /// Deletes bloc or section `id`. The menu offers it only when it has no pages and is not the last one.
  void _deleteGroup(String id) => setState(() {
        _menuFor = null;
        final home = _blocs.indexWhere((b) => b.sections.any((s) => s.id == _section));
        if (!_setBlocs([
          for (final b in _blocs)
            if (b.id != id) b.copyWith(sections: [for (final s in b.sections) if (s.id != id) s]),
        ])) {
          return;
        }
        if (_blocOf(_section) != null) return;
        _openSection(_blocs[home.clamp(0, _blocs.length - 1)].sections.first.id);
      });

  /// Why a group can't be deleted, or null if it can.
  String? _blocked(Iterable<Section> sections, String? only) {
    final n = sections.fold(0, (n, s) => n + _pages(s.id).length);
    return n == 0 ? only : 'Tiene $n ${n == 1 ? 'página' : 'páginas'}';
  }

  // ---- Search

  // shortcut: rescans every note on each keystroke; index them if there are thousands.
  List<Hit> get _hits => search(_notes, _search.text, _titles);

  void _focusSearch() {
    if (!_menuOpen) {
      setState(() => _setMenu(true));
      // The field doesn't exist until then.
      WidgetsBinding.instance.addPostFrameCallback((_) => _focusSearch());
      return;
    }
    _searchFocus.requestFocus();
    _search.selection = TextSelection(baseOffset: 0, extentOffset: _search.text.length);
  }

  void _endSearch() {
    _search.clear();
    _searchFocus.unfocus();
  }

  // ---- Interface

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        // Outside the app, so a text field with the focus pastes first.
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyV, meta: true, includeRepeats: false): () =>
              _editor.currentState?.pasteFiles(),
        },
        child: _app(),
      );

  Widget _app() => MaterialApp(
        title: 'amatl',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          scaffoldBackgroundColor: theme.surface,
          textSelectionTheme:
              const TextSelectionThemeData(selectionColor: theme.accentSelection, cursorColor: theme.accent),
        ),
        // Around everything, so the shortcuts work wherever the focus is, or with none.
        builder: (context, child) => CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyN, meta: true, includeRepeats: false): _newNote,
            const SingleActivator(LogicalKeyboardKey.keyZ, meta: true): () => _step((e) => e.undo()),
            const SingleActivator(LogicalKeyboardKey.keyZ, meta: true, shift: true): () => _step((e) => e.redo()),
            const SingleActivator(LogicalKeyboardKey.keyK, meta: true): _focusSearch,
            const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _focusSearch,
          },
          child: child!,
        ),
        home: PopScope(
          canPop: !(_narrow && _menuOpen),
          onPopInvokedWithResult: (popped, _) {
            if (!popped) setState(() => _setMenu(false));
          },
          child: Scaffold(body: SafeArea(child: LayoutBuilder(builder: (_, view) => _layout(view.maxWidth)))),
        ),
      );

  Widget _layout(double width) {
    final beside = _menuOpen && !_narrow;
    final scale = min(1.0, width / (_blocsWidth + _pagesWidth));
    final menu = [_blocsColumn(_blocsWidth * scale), _pagesColumn(_pagesWidth * scale)];
    return Stack(fit: StackFit.expand, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (beside) ...menu,
        Expanded(
          child: Column(children: [
            if (!beside) const SizedBox(height: _menuTop),
            if (_error case final error?) _errorBox(error),
            Expanded(child: _content()),
          ]),
        ),
      ]),
      if (_menuOpen && _narrow) ...[
        GestureDetector(
          excludeFromSemantics: true,
          onTap: () => setState(() => _setMenu(false)),
          child: const ColoredBox(color: Color(0x33000000)),
        ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: menu),
        ),
      ],
      Positioned(
        // On macOS, past the window's buttons.
        left: isTouch ? 4 : 88,
        top: isTouch ? 0 : 5,
        child: Tap(
          label: _menuOpen ? 'Ocultar menú' : 'Mostrar menú',
          width: isTouch ? 44 : 28,
          height: isTouch ? _menuTop : 28,
          radius: 7,
          hoverColor: theme.sidebarHover,
          alignment: Alignment.center,
          onTap: () => setState(() => _setMenu(!_menuOpen)),
          // The icon has its bar on the right.
          child: Transform.flip(
            flipX: true,
            child: const Icon(Icons.view_sidebar_outlined, size: 16, color: theme.secondary),
          ),
        ),
      ),
    ]);
  }

  /// ⌘Z while a name or the search is being edited must not change the page behind it.
  void _step(void Function(NoteEditorState) step) {
    if (_editor.currentState case final editor? when _renaming == null && !_searchFocus.hasFocus) step(editor);
  }

  Widget _content() {
    final note = _note(_selected);
    if (note == null) return _empty();
    final titles = _titles;
    return NoteEditor(
      key: _editor,
      note: note,
      dir: widget.dir,
      titles: titles,
      // shortcut: rescans every note on each save; index links if there are thousands of notes.
      incoming: [
        for (final l in incoming(_notes, note.id))
          (id: l.id, title: _name(l.title), caption: expand(l.caption, (id) => titles[id])),
      ],
      onChanged: _save,
      onError: (error) => setState(() => _error = error),
      onOpen: _select,
      onCreate: _save,
      pen: _pen,
    );
  }

  Widget _errorBox(String error) => Container(
        width: double.infinity,
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: theme.dangerSoft,
          border: Border.all(color: theme.dangerEdge),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(error, style: theme.text(13)),
      );

  Widget _blocsColumn(double width) {
    final rows = [
      for (final b in _blocs) ...[
        _row(
          id: b.id,
          name: b.name,
          color: b.color,
          expanded: !b.closed,
          onTap: () => setState(() => _setBlocs(_edit(b.id, closed: !b.closed))),
          dropFor: (id, _) => _blocDrop(id, b),
          menu: () => [
            _menuItem('Nueva sección', () => _newSection(b)),
            _renameItem(b.id),
            _colorItem(b.id, b.color),
            _deleteItem('Eliminar bloc', () => _deleteGroup(b.id),
                blocked: _blocked(b.sections, _blocs.length == 1 ? 'Es el único bloc' : null)),
          ],
        ),
        if (!b.closed)
          for (final s in b.sections)
            _row(
              id: s.id,
              name: s.name,
              color: s.color,
              indent: 18,
              selected: s.id == _section,
              onTap: () => setState(() => _openSection(s.id)),
              dropFor: (id, _) => _sectionDrop(id, b, s.id),
              menu: () => [
                _renameItem(s.id),
                _colorItem(s.id, s.color),
                _deleteItem('Eliminar sección', () => _deleteGroup(s.id),
                    blocked: _blocked([s], b.sections.length == 1 ? 'Es la única sección del bloc' : null)),
              ],
            ),
      ],
    ];
    return _column(
      width: width,
      title: 'Blocs',
      addLabel: 'Nuevo bloc',
      onAdd: _newBloc,
      rows: rows,
      dropAtEnd: _blocBefore,
    );
  }

  Widget _pagesColumn(double width) {
    final searching = _search.text.trim().isNotEmpty;
    final hits = _hits;
    return _column(
      width: width,
      top: SearchField(
        controller: _search,
        focus: _searchFocus,
        placeholder: 'Buscar en todo',
        hint: '⌘K',
        onChanged: () => setState(() {}),
        onEnter: () {
          if (_hits.firstOrNull case final hit?) _select(hit.note.id);
        },
        onEscape: () => setState(_endSearch),
      ),
      title: !searching
          ? _blocs.expand((b) => b.sections).firstWhere((s) => s.id == _section).name
          : switch (hits.length) { 0 => 'Sin resultados', 1 => '1 resultado', final n => '$n resultados' },
      addLabel: 'Nueva página',
      onAdd: _newNote,
      rows: searching
          ? [for (final (i, hit) in hits.indexed) _hitRow(hit, first: i == 0)]
          : [for (final note in _pages(_section)) _pageRow(note)],
      dropAtEnd: (id) => switch (_note(id)) {
        final note? when !searching => (inside: false, run: () => setState(() => _place(note, section: _section))),
        _ => null,
      },
    );
  }

  Widget _pageRow(Note note) => _row(
        id: note.id,
        name: _name(note.title),
        indent: note.parent.isEmpty ? 0 : 18,
        selected: note.id == _selected,
        onTap: () => _select(note.id),
        dropFor: (id, lower) => _pageDrop(id, note, lower),
        menu: () => [
          if (note.parent.isEmpty) _menuItem('Nueva subpágina', () => _newNote(parent: note.id)),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 5, 8, 4),
            child: Text('Mover a', style: theme.text(11, weight: FontWeight.w600, color: theme.tertiary)),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 6 * 28),
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final b in _blocs)
                  for (final s in b.sections)
                    _menuItem('${b.name} / ${s.name}', () => _move(note, s.id), checked: s.id == note.section),
              ]),
            ),
          ),
          Container(height: 1, margin: const EdgeInsets.symmetric(vertical: 4), color: theme.hairline),
          _deleteItem('Eliminar página', () => _delete(note.id)),
        ],
      );

  /// A search result: the page's title over where it is and the text that matched.
  Widget _hitRow(Hit hit, {required bool first}) {
    final bloc = _blocOf(hit.note.section)!;
    final section = bloc.sections.firstWhere((s) => s.id == hit.note.section);
    Widget line(String text, TextStyle style) =>
        Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    return Tap(
      height: 46,
      radius: 7,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      color: first ? theme.accentSoft : null,
      hoverColor: theme.sidebarHover,
      onTap: () => _select(hit.note.id),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line(_name(hit.note.title), theme.text(13, weight: FontWeight.w500)),
          line('${bloc.name} / ${section.name}${hit.snippet.isEmpty ? '' : '  ·  ${hit.snippet}'}',
              theme.text(12, line: 17, color: theme.secondary)),
        ],
      ),
    );
  }

  Widget _column({
    required double width,
    Widget? top,
    required String title,
    required String addLabel,
    required VoidCallback onAdd,
    required List<Widget> rows,
    required Drop? Function(String id) dropAtEnd,
  }) =>
      Container(
        width: width,
        padding: const EdgeInsets.fromLTRB(8, _menuTop, 8, 0),
        decoration: const BoxDecoration(
          color: theme.sidebar,
          border: Border(right: BorderSide(color: theme.hairline)),
        ),
        child: Column(children: [
          if (top != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: top),
          Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            child: Row(children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.text(11, weight: FontWeight.w600, color: theme.tertiary),
                ),
              ),
              Tap(
                label: addLabel,
                width: 22,
                height: 22,
                radius: 7,
                hoverColor: theme.sidebarHover,
                alignment: Alignment.center,
                onTap: onAdd,
                child: ExcludeSemantics(child: Text('+', style: theme.text(16, line: 20, color: theme.secondary))),
              ),
            ]),
          ),
          Expanded(
            child: CustomScrollView(slivers: [
              SliverList.separated(
                itemCount: rows.length,
                separatorBuilder: (_, _) => const SizedBox(height: 1),
                itemBuilder: (_, i) => rows[i],
              ),
              // The space below the rows, never less than a row, takes drops at the end.
              SliverFillRemaining(
                hasScrollBody: false,
                child: DragRow(dropFor: (id, _) => dropAtEnd(id), child: const SizedBox(height: 30)),
              ),
            ]),
          ),
        ]),
      );

  /// A bloc, section or page, with its ⋯ menu.
  Widget _row({
    required String id,
    required String name,
    int? color,
    double indent = 0,
    bool? expanded,
    bool selected = false,
    required VoidCallback onTap,
    required Drop? Function(String dragged, bool lower) dropFor,
    required List<Widget> Function() menu,
  }) {
    final open = id == _menuFor;
    final row = Hover(
      builder: (hovered) => Tap(
        height: 30,
        radius: 7,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        color: selected ? theme.accent : null,
        hoverColor: selected ? theme.accent : theme.sidebarHover,
        onTap: onTap,
        child: Row(spacing: 6, children: [
          if (expanded != null)
            ExcludeSemantics(
              child: SizedBox(
                width: 12,
                child: Text(expanded ? '▾' : '▸', style: theme.text(18, line: 20, color: theme.secondary)),
              ),
            ),
          if (color != null) Emblem(name: name, color: color, selected: selected),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.text(13, color: selected ? theme.surface : theme.ink),
            ),
          ),
          // The button and its menu count as one region, so clicking the button closes the menu once.
          TapRegion(
            groupId: 'menu-$id',
            onTapOutside: open ? (_) => setState(() => _menuFor = null) : null,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Opacity(
                opacity: hovered || open || isTouch ? 1 : 0,
                child: Tap(
                  label: 'Más acciones',
                  width: 20,
                  height: 20,
                  hoverColor: Colors.transparent,
                  alignment: Alignment.center,
                  onTap: () => setState(() => _menuFor = open ? null : id),
                  child: ExcludeSemantics(
                    child: Text('⋯', style: theme.text(13, color: selected ? theme.surface : theme.secondary)),
                  ),
                ),
              ),
              if (open)
                Popup(
                  child: TapRegion(
                    groupId: 'menu-$id',
                    child: MenuBox(
                      width: 220,
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: menu(),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ]),
      ),
    );
    return Padding(
      key: ValueKey(id),
      padding: EdgeInsets.only(left: indent),
      child: id == _renaming
          ? RenameField(name: name, onDone: (name) => _rename(id, name))
          : Semantics(
              expanded: expanded,
              child: DragRow(id: id, label: name, onTap: onTap, dropFor: dropFor, child: row),
            ),
    );
  }

  Widget _menuItem(String label, VoidCallback onTap, {bool danger = false, bool checked = false}) => Tap(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        hoverColor: danger ? theme.dangerSoft : theme.hover,
        onTap: onTap,
        child: Row(children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.text(13, color: danger ? theme.danger : theme.ink),
            ),
          ),
          if (checked) Text('✓', style: theme.text(13, color: theme.accent)),
        ]),
      );

  Widget _renameItem(String id) => _menuItem(
      'Cambiar nombre',
      () => setState(() {
            _menuFor = null;
            _renaming = id;
          }));

  Widget _colorItem(String id, int current) => Row(children: [
        for (final (i, (name, color)) in theme.tags.indexed)
          Expanded(
            child: Semantics(
              selected: i == current,
              child: Tap(
                label: name,
                height: 28,
                alignment: Alignment.center,
                onTap: () => setState(() {
                  _menuFor = null;
                  _setBlocs(_edit(id, color: i));
                }),
                child: Container(
                  width: 18,
                  height: 18,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  child: i == current
                      ? ExcludeSemantics(child: Text('✓', style: theme.text(11, line: 13, color: theme.surface)))
                      : null,
                ),
              ),
            ),
          ),
      ]);

  /// Dimmed, with the reason, when `blocked`.
  Widget _deleteItem(String label, VoidCallback onTap, {String? blocked}) => blocked == null
      ? _menuItem(label, onTap, danger: true)
      : Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: theme.text(13, color: theme.tertiary)),
            Text(blocked, style: theme.text(11, color: theme.tertiary)),
          ]),
        );

  Widget _empty() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
          Text('No hay páginas', style: theme.text(13, weight: FontWeight.w500)),
          Text('Crea una página para empezar a escribir.', style: theme.text(12, color: theme.secondary)),
          const SizedBox(height: 2),
          Tap(
            height: 28,
            radius: 7,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            color: theme.accent,
            hoverColor: theme.accentHover,
            onTap: _newNote,
            child: Center(
              widthFactor: 1,
              child: Text('Nueva página  ⌘N', style: theme.text(13, weight: FontWeight.w500, color: theme.surface)),
            ),
          ),
        ]),
      );
}
