import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'model.dart';
import 'storage.dart' show imagesDir;
import 'theme.dart' as theme;
import 'widgets.dart';

/// What each system does itself: turning PDFs into images and, on macOS, pasting and dropping files.
const filesChannel = MethodChannel('amatl/files');

/// Pixels across of a PDF page, and the most an image is decoded to.
const _pixels = 2000;

/// Asks for images and PDFs. Empty if canceled.
Future<List<String>> chooseFiles() async => [
      for (final f in await openFiles(acceptedTypeGroups: const [
        XTypeGroup(
          label: 'Imágenes y PDF',
          mimeTypes: ['image/*', 'application/pdf'],
          uniformTypeIdentifiers: ['public.image', 'com.adobe.pdf'],
        ),
      ]))
        f.path,
    ];

/// The files or image on the clipboard; empty if it holds text, which goes first.
Future<List<String>> pastedFiles() async =>
    isTouch ? const [] : await filesChannel.invokeListMethod<String>('paste') ?? const [];

/// Copies an image, or each page of a PDF as one, next to the notes. Throws a [FormatException] to show.
Future<List<Kind>> importFile(Directory dir, String path) async {
  final file = path.split('/').last;
  final name = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  try {
    final to = await imagesDir(dir).create(recursive: true);
    // By content: on Android the name may come without its extension.
    final head = [await for (final part in File(path).openRead(0, 1024)) ...part];
    if (latin1.decode(head).contains('%PDF-')) {
      final pages = await filesChannel
          .invokeListMethod<Map<Object?, Object?>>('pdf', {'path': path, 'dir': to.path, 'name': name, 'width': _pixels});
      return [for (final p in pages!) Kind.image(p['file']! as String, p['ratio']! as double)];
    }
    final bytes = await File(path).readAsBytes();
    final image = await decodeImageFromList(bytes);
    final ratio = image.width / image.height;
    image.dispose();
    final copy = '$name${RegExp(r'\.\w+$').stringMatch(file) ?? ''}';
    await File('${to.path}/$copy').writeAsBytes(bytes, flush: true);
    return [Kind.image(copy, ratio)];
  } on PlatformException catch (e) {
    throw FormatException('No se pudo importar «$file»: ${e.message}');
  } on FileSystemException catch (e) {
    throw FormatException('No se pudo importar «$file»: $e');
  } on Exception {
    throw FormatException('No se pudo importar «$file»: no es una imagen ni un PDF que se pueda leer');
  }
}

/// An image of the page, loaded only near the visible part: the canvas builds all its blocks, and a
/// long PDF would not fit in memory.
class PageImage extends StatefulWidget {
  final File file;
  final double ratio;
  final ScrollController scroll;
  const PageImage({super.key, required this.file, required this.ratio, required this.scroll});

  @override
  State<PageImage> createState() => _PageImageState();
}

class _PageImageState extends State<PageImage> {
  bool _near = false;

  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(_checkSoon);
  }

  @override
  void dispose() {
    widget.scroll.removeListener(_checkSoon);
    super.dispose();
  }

  /// Its place is known only after the layout.
  void _checkSoon() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final box = context.findRenderObject()! as RenderBox;
        final top = box.localToGlobal(Offset.zero).dy;
        final screen = MediaQuery.sizeOf(context).height;
        final near = top < screen * 2 && top + box.size.height > -screen;
        if (near != _near) setState(() => _near = near);
      });

  @override
  Widget build(BuildContext context) {
    MediaQuery.sizeOf(context);
    _checkSoon();
    return AspectRatio(
      aspectRatio: widget.ratio,
      child: Container(
        color: theme.tileNeutral,
        foregroundDecoration: BoxDecoration(border: Border.all(color: theme.hairline)),
        child: !_near
            ? null
            : Image.file(
                widget.file,
                cacheWidth: _pixels,
                fit: BoxFit.fill,
                semanticLabel: 'Imagen',
                errorBuilder: (_, _, _) => Center(
                  child: Text('No se encontró la imagen', style: theme.text(12, color: theme.secondary)),
                ),
              ),
      ),
    );
  }
}
