// Layer 5 — Settings page (§5.5, §7), Nintendo-Switch "System Settings" style.
//
// A full route (`/settings`, via go_router) rather than a modal overlay: a
// two-pane layout with a category list on the left and the selected category's
// rows on the right, plus a bottom hint bar — mirroring the Switch settings
// screen. Fully controller-navigable.
//
// The only actionable setting in V1 is re-learning the Guide binding (§7); the
// rest are shown read-only (they live in config.toml). Navigation/live state is
// held in [SettingsController]; the shell drives it from input events.

import 'package:flutter/material.dart';

import '../config/config_model.dart';
import '../input/binding.dart';
import 'theme.dart';

/// Actions a settings row can trigger when confirmed with A.
enum SettingsRowAction { reassignGuide }

/// Resolves a row's live value string from navigation + config state.
typedef RowValue = String Function(SettingsController c, Settings s);

/// One right-pane row: a label, an optional live value, an optional action.
class RowDef {
  const RowDef(this.label, {this.value, this.action});
  final String label;
  final RowValue? value;
  final SettingsRowAction? action;
}

/// One left-pane category.
class CatDef {
  const CatDef(this.title, this.icon, this.rows);
  final String title;
  final IconData icon;
  final List<RowDef> rows;
}

String _hex(Color c) {
  String h(double v) => (v * 255).round().toRadixString(16).padLeft(2, '0');
  return '#${h(c.r)}${h(c.g)}${h(c.b)}'.toUpperCase();
}

/// The settings structure. Values are resolved live so learning-mode changes
/// and controller hotplug are reflected without rebuilding the schema.
final List<CatDef> kSettingsSchema = [
  CatDef('Controllers', Icons.sports_esports, [
    RowDef('Change Guide button',
        value: (c, s) => c.guideBinding.describe(),
        action: SettingsRowAction.reassignGuide),
    RowDef('Detected controllers', value: (c, s) => '${c.gamepadCount}'),
  ]),
  CatDef('Appearance', Icons.palette_outlined, [
    RowDef('User name', value: (c, s) => s.userName),
    RowDef('Accent colour', value: (c, s) => _hex(s.accent)),
    RowDef('Tile aspect ratio', value: (c, s) => s.tileAspectRatio.toString()),
  ]),
  CatDef('System', Icons.tune, [
    RowDef('Launcher app id', value: (c, s) => s.launcherAppId),
    RowDef('App workspace', value: (c, s) => '${s.appWorkspace}'),
    RowDef('Launch timeout', value: (c, s) => '${s.launchTimeout.inSeconds}s'),
    RowDef('Close timeout', value: (c, s) => '${s.closeTimeout.inSeconds}s'),
  ]),
  CatDef('About', Icons.info_outline, [
    RowDef('Guide binding', value: (c, s) => c.guideBinding.describe()),
    RowDef('Version', value: (c, s) => '0.1.0'),
  ]),
];

/// Holds settings-screen navigation and live view state. Mutated by the shell
/// from controller input; the page rebuilds via [AnimatedBuilder].
class SettingsController extends ChangeNotifier {
  SettingsController({required this.guideBinding});

  int categoryIndex = 0;
  int rowIndex = 0;

  /// True when focus is in the right-hand rows pane, false in the sidebar.
  bool onContent = false;

  /// True while waiting for the user to press the gesture to assign (§7).
  bool learning = false;

  /// Live values shown in rows.
  Binding guideBinding;
  int gamepadCount = 0;

  CatDef get category => kSettingsSchema[categoryIndex];
  RowDef get row => category.rows[rowIndex];

  void enter() {
    categoryIndex = 0;
    rowIndex = 0;
    onContent = false;
    learning = false;
    notifyListeners();
  }

  void up() {
    if (learning) return;
    if (onContent) {
      if (rowIndex > 0) {
        rowIndex--;
        notifyListeners();
      }
    } else if (categoryIndex > 0) {
      categoryIndex--;
      rowIndex = 0;
      notifyListeners();
    }
  }

  void down() {
    if (learning) return;
    if (onContent) {
      if (rowIndex < category.rows.length - 1) {
        rowIndex++;
        notifyListeners();
      }
    } else if (categoryIndex < kSettingsSchema.length - 1) {
      categoryIndex++;
      rowIndex = 0;
      notifyListeners();
    }
  }

  /// Right (or A on a category) moves focus into the rows pane.
  void intoContent() {
    if (learning || onContent) return;
    onContent = true;
    rowIndex = 0;
    notifyListeners();
  }

  /// Left (or B in the rows pane) moves focus back to the sidebar.
  void backToSidebar() {
    if (learning || !onContent) return;
    onContent = false;
    notifyListeners();
  }

  void nextCategory() {
    if (learning) return;
    categoryIndex = (categoryIndex + 1) % kSettingsSchema.length;
    rowIndex = 0;
    notifyListeners();
  }

  void previousCategory() {
    if (learning) return;
    categoryIndex =
        (categoryIndex - 1 + kSettingsSchema.length) % kSettingsSchema.length;
    rowIndex = 0;
    notifyListeners();
  }

  void setLearning(bool v) {
    learning = v;
    notifyListeners();
  }

  void setGuide(Binding b) {
    guideBinding = b;
    notifyListeners();
  }

  void setGamepadCount(int n) {
    if (n == gamepadCount) return;
    gamepadCount = n;
    notifyListeners();
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.controller,
    required this.settings,
    required this.theme,
  });

  final SettingsController controller;
  final Settings settings;
  final LauncherTheme theme;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [theme.backgroundTop, theme.backgroundBottom],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                _header(),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: 340, child: _sidebar()),
                      const VerticalDivider(width: 1),
                      Expanded(child: _content()),
                    ],
                  ),
                ),
                _hintBar(),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(40, 28, 40, 20),
      child: Row(
        children: [
          Icon(Icons.settings, color: theme.onSurface, size: 30),
          const SizedBox(width: 14),
          Text('System Settings',
              style: TextStyle(
                color: theme.onSurface,
                fontSize: 30,
                fontWeight: FontWeight.w700,
              )),
        ],
      ),
    );
  }

  Widget _sidebar() {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: kSettingsSchema.length,
      itemBuilder: (context, i) {
        final cat = kSettingsSchema[i];
        final isCurrent = i == controller.categoryIndex;
        // In the sidebar the current row is strongly highlighted; once focus
        // moves into content it stays marked but dimmer (Switch behaviour).
        final strong = isCurrent && !controller.onContent;
        final marked = isCurrent && controller.onContent;
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            color: strong
                ? theme.accent
                : marked
                    ? theme.accent.withValues(alpha: 0.16)
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(cat.icon,
                  size: 24,
                  color: strong ? Colors.black : theme.onSurface),
              const SizedBox(width: 16),
              Text(cat.title,
                  style: TextStyle(
                    color: strong ? Colors.black : theme.onSurface,
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  )),
            ],
          ),
        );
      },
    );
  }

  Widget _content() {
    final cat = controller.category;
    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.fromLTRB(32, 12, 40, 32),
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 12, left: 8),
              child: Text(cat.title,
                  style: TextStyle(
                    color: theme.muted,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.2,
                  )),
            ),
            for (var i = 0; i < cat.rows.length; i++) _row(cat.rows[i], i),
          ],
        ),
        if (controller.learning)
          Positioned.fill(child: _learningOverlay()),
      ],
    );
  }

  Widget _row(RowDef def, int i) {
    final selected = controller.onContent && i == controller.rowIndex;
    final value = def.value?.call(controller, settings) ?? '';
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      decoration: BoxDecoration(
        color: selected
            ? Colors.white.withValues(alpha: 0.10)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        border: Border(
          left: BorderSide(
            color: selected ? theme.accent : Colors.transparent,
            width: 4,
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(def.label,
                style: TextStyle(
                  color: theme.onSurface,
                  fontSize: 20,
                  fontWeight: FontWeight.w500,
                )),
          ),
          Text(value,
              style: TextStyle(
                color: def.action != null ? theme.accent : theme.muted,
                fontSize: 19,
                fontWeight: FontWeight.w600,
              )),
          if (def.action != null) ...[
            const SizedBox(width: 10),
            Icon(Icons.chevron_right, color: theme.muted, size: 24),
          ],
        ],
      ),
    );
  }

  Widget _learningOverlay() {
    return Container(
      color: theme.overlayScrim,
      alignment: Alignment.center,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 40),
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 28),
        decoration: BoxDecoration(
          color: theme.backgroundBottom,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: theme.accent, width: 2),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.radio_button_checked, color: theme.accent, size: 34),
            const SizedBox(height: 14),
            Text('Press the button or combo to assign…',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.onSurface,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                )),
            const SizedBox(height: 8),
            Text('The next gesture becomes your Guide binding.  (B to cancel)',
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.muted, fontSize: 15)),
          ],
        ),
      ),
    );
  }

  Widget _hintBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 14),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          _hint('A', controller.onContent ? 'Select' : 'Enter'),
          const SizedBox(width: 28),
          _hint('B', controller.onContent ? 'Back' : 'Home'),
        ],
      ),
    );
  }

  Widget _hint(String button, String label) {
    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Text(button,
              style: TextStyle(
                color: theme.onSurface,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              )),
        ),
        const SizedBox(width: 8),
        Text(label, style: TextStyle(color: theme.muted, fontSize: 16)),
      ],
    );
  }
}
