import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'model.dart';

Future<Directory> notesDir() async => Directory(Platform.isAndroid
    ? '${(await getApplicationSupportDirectory()).path}/notes'
    : '${Platform.environment['HOME'] ?? ''}/Library/Application Support/amatl/notes');

const _blocsFile = 'blocs.json';

Iterable<File> _noteFiles(Directory dir) =>
    dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json') && !f.path.endsWith('/$_blocsFile'));

/// Loads every `*.json` note in `dir`, newest first. Unreadable files are skipped, never deleted.
List<Note> loadAll(Directory dir) {
  if (!dir.existsSync()) return [];
  final notes = <Note>[];
  for (final f in _noteFiles(dir)) {
    try {
      notes.add(Note.fromJson(jsonDecode(f.readAsStringSync()) as Map<String, dynamic>)..migrate());
    } catch (e) {
      debugPrint('amatl: no se pudo leer ${f.path}: $e');
    }
  }
  return notes..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
}

Directory imagesDir(Directory dir) => Directory('${dir.path}/images');

/// Deletes the images that no note uses. Only at startup: later, undoing may bring one back.
/// `notes` are all those loaded; if any file could not be read, nothing is deleted, as it may use them.
void sweepImages(Directory dir, List<Note> notes) {
  final images = imagesDir(dir);
  if (!images.existsSync()) return;
  if (_noteFiles(dir).length != notes.length) return;
  final used = {for (final n in notes) for (final b in n.blocks) b.kind.file};
  try {
    for (final f in images.listSync().whereType<File>()) {
      if (!used.contains(f.path.split('/').last)) f.deleteSync();
    }
  } on FileSystemException catch (e) {
    debugPrint('amatl: no se pudieron limpiar las imágenes: $e');
  }
}

/// What there is before the first bloc is saved. The ids are fixed because pages are saved with them.
const defaultBlocs = [
  Bloc('bloc', 'Mi bloc', [Section('general', 'General')]),
];

/// Never empty. A damaged file is set aside as `blocs.json.roto`, so the next save can't overwrite it.
List<Bloc> loadBlocs(Directory dir) {
  final file = File('${dir.path}/$_blocsFile');
  if (!file.existsSync()) return defaultBlocs;
  try {
    final blocs = [for (final b in jsonDecode(file.readAsStringSync()) as List) Bloc.fromJson(b as Map<String, dynamic>)];
    return blocs.isEmpty ? defaultBlocs : blocs;
  } catch (e) {
    debugPrint('amatl: no se pudo leer ${file.path}: $e');
    file.renameSync('${file.path}.roto');
    return defaultBlocs;
  }
}

void saveBlocs(Directory dir, List<Bloc> blocs) => _write(dir, _blocsFile, [for (final b in blocs) b.toJson()]);

void save(Directory dir, Note note) => _write(dir, '${note.id}.json', note.toJson());

/// Atomic write (temp file + rename) so a crash mid-save never leaves a truncated file.
void _write(Directory dir, String name, Object json) {
  dir.createSync(recursive: true);
  final path = '${dir.path}/$name';
  File('$path.tmp')
    ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(json), flush: true)
    ..renameSync(path);
}

void delete(Directory dir, String id) {
  final file = File('${dir.path}/$id.json');
  if (file.existsSync()) file.deleteSync();
}
