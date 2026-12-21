// The toast layer: one pill at the bottom of the screen, above every surface.
//
// It lives in the shell's stack rather than in a route so a message survives a
// page change (a failed save in Settings is still readable on the home). The
// pill wears the severity of the message: accent colour and an info glyph, or
// the danger colour and a broken circle for a refusal.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';

/// Reactive display layer of [toastProvider], with a Switch-like slide in.
class ToastLayer extends ConsumerWidget {
  const ToastLayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final toast = ref.watch(toastProvider);

    // The layer sits above the router, outside any screen: it brings its own
    // scope and the same unit as the other modals.
    return LauncherScopeHost(
      child: LauncherStyleScope.modal(
        child: Builder(
          builder: (context) {
            final modal = context.style.modal;
            return AnimatedSwitcher(
              duration: modal.toastEnter,
              reverseDuration: modal.toastExit,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position:
                      Tween<Offset>(
                        begin: const Offset(0, .25),
                        end: Offset.zero,
                      ).animate(
                        CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOutCubic,
                        ),
                      ),
                  child: child,
                ),
              ),
              child: toast == null
                  ? const SizedBox.shrink()
                  : ToastPill(key: ValueKey(toast), toast: toast),
            );
          },
        ),
      ),
    );
  }
}

/// The pill itself, split out so the headless captures can freeze one.
class ToastPill extends StatelessWidget {
  const ToastPill({super.key, required this.toast});

  final Toast toast;

  static const _icons = <ToastSeverity, IconData>{
    ToastSeverity.info: Icons.info_outline_rounded,
    ToastSeverity.error: Icons.error_outline_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    final tone = toast.isError ? style.colors.danger : style.colors.accent;
    return Padding(
      padding: EdgeInsets.only(bottom: modal.toastBottomMargin),
      child: Center(
        child: DecoratedBox(
          decoration: style.surfaces.toast(tone: tone, error: toast.isError),
          child: Padding(
            padding: modal.toastPadding,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _icons[toast.severity],
                  color: tone,
                  size: modal.toastIconSize,
                ),
                SizedBox(width: modal.toastIconGap),
                Flexible(
                  child: Text(
                    toast.message,
                    textAlign: TextAlign.center,
                    style: style.text.toast,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
