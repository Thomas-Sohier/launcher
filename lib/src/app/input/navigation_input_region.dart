import 'package:flutter/services.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:material_ui/material_ui.dart';

/// Adapte les événements clavier Flutter vers le contrat de navigation partagé.
///
/// Le package [launcher_input] reste volontairement indépendant de Flutter :
/// cette adaptation appartient à l'application, au même niveau que le
/// routage du shell.
class NavigationInputRegion extends StatelessWidget {
  const NavigationInputRegion({
    super.key,
    required this.onNavigate,
    required this.child,
    this.intercept,
    this.capture,
  });

  final ValueChanged<NavKey> onNavigate;

  /// Sees every key first; true consumes it (a press waking the screen).
  final bool Function(NavKey? key, KeyEvent event)? intercept;

  /// Takes a key as typed text (the virtual keyboard), before it is read as
  /// navigation; true consumes it.
  final bool Function(KeyEvent event)? capture;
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
    LogicalKeyboardKey.keyX: NavKey.x,
    LogicalKeyboardKey.keyY: NavKey.y,
    LogicalKeyboardKey.pageUp: NavKey.l,
    LogicalKeyboardKey.pageDown: NavKey.r,
    LogicalKeyboardKey.minus: NavKey.minus,
    LogicalKeyboardKey.f1: NavKey.quickMenu,
  };

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: (_, event) {
      if (intercept?.call(_bindings[event.logicalKey], event) ?? false) {
        return KeyEventResult.handled;
      }
      if (capture?.call(event) ?? false) return KeyEventResult.handled;
      final keyboard = HardwareKeyboard.instance;
      if (keyboard.isControlPressed ||
          keyboard.isAltPressed ||
          keyboard.isMetaPressed) {
        return KeyEventResult.ignored;
      }

      // Laisser les champs texte gérer leurs propres touches d'édition.
      final focusedContext = FocusManager.instance.primaryFocus?.context;
      if (focusedContext != null &&
          (focusedContext.widget is EditableText ||
              focusedContext.findAncestorWidgetOfExactType<EditableText>() !=
                  null)) {
        return KeyEventResult.ignored;
      }

      final key = _bindings[event.logicalKey];
      if (key == null) return KeyEventResult.ignored;
      if (event is KeyDownEvent ||
          (event is KeyRepeatEvent &&
              const {
                NavKey.up,
                NavKey.down,
                NavKey.left,
                NavKey.right,
              }.contains(key))) {
        onNavigate(key);
      }
      return KeyEventResult.handled;
    },
    child: child,
  );
}
