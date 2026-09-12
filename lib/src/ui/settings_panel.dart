// Layer 5 — settings panel (§5.5, §7 "mode apprentissage").
//
// A controller-navigable overlay reachable from the dock's Settings button (and
// from the pause overlay). V1 exposes the one setting that genuinely needs a UI:
// re-learning the Guide binding by pressing the physical button/combo. Other
// settings live in config.toml and are shown read-only here.
//
// State (selected row, learning flag) is owned by the shell; this widget only
// renders it — matching the stateless-render pattern of the rest of the UI.

import 'package:flutter/material.dart';

import 'theme.dart';

/// Actionable rows in the settings panel.
enum SettingsAction { reassignGuide, close }

class SettingsPanel extends StatelessWidget {
  const SettingsPanel({
    super.key,
    required this.theme,
    required this.guideDescription,
    required this.selected,
    required this.learning,
    required this.userName,
    required this.gamepadCount,
  });

  final LauncherTheme theme;

  /// Human-readable current Guide binding (e.g. "Guide" or "View + Menu").
  final String guideDescription;
  final SettingsAction selected;

  /// True while waiting for the user to press the gesture to assign.
  final bool learning;
  final String userName;
  final int gamepadCount;

  static const List<SettingsAction> order = [
    SettingsAction.reassignGuide,
    SettingsAction.close,
  ];

  static const Map<SettingsAction, String> _labels = {
    SettingsAction.reassignGuide: 'Reassign Guide button',
    SettingsAction.close: 'Close',
  };

  static const Map<SettingsAction, IconData> _icons = {
    SettingsAction.reassignGuide: Icons.gamepad,
    SettingsAction.close: Icons.close,
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      color: theme.overlayScrim,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          // Solid dialog surface so the carousel behind never bleeds through
          // and the small text stays legible (10-foot).
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 24),
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 28),
            decoration: BoxDecoration(
              color: theme.backgroundBottom,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
              boxShadow: const [
                BoxShadow(color: Color(0x99000000), blurRadius: 40),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Settings',
                    style: TextStyle(
                      color: theme.onSurface,
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                    )),
                const SizedBox(height: 22),
                _infoRow('User', userName),
                _infoRow('Guide binding', guideDescription),
                _infoRow('Controllers detected', '$gamepadCount'),
                const SizedBox(height: 22),
                for (final a in order) _item(a),
                if (learning) ...[
                  const SizedBox(height: 16),
                  _learningHint(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: theme.muted, fontSize: 18)),
          const SizedBox(width: 16),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: theme.onSurface,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _item(SettingsAction a) {
    final highlight = a == selected && !learning;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        decoration: BoxDecoration(
          color:
              highlight ? theme.accent : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(16),
          boxShadow: highlight
              ? [
                  BoxShadow(
                      color: theme.accent.withValues(alpha: 0.4),
                      blurRadius: 20)
                ]
              : const [],
        ),
        child: Row(
          children: [
            Icon(_icons[a],
                color: highlight ? Colors.black : theme.onSurface, size: 26),
            const SizedBox(width: 16),
            Text(
              _labels[a]!,
              style: TextStyle(
                color: highlight ? Colors.black : theme.onSurface,
                fontSize: 22,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _learningHint() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.accent, width: 2),
      ),
      child: Column(
        children: [
          Icon(Icons.radio_button_checked, color: theme.accent, size: 30),
          const SizedBox(height: 10),
          Text(
            'Press the button or combo to assign…',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: theme.onSurface,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'The next gesture becomes your Guide binding.',
            textAlign: TextAlign.center,
            style: TextStyle(color: theme.muted, fontSize: 14),
          ),
        ],
      ),
    );
  }
}
