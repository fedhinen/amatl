import 'dart:convert';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:material_ui/material_ui.dart';

import 'images.dart' show pastedFiles;
import 'model.dart';
import 'theme.dart' as theme;
import 'widgets.dart';

/// Keys the editor handles; up/down are sent only on the first/last visual line.
enum FieldKey { enter, backspaceAtStart, up, down, tab, shiftTab, escape }

/// Text controller where each `[[#id]]` of the note ("raw" text) is one private-use character drawn
/// as the linked note's title, so arrows jump over it and ⌫ deletes it whole.
class LinkController extends TextEditingController {
  /// Titles by note id, and what ⌘+click on a link does.
  Map<String, String> titles = const {};
  void Function(String id)? onOpen;

  // Assigned per field, skipping characters the text already has, so real private-use text survives.
  // shortcut: typing the very character a link uses would add that link; none is on a keyboard.
  final _idOf = <String, String>{};

  String _decode(String s) =>
      _idOf.isEmpty ? s : s.splitMapJoin(RegExp('[\uE000-\uF8FF]'), onMatch: (m) => _idOf.containsKey(m[0]) ? '[[#${_idOf[m[0]]}]]' : m[0]!);

  /// The note's text for this field.
  String get raw => _decode(text);

  /// Cursor position within [raw].
  int get rawCursor => selection.isValid ? _decode(text.substring(0, selection.extentOffset)).length : 0;

  String get rawSelection => _decode(selection.textInside(text));

  /// Replace the text and put the cursor at raw offset [cursor] (after the link when inside one).
  void setRaw(String raw, int cursor) {
    _idOf.clear();
    final chars = <String, String>{};
    var next = 0xE000;
    var pos = cursor.clamp(0, raw.length);
    if (pos > 0 && pos < raw.length && _isLow(raw.codeUnitAt(pos)) && !_isLow(raw.codeUnitAt(pos - 1))) pos--;
    final rawPos = pos;
    final shown = raw.replaceAllMapped(linkToken, (m) {
      final c = chars.putIfAbsent(m[1]!, () {
        while (raw.contains(String.fromCharCode(next))) {
          next++;
        }
        return String.fromCharCode(next++);
      });
      _idOf[c] = m[1]!;
      if (rawPos > m.start) pos -= (rawPos < m.end ? rawPos : m.end) - m.start - 1;
      return c;
    });
    value = TextEditingValue(text: shown, selection: TextSelection.collapsed(offset: pos));
  }

  static bool _isLow(int unit) => unit & 0xFC00 == 0xDC00;

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    if (!text.split('').any(_idOf.containsKey)) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }
    return _linked(text, style, withComposing && value.isComposingRangeValid ? value.composing : TextRange.empty);
  }

  /// `text`, all or part of the field's, with its links drawn.
  TextSpan _linked(String text, TextStyle? style, [TextRange composing = TextRange.empty]) {
    final links = [for (var i = 0; i < text.length; i++) if (_idOf.containsKey(text[i])) i];
    final captions = [
      for (final i in links)
        if (linkCaption.matchAsPrefix(text, i + 1) case final m?) TextRange(start: m.end - m[1]!.length, end: m.end),
    ];
    // Cut the text wherever a link, a caption or the IME composition starts or ends.
    final cuts = {
      0,
      text.length,
      for (final i in links) ...[i, i + 1],
      for (final c in captions) ...[c.start, c.end],
      if (composing.isValid) ...[composing.start, composing.end],
    }.toList()
      ..sort();
    return TextSpan(style: style, children: [
      for (var n = 0; n + 1 < cuts.length; n++)
        if (_idOf[text.substring(cuts[n], cuts[n + 1])] case final id?)
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: _LinkLabel(title: titles[id], style: style ?? const TextStyle(), onOpen: () => onOpen?.call(id)),
          )
        else
          TextSpan(
            text: text.substring(cuts[n], cuts[n + 1]),
            style: TextStyle(
              color: captions.any((c) => c.start <= cuts[n] && cuts[n + 1] <= c.end) ? theme.secondary : null,
              decoration: composing.isValid && composing.start <= cuts[n] && cuts[n + 1] <= composing.end
                  ? TextDecoration.underline
                  : null,
            ),
          ),
    ]);
  }
}

class _LinkLabel extends StatefulWidget {
  /// Null when the note no longer exists.
  final String? title;
  final TextStyle style;
  final VoidCallback onOpen;
  const _LinkLabel({required this.title, required this.style, required this.onOpen});

  @override
  State<_LinkLabel> createState() => _LinkLabelState();
}

class _LinkLabelState extends State<_LinkLabel> {
  bool _meta = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
        // Pointing hand while ⌘ is held; updated as the pointer moves.
        cursor: _meta ? SystemMouseCursors.click : MouseCursor.defer,
        onHover: (_) {
          final meta = HardwareKeyboard.instance.isMetaPressed;
          if (meta != _meta) setState(() => _meta = meta);
        },
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) {
            if (HardwareKeyboard.instance.isMetaPressed) widget.onOpen();
          },
          child: Text(
            widget.title ?? 'Página eliminada',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: widget.style.copyWith(
              color: widget.title == null ? theme.tertiary : theme.accent,
              backgroundColor: theme.accentSoft,
              decoration: TextDecoration.none,
              // Shorter than the line, so it doesn't stretch it.
              height: 1.2,
            ),
          ),
        ),
      );
}

/// Whether a field shows formulas while it isn't being edited: none, those between `$`, or all its text as one.
enum FieldMath { none, inline, block }

/// A formula, shrunk to fit the width; its code in red when it isn't valid.
Widget _formula(String tex, TextStyle style, {required bool block}) {
  final code = block ? tex : '\$$tex\$';
  final error = Text(code, style: style.copyWith(color: theme.danger));
  final math = Math.tex(
    tex,
    mathStyle: block ? MathStyle.display : MathStyle.text,
    // Never bold: the package would draw variables upright, which in math means something else.
    textStyle: style.copyWith(fontSize: block ? 18 : null, fontWeight: FontWeight.w400),
    // Text already scales the widgets inside it.
    textScaleFactor: block ? null : 1,
    onErrorFallback: (_) => error,
  );
  if (math.parseError != null) return error;
  return Semantics(label: code, excludeSemantics: true, child: FittedBox(fit: BoxFit.scaleDown, child: math));
}

/// What outlives rebuilds and moves of one [BlockField].
class FieldState {
  final controller = LinkController();
  final focus = FocusNode();

  /// Keeps the text field (and its keyboard connection) alive when its block changes kind or place.
  final key = GlobalKey();

  FieldState(String raw) {
    controller.setRaw(raw, 0);
  }

  void dispose() {
    controller.dispose();
    focus.dispose();
  }
}

/// Wrapping text field for a title, a block's text or a table cell.
class BlockField extends StatelessWidget {
  final FieldState field;
  final TextStyle style;
  final String? placeholder;

  /// Show the placeholder even when unfocused (titles, headings).
  final bool alwaysPlaceholder;
  final FieldMath math;
  final VoidCallback onChanged;
  final void Function(FieldKey key) onKey;

  /// Pasted text split into lines (the selection is already deleted).
  final void Function(List<String> lines) onPaste;

  /// Paths of the images and PDFs pasted.
  final void Function(List<String> paths) onFiles;

  BlockField({
    required this.field,
    required this.style,
    this.placeholder,
    this.alwaysPlaceholder = false,
    this.math = FieldMath.none,
    required this.onChanged,
    required this.onKey,
    required this.onPaste,
    required this.onFiles,
  }) : super(key: field.key);

  LinkController get _c => field.controller;

  void _edited() {
    // A token typed or left by an edit turns into a link right away.
    if (linkToken.hasMatch(_c.text)) _c.setRaw(_c.raw, _c.rawCursor);
    onChanged();
  }

  void _deleteSelection() {
    if (_c.selection.isCollapsed) return;
    _c.value = _c.value.replaced(_c.selection, '');
    _edited();
  }

  void _copy(CopySelectionTextIntent intent) {
    if (!_c.selection.isValid || _c.selection.isCollapsed) return;
    Clipboard.setData(ClipboardData(text: _c.rawSelection));
    if (intent.collapseSelection) _deleteSelection();
  }

  Future<void> _paste() async {
    final files = await pastedFiles();
    if (files.isNotEmpty) return onFiles(files);
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text == null || field.key.currentContext == null) return;
    // Always via the editor, so even a single pasted markdown line can become a block.
    _deleteSelection();
    onPaste(const LineSplitter().convert(text));
  }

  /// Whether the cursor is on the first (or last) visual line.
  bool _atEdge({required bool top}) {
    final render = field.focus.context?.findAncestorStateOfType<EditableTextState>()?.renderEditable;
    if (render == null) return true;
    double y(int offset) => render.getLocalRectForCaret(TextPosition(offset: offset)).center.dy;
    final edge = render.getLocalRectForCaret(TextPosition(offset: top ? 0 : _c.text.length)).center.dy;
    final cursor = _c.selection.isValid ? render.getLocalRectForCaret(_c.selection.extent).center.dy : y(0);
    return (cursor - edge).abs() < render.preferredLineHeight / 2;
  }

  KeyEventResult _onKeyEvent(FocusNode _, KeyEvent event) {
    // While an IME composes, every key is its own.
    if (event is KeyUpEvent || (_c.value.isComposingRangeValid && !_c.value.composing.isCollapsed)) {
      return KeyEventResult.ignored;
    }
    final kb = HardwareKeyboard.instance;
    final shift = kb.isShiftPressed;
    final otherMods = kb.isMetaPressed || kb.isControlPressed || kb.isAltPressed;
    final sel = _c.selection;
    final key = switch (event.logicalKey) {
      LogicalKeyboardKey.backspace when sel.isCollapsed && sel.extentOffset <= 0 => FieldKey.backspaceAtStart,
      _ when otherMods => null,
      LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter => FieldKey.enter,
      LogicalKeyboardKey.tab => shift ? FieldKey.shiftTab : FieldKey.tab,
      LogicalKeyboardKey.escape => FieldKey.escape,
      LogicalKeyboardKey.arrowUp when !shift && _atEdge(top: true) => FieldKey.up,
      LogicalKeyboardKey.arrowDown when !shift && _atEdge(top: false) => FieldKey.down,
      _ => null,
    };
    if (key == null) return KeyEventResult.ignored;
    onKey(key);
    return KeyEventResult.handled;
  }

  void _edit(int offset) {
    _c.selection = TextSelection.collapsed(offset: offset);
    field.focus.requestFocus();
  }

  /// The text with its formulas drawn, or null if it has none. A click edits the code at that point.
  Widget? _preview() {
    final text = _c.text;
    if (math == FieldMath.block && text.trim().isNotEmpty) {
      return MouseRegion(
        cursor: SystemMouseCursors.text,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _edit(text.length),
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: _formula(text, style, block: true)),
        ),
      );
    }
    final formulas = math == FieldMath.inline ? inlineMath.allMatches(text).toList() : const <RegExpMatch>[];
    if (formulas.isEmpty) return null;
    final spans = <InlineSpan>[];
    var from = 0;
    for (final m in formulas) {
      spans
        ..add(_c._linked(text.substring(from, m.start), style))
        ..add(WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _edit(m.end - 1),
            child: _formula(m[1]!, style, block: false),
          ),
        ));
      from = m.end;
    }
    spans.add(_c._linked(text.substring(from), style));
    final paragraph = GlobalKey();
    return MouseRegion(
      cursor: SystemMouseCursors.text,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          final render = paragraph.currentContext!.findRenderObject()! as RenderParagraph;
          var offset = render.getPositionForOffset(render.globalToLocal(d.globalPosition)).offset;
          // Each formula is one character there.
          for (final m in formulas) {
            if (offset > m.start) offset += m.end - m.start - 1;
          }
          _edit(offset);
        },
        child: Text.rich(TextSpan(children: spans), key: paragraph, style: style),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    field.focus.onKeyEvent = _onKeyEvent;
    return Actions(
      actions: {
        CopySelectionTextIntent: CallbackAction<CopySelectionTextIntent>(onInvoke: (i) {
          _copy(i);
          return null;
        }),
        PasteTextIntent: CallbackAction<PasteTextIntent>(onInvoke: (_) {
          _paste();
          return null;
        }),
      },
      child: ListenableBuilder(
        listenable: field.focus,
        builder: (context, _) {
          final preview = field.focus.hasFocus ? null : _preview();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // Hidden, not removed: it has to stay there to take the focus.
            Offstage(
              offstage: preview != null,
              child: TextField(
                controller: _c,
                focusNode: field.focus,
                style: style,
                // The style's height already fixes the line; a strut would push the text below its center.
                strutStyle: StrutStyle.disabled,
                maxLines: null,
                // An on-screen Enter comes as an action, not as a key; a multiline keyboard would type a line break.
                keyboardType: isTouch ? TextInputType.text : TextInputType.multiline,
                textInputAction: isTouch ? TextInputAction.next : null,
                onEditingComplete: isTouch ? () => onKey(FieldKey.enter) : null,
                // The stylus draws.
                stylusHandwritingEnabled: false,
                // Enter splits blocks before it gets here; a line break from dictation becomes a space.
                inputFormatters: [FilteringTextInputFormatter.deny('\n', replacementString: ' ')],
                autocorrect: false,
                // "---" and quotes stay as typed.
                smartDashesType: SmartDashesType.disabled,
                smartQuotesType: SmartQuotesType.disabled,
                cursorWidth: 1.5,
                cursorColor: theme.accent,
                // The default menu would copy the private link characters.
                contextMenuBuilder: null,
                // Clicking elsewhere keeps the cursor where it was.
                onTapOutside: (_) {},
                onChanged: (_) => _edited(),
                decoration: InputDecoration.collapsed(
                  // Null, not '': an empty hint has a taller line and pushes the text down.
                  hintText: alwaysPlaceholder || field.focus.hasFocus ? placeholder : null,
                  hintStyle: style.copyWith(color: theme.tertiary.withValues(alpha: 0.6), decoration: TextDecoration.none),
                ),
              ),
            ),
            ?preview,
          ]);
        },
      ),
    );
  }
}
