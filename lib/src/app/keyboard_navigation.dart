import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/providers/shell_controller.dart';

/// Foreground keyboard adapter. Hardware input services remain platform-free.
class KeyboardNavigation extends ConsumerWidget {
  const KeyboardNavigation({super.key, required this.child});
  final Widget child;

  static final _bindings = <LogicalKeyboardKey, NavKey>{
    LogicalKeyboardKey.arrowUp: NavKey.up,
    LogicalKeyboardKey.arrowDown: NavKey.down,
    LogicalKeyboardKey.arrowLeft: NavKey.left,
    LogicalKeyboardKey.arrowRight: NavKey.right,
    LogicalKeyboardKey.enter: NavKey.a,
    LogicalKeyboardKey.numpadEnter: NavKey.a,
    LogicalKeyboardKey.space: NavKey.a,
    LogicalKeyboardKey.escape: NavKey.b,
    LogicalKeyboardKey.backspace: NavKey.b,
    LogicalKeyboardKey.pageUp: NavKey.l,
    LogicalKeyboardKey.pageDown: NavKey.r,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) => Focus(
        autofocus: true,
        onKeyEvent: (node, event) {
          final keyboard = HardwareKeyboard.instance;
          if (keyboard.isControlPressed ||
              keyboard.isAltPressed ||
              keyboard.isMetaPressed) {
            return KeyEventResult.ignored;
          }
          // Let future text inputs own their editing keys.
          final focusedContext = FocusManager.instance.primaryFocus?.context;
          if (focusedContext != null &&
              (focusedContext.widget is EditableText ||
                  focusedContext
                          .findAncestorWidgetOfExactType<EditableText>() !=
                      null)) {
            return KeyEventResult.ignored;
          }
          final key = _bindings[event.logicalKey];
          if (key == null) return KeyEventResult.ignored;
          if (event is KeyDownEvent ||
              (event is KeyRepeatEvent &&
                  const {NavKey.up, NavKey.down, NavKey.left, NavKey.right}
                      .contains(key))) {
            ref.read(shellControllerProvider.notifier).navigate(key);
          }
          return KeyEventResult.handled;
        },
        child: child,
      );
}
