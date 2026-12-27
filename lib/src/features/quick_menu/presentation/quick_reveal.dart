// Scroll-into-view of the highlighted row or tile of the quick menu.

import 'package:material_ui/material_ui.dart';

/// Keeps the highlighted widget inside the scrolling body (large interface
/// only): when it becomes [active], or when [layout] moves it while it is.
class QuickReveal extends StatefulWidget {
  const QuickReveal({
    super.key,
    required this.active,
    required this.layout,
    this.first = false,
    required this.child,
  });

  final bool active;

  /// Compared by value.
  final Object layout;

  /// First line of the tab: brings its header back with it.
  final bool first;
  final Widget child;

  @override
  State<QuickReveal> createState() => _QuickRevealState();
}

class _QuickRevealState extends State<QuickReveal> {
  @override
  void initState() {
    super.initState();
    if (widget.active) _reveal();
  }

  @override
  void didUpdateWidget(QuickReveal old) {
    super.didUpdateWidget(old);
    if (widget.active && (!old.active || old.layout != widget.layout)) {
      _reveal();
    }
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.first) {
        final position = Scrollable.maybeOf(context)?.position;
        position?.jumpTo(position.minScrollExtent);
        return;
      }
      for (final policy in const [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        Scrollable.ensureVisible(context, alignmentPolicy: policy);
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
