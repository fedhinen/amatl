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

  test('unused images are swept, unless a note could not be read', () {
    final dir = Directory.systemTemp.createTempSync('amatl-test-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final images = imagesDir(dir)..createSync();
    for (final name in ['usada.png', 'suelta.png']) {
      File('${images.path}/$name').writeAsStringSync('x');
    }
    save(dir, Note.create()..blocks.add(Block(2, const Kind.image('usada.png', 1), '', 0)));
    saveBlocs(dir, defaultBlocs);
    final broken = File('${dir.path}/roto.json')..writeAsStringSync('{');
    sweepImages(dir, loadAll(dir));
    expect(images.listSync().length, 2);
    broken.deleteSync();
    sweepImages(dir, loadAll(dir));
    expect(images.listSync().single.path, endsWith('usada.png'));
  });

  test('blocs: default, round trip, damaged file set aside', () {
    final dir = Directory.systemTemp.createTempSync('amatl-test-');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect(loadBlocs(dir), defaultBlocs);

    const blocs = [
      Bloc('b1', 'Casa ñ', [Section('s1', 'Uno', color: 2), Section('s2', 'Dos')], color: 0, closed: true),
    ];
    saveBlocs(dir, blocs);
    expect([for (final b in loadBlocs(dir)) b.toJson()], [for (final b in blocs) b.toJson()]);
    expect((loadBlocs(dir).single.color, loadBlocs(dir).single.closed), (0, true));
    expect(loadAll(dir), isEmpty);

    for (final bad in ['{', '[{"id":"b","name":"B","sections":[]}]']) {
      File('${dir.path}/blocs.json').writeAsStringSync(bad);
      expect(loadBlocs(dir), defaultBlocs);
      expect(File('${dir.path}/blocs.json').existsSync(), false);
      expect(File('${dir.path}/blocs.json.roto').readAsStringSync(), bad);
    }
  });
}
