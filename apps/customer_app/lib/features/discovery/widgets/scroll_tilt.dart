import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:shared_ui/shared_ui.dart';

/// A light 3D effect for a card in a scrolling list: it leans back, shrinks
/// and fades a little as it leaves the top or comes in from the bottom, and
/// lies flat in between. Only the painting changes: the layout and where the
/// card can be tapped stay as they are. Does nothing when animations are off.
class ScrollTilt extends SingleChildRenderObjectWidget {
  const ScrollTilt({required Widget super.child, super.key});

  ScrollPosition? _positionIn(BuildContext context) =>
      AbraMotion.isReduced(context)
      ? null
      : Scrollable.maybeOf(context)?.position;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderScrollTilt(_positionIn(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderScrollTilt).position = _positionIn(context);
}

class _RenderScrollTilt extends RenderProxyBox {
  _RenderScrollTilt(this._position);

  /// The part of the list's height, at each end, where cards lean.
  static const _edge = 0.22;
  static const _lean = 0.35;

  ScrollPosition? _position;

  set position(ScrollPosition? value) {
    if (value == _position) return;
    if (attached) _position?.removeListener(markNeedsPaint);
    _position = value;
    if (attached) _position?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _position?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _position?.removeListener(markNeedsPaint);
    super.detach();
  }

  /// -1 at the very top of the list, 0 across the middle, 1 at the bottom.
  double get _offCentre {
    final position = _position;
    if (position == null || !position.hasViewportDimension) return 0;
    final viewport = RenderAbstractViewport.maybeOf(this);
    if (viewport == null) return 0;
    final centre =
        viewport.getOffsetToReveal(this, 0).offset +
        size.height / 2 -
        position.pixels;
    final at = (centre / position.viewportDimension).clamp(0.0, 1.0);
    if (at < _edge) return -(_edge - at) / _edge;
    if (at > 1 - _edge) return (at - (1 - _edge)) / _edge;
    return 0;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final off = _offCentre;
    if (off == 0 || child == null) {
      super.paint(context, offset);
      return;
    }
    final scale = 1 - 0.08 * off.abs();
    final transform = Matrix4.identity()
      ..translateByDouble(size.width / 2, size.height / 2, 0, 1)
      ..setEntry(3, 2, 0.0012)
      ..rotateX(off * _lean)
      ..scaleByDouble(scale, scale, 1, 1)
      ..translateByDouble(-size.width / 2, -size.height / 2, 0, 1);
    context.pushOpacity(
      offset,
      (255 * (1 - 0.25 * off.abs())).round(),
      (context, offset) =>
          context.pushTransform(true, offset, transform, super.paint),
    );
  }
}
