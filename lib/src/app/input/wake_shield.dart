// Touch screen and mouse while the screen is blanked: the gesture that wakes
// it must not reach a tile or a button. Decided at hit-test time, so the whole
// gesture (down, moves, up) misses the interface.

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:switch_launcher/src/features/idle/application/screen_blanker.dart';

class WakeShield extends SingleChildRenderObjectWidget {
  const WakeShield({super.key, required this.blanker, required super.child});

  final ScreenBlanker blanker;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderWakeShield(blanker);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderWakeShield).blanker = blanker;
  }
}

class _RenderWakeShield extends RenderProxyBox {
  _RenderWakeShield(this.blanker);

  ScreenBlanker blanker;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!blanker.swallowing) {
      return super.hitTest(result, position: position);
    }
    result.add(BoxHitTestEntry(this, position));
    return true;
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerDownEvent ||
        event is PointerMoveEvent ||
        event is PointerHoverEvent ||
        event is PointerSignalEvent ||
        event is PointerPanZoomStartEvent) {
      blanker.activity();
    }
  }
}
