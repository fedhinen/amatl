import 'dart:io';

import 'package:amatl/model.dart';
import 'package:amatl/storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('save, load, delete', () {
    final dir = Directory.systemTemp.createTempSync('amatl-test-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final a = Note.create()
      ..id = 'a'
      ..updatedAt = 1
      ..title = 'Primera ñ';
    final b = Note.create()
      ..id = 'b'
      ..updatedAt = 2;
    save(dir, a);
    save(dir, b);
    final broken = File('${dir.path}/roto.json')..writeAsStringSync('{');

    final loaded = loadAll(dir);
    expect(loaded.length, 2);
    expect(loaded[0].sameAs(b) && loaded[1].sameAs(a), true);

    delete(dir, 'a');
    delete(dir, 'a');
    expect(loadAll(dir).single.id, 'b');
    expect(broken.existsSync(), true);
    expect(loadAll(Directory('${dir.path}/nada')), isEmpty);
  });
}
