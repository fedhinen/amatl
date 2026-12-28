import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart' as theme;

/// Fingers and an on-screen keyboard: nothing to hover with, nor keys to press.
bool get isTouch => defaultTargetPlatform == TargetPlatform.android;

/// Rebuilds its child with whether the pointer is over it.
class Hover extends StatefulWidget {
  final MouseCursor cursor;
  final Widget Function(bool hovered) builder;
  const Hover({super.key, this.cursor = MouseCursor.defer, required this.builder});

  @override
  State<Hover> createState() => _HoverState();
}

class _HoverState extends State<Hover> {
  bool _on = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: widget.cursor,
        onEnter: (_) => setState(() => _on = true),
        onExit: (_) => setState(() => _on = false),
        child: widget.builder(_on),
      );
}

/// A clickable rounded box that takes a background on hover.
class Tap extends StatelessWidget {
  final String? label;
  final double? width, height;
  final EdgeInsets padding;
  final double radius;
  final Color? color;
  final Color hoverColor;
  final Alignment? alignment;
  final VoidCallback onTap;
  final Widget child;
  const Tap({
    super.key,
    this.label,
    this.width,
    this.height,
    this.padding = EdgeInsets.zero,
    this.radius = 6,
    this.color,
    this.hoverColor = theme.hover,
    this.alignment,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: Hover(
          cursor: SystemMouseCursors.click,
          builder: (hovered) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(
              width: width,
              height: height,
              padding: padding,
              alignment: alignment,
              decoration: BoxDecoration(color: hovered ? hoverColor : color, borderRadius: BorderRadius.circular(radius)),
              child: child,
            ),
          ),
        ),
      );
}

/// Zero-size anchor that floats [child] in the overlay from its position, kept inside the window.
class Popup extends StatefulWidget {
  final Widget child;
  const Popup({super.key, required this.child});

  @override
  State<Popup> createState() => _PopupState();
}

class _PopupState extends State<Popup> {
  final _controller = OverlayPortalController()..show();

  @override
  Widget build(BuildContext context) => OverlayPortal.overlayChildLayoutBuilder(
        controller: _controller,
        overlayChildBuilder: (_, info) => CustomSingleChildLayout(
          delegate: _Snap(MatrixUtils.transformPoint(info.childPaintTransform, Offset.zero)),
          child: widget.child,
        ),
        child: const SizedBox.shrink(),
      );
}

class _Snap extends SingleChildLayoutDelegate {
  final Offset anchor;
  _Snap(this.anchor);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
        anchor.dx.clamp(0, (size.width - child.width).clamp(0, double.infinity)),
        anchor.dy.clamp(0, (size.height - child.height).clamp(0, double.infinity)),
      );

  @override
  bool shouldRelayout(_Snap old) => old.anchor != anchor;
}

/// Floating menu surface.
class MenuBox extends StatelessWidget {

  /// That of the child if not given.
  final double? width;
  final double maxHeight;
  final Widget child;
  const MenuBox({super.key, this.width, this.maxHeight = double.infinity, required this.child});

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        constraints: BoxConstraints(maxHeight: maxHeight),
        margin: const EdgeInsets.only(top: 4),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: theme.surface,
          border: Border.all(color: theme.border),
          borderRadius: BorderRadius.circular(10),
          boxShadow: theme.shadowLg,
        ),
        child: Material(type: MaterialType.transparency, child: child),
      );
}

/// Edits a name in place. Enter or losing the focus gives [onDone] the text; Esc gives it null.
class RenameField extends StatefulWidget {
  final String name;
  final void Function(String? name) onDone;
  const RenameField({super.key, required this.name, required this.onDone});

  @override
  State<RenameField> createState() => _RenameFieldState();
}

class _RenameFieldState extends State<RenameField> {
  late final _text = TextEditingController(text: widget.name)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.name.length);
  final _focus = FocusNode();
  bool _done = false;

  @override
  void initState() {
    super.initState();
    // Not autofocus: that never takes the focus from the editor.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      _focus.addListener(() {
        if (!_focus.hasFocus) _finish(_text.text);
      });
    });
  }

  @override
  void dispose() {
    _done = true;
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _finish(String? name) {
    if (_done) return;
    _done = true;
    widget.onDone(name);
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => _finish(null)},
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: theme.surface,
            border: Border.all(color: theme.accent),
            borderRadius: BorderRadius.circular(7),
          ),
          child: TextField(
            controller: _text,
            focusNode: _focus,
            style: theme.text(13),
            cursorWidth: 1.5,
            decoration: const InputDecoration.collapsed(hintText: 'Nombre'),
            onSubmitted: _finish,
          ),
        ),
      );
}

/// What follows the pointer while something is dragged.
Widget dragGhost(String label) => Opacity(
      opacity: 0.9,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 320),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: theme.surface,
          border: Border.all(color: theme.border),
          borderRadius: BorderRadius.circular(6),
          boxShadow: theme.shadowLg,
        ),
        child: DefaultTextStyle(style: theme.text(13), child: Text(label)),
      ),
    );

/// The initial of [name] on its tag color.
class Emblem extends StatelessWidget {
  final String name;
  final int color;

  /// Adds a white edge: a blue emblem would vanish on the selected row.
  final bool selected;
  const Emblem({super.key, required this.name, required this.color, this.selected = false});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: 16,
          height: 16,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: theme.tags[color].$2,
            border: selected ? Border.all(color: theme.surface) : null,
            borderRadius: BorderRadius.circular(16 * 0.28),
          ),
          child: Text(
            name.trim().characters.take(1).toString().toUpperCase(),
            style: theme.text(9, line: 11, weight: FontWeight.w600, color: theme.surface),
          ),
        ),
      );
}

/// What dropping something on a row does: put it before the row, or inside it.
typedef Drop = ({bool inside, VoidCallback run});

/// A row that can be dragged onto others by its [id]; without one it only takes drops.
class DragRow extends StatefulWidget {
  final String? id;
  final String label;
  final VoidCallback? onTap;

  /// The drop for the row being dragged, over the upper or `lower` half of this one; null if not allowed.
  final Drop? Function(String dragged, bool lower) dropFor;
  final Widget child;
  const DragRow({super.key, this.id, this.label = '', this.onTap, required this.dropFor, required this.child});

  @override
  State<DragRow> createState() => _DragRowState();
}

class _DragRowState extends State<DragRow> {
  Drop? _drop;

  Drop? _find(DragTargetDetails<String> d) {
    if (d.data == widget.id) return null;
    final box = context.findRenderObject()! as RenderBox;
    return widget.dropFor(d.data, box.globalToLocal(d.offset).dy > box.size.height / 2);
  }

  void _accept(DragTargetDetails<String> d) {
    final drop = _find(d);
    setState(() => _drop = null);
    // A mouse drag starts after 1 px: dropped on itself, it was a click with a shaky hand.
    d.data == widget.id ? widget.onTap?.call() : drop?.run();
  }

  @override
  Widget build(BuildContext context) => DragTarget<String>(
        onMove: (d) => setState(() => _drop = _find(d)),
        onLeave: (_) => setState(() => _drop = null),
        onAcceptWithDetails: _accept,
        builder: (_, _, _) => Stack(fit: StackFit.passthrough, children: [
          if (widget.id case final id? when isTouch)
            // A plain drag must scroll the list.
            LongPressDraggable<String>(
              data: id,
              dragAnchorStrategy: pointerDragAnchorStrategy,
              feedback: dragGhost(widget.label),
              child: widget.child,
            )
          else if (widget.id case final id?)
            Draggable<String>(
              data: id,
              dragAnchorStrategy: pointerDragAnchorStrategy,
              feedback: dragGhost(widget.label),
              child: widget.child,
            )
          else
            widget.child,
          if (_drop case final drop?)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: drop.inside ? null : 2,
              bottom: drop.inside ? 0 : null,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: drop.inside ? theme.accentSelection.withValues(alpha: 0.6) : theme.accent,
                    borderRadius: BorderRadius.circular(drop.inside ? 7 : 0),
                  ),
                ),
              ),
            ),
        ]),
      );
}

/// Search box. Enter calls [onEnter] and Esc [onEscape]; [hint] is its shortcut.
class SearchField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focus;
  final String placeholder, hint;
  final VoidCallback onChanged, onEnter, onEscape;
  const SearchField({
    super.key,
    required this.controller,
    required this.focus,
    required this.placeholder,
    required this.hint,
    required this.onChanged,
    required this.onEnter,
    required this.onEscape,
  });

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): onEscape},
        child: ListenableBuilder(
          listenable: focus,
          builder: (_, child) => Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: theme.surface,
              border: Border.all(color: focus.hasFocus ? theme.accent : theme.border),
              borderRadius: BorderRadius.circular(7),
            ),
            child: child,
          ),
          child: Row(spacing: 6, children: [
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focus,
                style: theme.text(13),
                cursorWidth: 1.5,
                decoration: InputDecoration.collapsed(
                  hintText: placeholder,
                  hintStyle: theme.text(13, color: theme.tertiary),
                ),
                onChanged: (_) => onChanged(),
                // Not onSubmitted: that drops the focus even when there is nothing to open.
                onEditingComplete: onEnter,
              ),
            ),
            ExcludeSemantics(child: Text(hint, style: theme.text(11, color: theme.tertiary))),
          ]),
        ),
      );
}
