import 'package:material_ui/material_ui.dart';

import 'theme.dart' as theme;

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
  final double width;
  final double maxHeight;
  final Widget child;
  const MenuBox({super.key, required this.width, this.maxHeight = double.infinity, required this.child});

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
