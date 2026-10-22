// The toast layer: one pill at the bottom of the screen, above every surface.
//
// It lives in the shell's stack rather than in a route so a message survives a
// page change (a failed save in Settings is still readable on the home). The
// pill wears the severity of the message: accent colour and an info glyph, or
// the danger colour and a broken circle for a refusal.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

/// Reactive display layer of [toastProvider], with a Switch-like slide in.
class ToastLayer extends ConsumerWidget {
  const ToastLayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final toast = ref.watch(toastProvider);
    final theme = ref.watch(themeProvider);
    // Same unit as the overlays: screen height, then the interface size.
    final unit =
        theme.overlay.scaleFor(MediaQuery.sizeOf(context).height) *
        ref.watch(settingsProvider.select((s) => s.uiScale));

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      reverseDuration: const Duration(milliseconds: 150),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, .25), end: Offset.zero)
              .animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
              ),
          child: child,
        ),
      ),
      child: toast == null
          ? const SizedBox.shrink()
          : ToastPill(
              key: ValueKey(toast),
              toast: toast,
              theme: theme,
              unit: unit,
            ),
    );
  }
}

/// The pill itself, split out so the headless captures can freeze one.
class ToastPill extends StatelessWidget {
  const ToastPill({
    super.key,
    required this.toast,
    required this.theme,
    required this.unit,
  });

  final Toast toast;
  final LauncherTheme theme;
  final double unit;

  static const _icons = <ToastSeverity, IconData>{
    ToastSeverity.info: Icons.info_outline_rounded,
    ToastSeverity.error: Icons.error_outline_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final colour = toast.isError ? theme.danger : theme.accent;
    return Padding(
      padding: EdgeInsets.only(bottom: 28 * unit),
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xF23A3A3A), // Noir Switch opaque à 92%
            borderRadius: BorderRadius.circular(14 * unit),
            border: Border.all(
              color: colour.withValues(alpha: toast.isError ? .85 : .5),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .4),
                blurRadius: 16 * unit,
                offset: Offset(0, 4 * unit),
              ),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 26 * unit,
              vertical: 14 * unit,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(_icons[toast.severity], color: colour, size: 26 * unit),
                SizedBox(width: 14 * unit),
                Flexible(
                  child: Text(
                    toast.message,
                    textAlign: TextAlign.center,
                    style: theme
                        .scaledTextStyle(
                          theme.material.textTheme.bodyLarge,
                          unit,
                          theme.onSurface,
                          weight: FontWeight.w700,
                        )
                        .copyWith(
                          fontFamily: LauncherTheme.fontFamily,
                          // Empêche les soulignés jaunes sans Scaffold
                          decoration: TextDecoration.none,
                        ),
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
