import 'package:launcher_input/launcher_input.dart';

/// Résultat de la traduction d'une action `ui_*` d'InputPlumber.
sealed class InputPlumberTranslation {
  const InputPlumberTranslation();
}

class NavTranslation extends InputPlumberTranslation {
  const NavTranslation(this.key);
  final NavKey key;
}

/// Bouton Legion gauche (`ui_guide`) : ouvre le Guide, pas une navigation.
class GuideTranslation extends InputPlumberTranslation {
  const GuideTranslation();
}

/// Action `ui_*` d'InputPlumber → touche de navigation. Table vérifiée dans
/// `src/input/event/dbus.rs` d'InputPlumber (`North` / `BTN_X` → `ui_context`,
/// `West` / `BTN_Y` → `ui_action`). Action inconnue ou `none` : null.
InputPlumberTranslation? translateInputPlumberAction(String action) {
  switch (action) {
    case 'ui_up':
      return const NavTranslation(NavKey.up);
    case 'ui_down':
      return const NavTranslation(NavKey.down);
    case 'ui_left':
      return const NavTranslation(NavKey.left);
    case 'ui_right':
      return const NavTranslation(NavKey.right);
    case 'ui_accept':
      return const NavTranslation(NavKey.a);
    case 'ui_back':
      return const NavTranslation(NavKey.b);
    case 'ui_context':
      return const NavTranslation(NavKey.x);
    case 'ui_action':
      return const NavTranslation(NavKey.y);
    case 'ui_l1':
      return const NavTranslation(NavKey.l);
    case 'ui_r1':
      return const NavTranslation(NavKey.r);
    case 'ui_option':
      return const NavTranslation(NavKey.plus);
    case 'ui_select':
      return const NavTranslation(NavKey.minus);
    case 'ui_quick':
      return const NavTranslation(NavKey.quickMenu);
    case 'ui_volume_up':
      return const NavTranslation(NavKey.volumeUp);
    case 'ui_volume_down':
      return const NavTranslation(NavKey.volumeDown);
    case 'ui_screenshot':
      return const NavTranslation(NavKey.screenshot);
    case 'ui_guide':
      return const GuideTranslation();
  }
  return null;
}
