// Tracks the screen rectangle of the currently focused home tile so
// [LaunchNotice] can fly its cover into [LaunchScreen] as a Hero transition.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

final launchOriginTrackerProvider = Provider<LaunchOriginTracker>(
  (_) => LaunchOriginTracker(),
);

class LaunchOriginTracker {
  final Map<String, BuildContext> _contexts = {};

  void attach(String id, BuildContext context) => _contexts[id] = context;

  void detach(String id, BuildContext context) {
    if (identical(_contexts[id], context)) _contexts.remove(id);
  }

  Rect? rectOf(String id) {
    final context = _contexts[id];
    if (context == null || !context.mounted) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }
}

/// Registers [id]'s screen rectangle with [tracker] while mounted.
class TileOriginAnchor extends StatefulWidget {
  const TileOriginAnchor({
    super.key,
    required this.id,
    required this.tracker,
    required this.child,
  });

  final String id;
  final LaunchOriginTracker tracker;
  final Widget child;

  @override
  State<TileOriginAnchor> createState() => _TileOriginAnchorState();
}

class _TileOriginAnchorState extends State<TileOriginAnchor> {
  @override
  void initState() {
    super.initState();
    widget.tracker.attach(widget.id, context);
  }

  @override
  void didUpdateWidget(TileOriginAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id || oldWidget.tracker != widget.tracker) {
      oldWidget.tracker.detach(oldWidget.id, context);
      widget.tracker.attach(widget.id, context);
    }
  }

  @override
  void dispose() {
    widget.tracker.detach(widget.id, context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
