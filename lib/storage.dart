import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'model.dart';

Directory notesDir() => Directory('${Platform.environment['HOME'] ?? ''}/Library/Application Support/amatl/notes');

/// Loads every `*.json` note in `dir`, newest first. Unreadable files are skipped, never deleted.
List<Note> loadAll(Directory dir) {
  if (!dir.existsSync()) return [];
  final notes = <Note>[];
  for (final f in dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
    try {
      notes.add(Note.fromJson(jsonDecode(f.readAsStringSync()) as Map<String, dynamic>)..migrate());
    } catch (e) {
      debugPrint('amatl: no se pudo leer ${f.path}: $e');
    }
  }
  return notes..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
}

/// Atomic write (temp file + rename) so a crash mid-save never leaves a truncated note.
void save(Directory dir, Note note) {
  dir.createSync(recursive: true);
  final path = '${dir.path}/${note.id}.json';
  File('$path.tmp')
    ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(note.toJson()), flush: true)
    ..renameSync(path);
}

void delete(Directory dir, String id) {
  final file = File('${dir.path}/$id.json');
  if (file.existsSync()) file.deleteSync();
}
