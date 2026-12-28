import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'editor.dart';
import 'model.dart';
import 'storage.dart' as storage;
import 'theme.dart' as theme;
import 'widgets.dart';

class AmatlApp extends StatefulWidget {
  final Directory dir;
  const AmatlApp({super.key, required this.dir});

  @override
  State<AmatlApp> createState() => _AmatlAppState();
}

class _AmatlAppState extends State<AmatlApp> {
  late final List<Note> _notes = storage.loadAll(widget.dir);
  late String? _selected = _notes.firstOrNull?.id;
  var _editor = GlobalKey<NoteEditorState>();
  String? _menuFor;
  String? _error;

  static String _name(String title) => title.trim().isEmpty ? 'Sin título' : title;

  void _select(String id) {
    if (id == _selected || !_notes.any((n) => n.id == id)) return;
    setState(() {
      _selected = id;
      _editor = GlobalKey();
    });
  }

  // shortcut: saves the whole note on every keystroke; debounce if notes get large.
  void _save(Note note) => setState(() {
        try {
          storage.save(widget.dir, note);
          _error = null;
        } on FileSystemException catch (e) {
          _error = 'No se pudo guardar la nota: $e';
        }
        final i = _notes.indexWhere((n) => n.id == note.id);
        i < 0 ? _notes.insert(0, note) : _notes[i] = note;
        _notes.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      });

  void _newNote() {
    final note = Note.create();
    _save(note);
    _select(note.id);
    WidgetsBinding.instance.addPostFrameCallback((_) => _editor.currentState?.focusTitle());
  }

  void _delete(String id) => setState(() {
        _menuFor = null;
        try {
          storage.delete(widget.dir, id);
        } on FileSystemException catch (e) {
          _error = 'No se pudo eliminar la nota: $e';
          return;
        }
        _notes.removeWhere((n) => n.id == id);
        if (_selected == id) {
          _selected = _notes.firstOrNull?.id;
          _editor = GlobalKey();
        }
      });

  @override
  Widget build(BuildContext context) => MaterialApp(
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
            const SingleActivator(LogicalKeyboardKey.keyZ, meta: true): () => _editor.currentState?.undo(),
            const SingleActivator(LogicalKeyboardKey.keyZ, meta: true, shift: true): () => _editor.currentState?.redo(),
          },
          child: child!,
        ),
        home: Scaffold(
          body: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sidebar(),
            Expanded(
              child: Column(children: [
                if (_error case final error?) _errorBox(error),
                Expanded(child: _content()),
              ]),
            ),
          ]),
        ),
      );

  Widget _content() {
    final note = _notes.where((n) => n.id == _selected).firstOrNull;
    if (note == null) return _empty();
    final titles = {for (final n in _notes) n.id: _name(n.title)};
    return NoteEditor(
      key: _editor,
      note: note,
      titles: titles,
      // shortcut: rescans every note on each save; index links if there are thousands of notes.
      incoming: [
        for (final l in incoming(_notes, note.id))
          (id: l.id, title: _name(l.title), caption: expand(l.caption, (id) => titles[id])),
      ],
      onChanged: _save,
      onOpen: _select,
      onCreate: _save,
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

  Widget _sidebar() => Container(
        width: 232,
        padding: const EdgeInsets.fromLTRB(8, 38, 8, 0),
        decoration: const BoxDecoration(
          color: theme.sidebar,
          border: Border(right: BorderSide(color: theme.hairline)),
        ),
        child: Column(children: [
          Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            child: Row(children: [
              Expanded(child: Text('Notas', style: theme.text(11, weight: FontWeight.w600, color: theme.tertiary))),
              Tap(
                label: 'Nueva nota',
                width: 22,
                height: 22,
                radius: 7,
                hoverColor: theme.sidebarHover,
                alignment: Alignment.center,
                onTap: _newNote,
                child: ExcludeSemantics(child: Text('+', style: theme.text(16, line: 20, color: theme.secondary))),
              ),
            ]),
          ),
          Expanded(
            child: ListView.separated(
              padding: EdgeInsets.zero,
              itemCount: _notes.length,
              separatorBuilder: (_, _) => const SizedBox(height: 1),
              itemBuilder: (_, i) => _row(_notes[i]),
            ),
          ),
        ]),
      );

  Widget _row(Note note) {
    final selected = note.id == _selected;
    final open = note.id == _menuFor;
    return Hover(
      key: ValueKey(note.id),
      builder: (hovered) => Tap(
        height: 30,
        radius: 7,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        color: selected ? theme.accent : null,
        hoverColor: selected ? theme.accent : theme.sidebarHover,
        onTap: () => _select(note.id),
        child: Row(spacing: 6, children: [
          Expanded(
            child: Text(
              _name(note.title),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.text(13, color: selected ? theme.surface : theme.ink),
            ),
          ),
          // The button and its menu count as one region, so clicking the button closes the menu once.
          TapRegion(
            groupId: 'menu-${note.id}',
            onTapOutside: open ? (_) => setState(() => _menuFor = null) : null,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Opacity(
                opacity: hovered || open ? 1 : 0,
                child: Tap(
                  label: 'Más acciones',
                  width: 20,
                  height: 20,
                  hoverColor: Colors.transparent,
                  alignment: Alignment.center,
                  onTap: () => setState(() => _menuFor = open ? null : note.id),
                  child: ExcludeSemantics(
                    child: Text('⋯', style: theme.text(13, color: selected ? theme.surface : theme.secondary)),
                  ),
                ),
              ),
              if (open) Popup(child: TapRegion(groupId: 'menu-${note.id}', child: _rowMenu(note.id))),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _rowMenu(String id) => MenuBox(
        width: 180,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Tap(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            hoverColor: theme.dangerSoft,
            alignment: Alignment.centerLeft,
            onTap: () => _delete(id),
            child: Text('Eliminar nota', style: theme.text(13, color: theme.danger)),
          ),
        ),
      );

  Widget _empty() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
          Text('No hay notas', style: theme.text(13, weight: FontWeight.w500)),
          Text('Crea una nota para empezar a escribir.', style: theme.text(12, color: theme.secondary)),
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
              child: Text('Nueva nota  ⌘N', style: theme.text(13, weight: FontWeight.w500, color: theme.surface)),
            ),
          ),
        ]),
      );
}
