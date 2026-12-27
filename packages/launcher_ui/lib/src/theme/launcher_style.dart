// The launcher theme resolved at one responsive unit.
//
// Every screen has a unit (1 = the 1080p reference): the screen height for the
// modals and the settings, the usable height for the home, times the interface
// size chosen in Settings. A [LauncherStyleScope] at the root of a screen
// builds one [LauncherStyle] from the theme and that unit; below it a widget
// reads `context.style` and gets finished values — a text style, a decoration,
// a gap, a radius — without ever multiplying by the unit itself.
//
// Where things live:
//   colors      launcher_colors.dart   palette, by role (ThemeExtension)
//   text        launcher_text.dart     named text roles
//   space       launcher_space.dart    shared spacing scale
//   radii       launcher_radii.dart    shared corner radii
//   surfaces    launcher_surfaces.dart panel, card, rows, pills, shadows
//   focus       launcher_focus.dart    the pulsing selection frame
//   motion      launcher_motion.dart   durations and curves (context.motion)
//   settings    settings_style.dart    Settings and Controllers screens
//   modal       modal_style.dart       Guide, Power, Options, quick menu, toast
//   home        home_style.dart        home screen, dock, tiles
//   launch      launch_style.dart      full-screen launch screen
//   controllers controllers_style.dart Controllers screen
//   gameConfig  game_config_style.dart Game configuration
//   connections connections_style.dart Settings › Connections and System
//   keyboard    keyboard_style.dart    virtual keyboard

import 'package:launcher_ui/src/theme/connections_style.dart';
import 'package:launcher_ui/src/theme/controllers_style.dart';
import 'package:launcher_ui/src/theme/game_config_style.dart';
import 'package:launcher_ui/src/theme/home_style.dart';
import 'package:launcher_ui/src/theme/keyboard_style.dart';
import 'package:launcher_ui/src/theme/launch_style.dart';
import 'package:launcher_ui/src/theme/launcher_colors.dart';
import 'package:launcher_ui/src/theme/launcher_focus.dart';
import 'package:launcher_ui/src/theme/launcher_radii.dart';
import 'package:launcher_ui/src/theme/launcher_space.dart';
import 'package:launcher_ui/src/theme/launcher_surfaces.dart';
import 'package:launcher_ui/src/theme/launcher_text.dart';
import 'package:launcher_ui/src/theme/launcher_theme.dart';
import 'package:launcher_ui/src/theme/launcher_ui_scope.dart';
import 'package:launcher_ui/src/theme/modal_style.dart';
import 'package:launcher_ui/src/theme/settings_style.dart';
import 'package:material_ui/material_ui.dart';

@immutable
class LauncherStyle {
  LauncherStyle(this.theme, this.unit);

  /// How far new content travels when it replaces other content.
  double get contentShift => 28 * unit;

  final LauncherTheme theme;

  /// Responsive multiplier of the 1080p reference. Exposed for geometry that
  /// is not a style (a layout computed from it); styles never need it.
  final double unit;

  ThemeData get material => theme.material;
  LauncherColors get colors => theme.colors;

  late final LauncherText text = LauncherText(unit, colors, material.textTheme);
  late final LauncherSpace space = LauncherSpace(unit);
  late final LauncherRadii radii = LauncherRadii(unit);
  late final LauncherSurfaces surfaces = LauncherSurfaces(unit, colors, radii);
  late final LauncherFocusStyle focus = LauncherFocusStyle(unit, colors);
  late final SettingsStyle settings = SettingsStyle(
    unit,
    colors,
    radii,
    surfaces,
  );
  late final GameConfigStyle gameConfig = GameConfigStyle(
    unit,
    colors,
    text,
    surfaces,
    radii,
  );
  late final ConnectionsStyle connections = ConnectionsStyle(
    unit,
    colors,
    text,
    surfaces,
    radii,
  );
  late final ModalStyle modal = ModalStyle(unit, colors, radii, surfaces);
  late final HomeStyle home = HomeStyle(unit, colors, radii, surfaces);
  late final LaunchStyle launch = LaunchStyle(unit, colors);
  late final ControllersStyle controllers = ControllersStyle(
    unit,
    colors,
    radii,
  );
  late final KeyboardStyle keyboard = KeyboardStyle(unit, colors);

  @override
  bool operator ==(Object other) =>
      other is LauncherStyle && other.theme == theme && other.unit == unit;

  @override
  int get hashCode => Object.hash(theme, unit);
}

/// Provides a [LauncherStyle] to the subtree.
///
/// Mount it at the root of each screen. Besides the explicit [unit], the named
/// constructors cover the screens that derive theirs from the viewport:
/// [LauncherStyleScope.modal] (height of the screen) and
/// [LauncherStyleScope.settings] (height of the available area).
class LauncherStyleScope extends StatelessWidget {
  const LauncherStyleScope({super.key, required this.unit, required this.child})
    : _kind = _UnitKind.explicit;

  /// Modals, toasts and the launch screen: screen height, then the interface
  /// size.
  const LauncherStyleScope.modal({super.key, required this.child})
    : unit = 1,
      _kind = _UnitKind.modal;

  /// Settings and Controllers: height of the area they are given, then the
  /// interface size.
  const LauncherStyleScope.settings({super.key, required this.child})
    : unit = 1,
      _kind = _UnitKind.settings;

  final double unit;
  final _UnitKind _kind;
  final Widget child;

  /// The style in force, from the nearest [LauncherStyleScope].
  static LauncherStyle of(BuildContext context) {
    final inherited = context
        .dependOnInheritedWidgetOfExactType<_InheritedLauncherStyle>();
    assert(
      inherited != null,
      'No LauncherStyleScope above ${context.widget.runtimeType}: '
      'mount one at the root of the screen.',
    );
    return inherited!.style;
  }

  @override
  Widget build(BuildContext context) {
    final scope = LauncherUiScope.of(context);
    Widget inherit(double unit) =>
        _InheritedLauncherStyle(style: scope.theme.at(unit), child: child);
    return switch (_kind) {
      _UnitKind.explicit => inherit(unit),
      _UnitKind.modal => inherit(
        screenUnit(MediaQuery.sizeOf(context), scope.uiScale),
      ),
      _UnitKind.settings => LayoutBuilder(
        builder: (context, constraints) =>
            inherit(screenUnit(constraints.biggest, scope.uiScale)),
      ),
    };
  }
}

enum _UnitKind { explicit, modal, settings }

class _InheritedLauncherStyle extends InheritedWidget {
  const _InheritedLauncherStyle({required this.style, required super.child});

  final LauncherStyle style;

  @override
  bool updateShouldNotify(_InheritedLauncherStyle oldWidget) =>
      style != oldWidget.style;
}

extension LauncherStyleContext on BuildContext {
  /// The theme resolved at the current screen's unit.
  LauncherStyle get style => LauncherStyleScope.of(this);
}
