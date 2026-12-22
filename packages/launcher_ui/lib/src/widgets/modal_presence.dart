// A modal's way out: when [child] becomes null, the last one fades away while
// taking neither touches, semantics nor focus signals. The keys are already
// back to what is underneath: the shell routes them from its state, not from
// what is painted. The way in belongs to [ModalPanel].

import 'package:launcher_ui/src/theme/launcher_motion.dart';
import 'package:launcher_ui/src/widgets/focus_feedback.dart';
import 'package:material_ui/material_ui.dart';

class ModalPresence extends StatefulWidget {
  const ModalPresence({super.key, required this.child});

  /// The modal on screen; null when there is none.
  final Widget? child;

  @override
  State<ModalPresence> createState() => _ModalPresenceState();
}

class _ModalPresenceState extends State<ModalPresence>
    with SingleTickerProviderStateMixin {
  late final AnimationController _opacity = AnimationController(
    vsync: this,
    value: 1,
  );
  Widget? _shown;

  @override
  void initState() {
    super.initState();
    _shown = widget.child;
    _opacity.addStatusListener((status) {
      if (status == AnimationStatus.dismissed && widget.child == null) {
        setState(() => _shown = null);
      }
    });
  }

  @override
  void didUpdateWidget(ModalPresence oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.child;
    if (next != null) {
      _shown = next;
      _opacity
        ..stop()
        ..value = 1;
      return;
    }
    if (oldWidget.child == null) return;
    final motion = context.motion;
    if (!motion.enabled) {
      _shown = null;
      return;
    }
    _opacity
      ..reverseDuration = motion.exit
      ..reverse(from: 1);
  }

  @override
  void dispose() {
    _opacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    if (shown == null) return const SizedBox.shrink();
    final leaving = widget.child == null;
    return IgnorePointer(
      ignoring: leaving,
      child: ExcludeSemantics(
        excluding: leaving,
        child: FocusFeedbackMute(
          muted: leaving,
          child: FadeTransition(opacity: _opacity, child: shown),
        ),
      ),
    );
  }
}
