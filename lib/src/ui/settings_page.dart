// Layer 5 — Settings page (§5.5, §7), Nintendo-Switch "System Settings" style.

import 'package:flutter/material.dart';

import '../config/config_model.dart';
import '../input/binding.dart';
import 'theme.dart';

enum SettingsRowAction { reassignGuide }

class SettingsView {
  const SettingsView({required this.guideBinding, required this.gamepadCount});
  final Binding guideBinding;
  final int gamepadCount;
}

typedef RowValue = String Function(SettingsView v, Settings s);

class RowDef {
  const RowDef(this.label, {this.value, this.action});
  final String label;
  final RowValue? value;
  final SettingsRowAction? action;
}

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

final List<CatDef> kSettingsSchema = [
  CatDef('Controllers', Icons.sports_esports, [
    RowDef('Change Guide button', value: (v, s) => v.guideBinding.describe(), action: SettingsRowAction.reassignGuide),
    RowDef('Detected controllers', value: (v, s) => '${v.gamepadCount}'),
  ]),
  CatDef('Appearance', Icons.palette_outlined, [
    RowDef('User name', value: (v, s) => s.userName),
    RowDef('Accent colour', value: (v, s) => _hex(s.accent)),
    RowDef('Tile aspect ratio', value: (v, s) => s.tileAspectRatio.toString()),
  ]),
  CatDef('System', Icons.tune, [
    RowDef('Launcher app id', value: (v, s) => s.launcherAppId),
    RowDef('App workspace', value: (v, s) => '${s.appWorkspace}'),
    RowDef('Launch timeout', value: (v, s) => '${s.launchTimeout.inSeconds}s'),
    RowDef('Close timeout', value: (v, s) => '${s.closeTimeout.inSeconds}s'),
  ]),
  CatDef('About', Icons.info_outline, [
    RowDef('Guide binding', value: (v, s) => v.guideBinding.describe()),
    RowDef('Version', value: (v, s) => '0.1.0'),
  ]),
];

class SettingsNavState {
  const SettingsNavState({
    this.categoryIndex = 0,
    this.rowIndex = 0,
    this.onContent = false,
    this.learning = false,
  });

  final int categoryIndex;
  final int rowIndex;
  final bool onContent;
  final bool learning;

  CatDef get category => kSettingsSchema[categoryIndex];
  RowDef get row => category.rows[rowIndex];

  SettingsNavState copyWith({
    int? categoryIndex,
    int? rowIndex,
    bool? onContent,
    bool? learning,
  }) {
    return SettingsNavState(
      categoryIndex: categoryIndex ?? this.categoryIndex,
      rowIndex: rowIndex ?? this.rowIndex,
      onContent: onContent ?? this.onContent,
      learning: learning ?? this.learning,
    );
  }
}

// -----------------------------------------------------------------------------
// MAIN PAGE
// -----------------------------------------------------------------------------

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.nav,
    required this.view,
    required this.settings,
    required this.theme,
  });

  final SettingsNavState nav;
  final SettingsView view;
  final Settings settings;
  final LauncherTheme theme;

  @override
  Widget build(BuildContext context) {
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
            _SettingsHeader(color: theme.onSurface),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // RepaintBoundary isole le panneau gauche des interactions de droite
                  RepaintBoundary(
                    child: SizedBox(
                      width: 340,
                      child: _SettingsSidebar(
                        selectedCategory: nav.categoryIndex,
                        onContent: nav.onContent,
                        theme: theme,
                      ),
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: RepaintBoundary(
                      child: _SettingsContentPane(
                        nav: nav,
                        view: view,
                        settings: settings,
                        theme: theme,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            _SettingsHintBar(
              onContent: nav.onContent,
              theme: theme,
            ),
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// SUB-WIDGETS ISOLÉS (Minimum de Rebuilds & Isolation GPU)
// -----------------------------------------------------------------------------

class _SettingsHeader extends StatelessWidget {
  const _SettingsHeader({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(40, 28, 40, 20),
      child: Row(
        children: [
          Icon(Icons.settings, color: color, size: 30),
          const SizedBox(width: 14),
          Text(
            'System Settings',
            style: TextStyle(
              color: color,
              fontSize: 30,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsSidebar extends StatelessWidget {
  const _SettingsSidebar({
    required this.selectedCategory,
    required this.onContent,
    required this.theme,
  });

  final int selectedCategory;
  final bool onContent;
  final LauncherTheme theme;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: kSettingsSchema.length,
      itemBuilder: (context, i) {
        final cat = kSettingsSchema[i];
        final isCurrent = i == selectedCategory;
        return _SidebarItem(
          key: ValueKey(cat.title),
          title: cat.title,
          icon: cat.icon,
          isCurrent: isCurrent,
          dimmed: isCurrent && onContent,
          theme: theme,
        );
      },
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({
    super.key,
    required this.title,
    required this.icon,
    required this.isCurrent,
    required this.dimmed,
    required this.theme,
  });

  final String title;
  final IconData icon;
  final bool isCurrent;
  final bool dimmed;
  final LauncherTheme theme;

  @override
  Widget build(BuildContext context) {
    final strong = isCurrent && !dimmed;
    final color = strong ? theme.accent : (dimmed ? theme.accent.withValues(alpha: 0.16) : Colors.transparent);
    final foreground = strong ? Colors.black : theme.onSurface;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 24, color: foreground),
          const SizedBox(width: 16),
          Text(
            title,
            style: TextStyle(
              color: foreground,
              fontSize: 20,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsContentPane extends StatefulWidget {
  const _SettingsContentPane({
    required this.nav,
    required this.view,
    required this.settings,
    required this.theme,
  });

  final SettingsNavState nav;
  final SettingsView view;
  final Settings settings;
  final LauncherTheme theme;

  @override
  State<_SettingsContentPane> createState() => _SettingsContentPaneState();
}

class _SettingsContentPaneState extends State<_SettingsContentPane> {
  final ScrollController _scrollController = ScrollController();

  @override
  void didUpdateWidget(covariant _SettingsContentPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Auto-scroll pour garantir la visibilité au gamepad
    if (widget.nav.onContent && widget.nav.rowIndex != oldWidget.nav.rowIndex && _scrollController.hasClients) {
      _scrollToIndex(widget.nav.rowIndex);
    }
  }

  void _scrollToIndex(int index) {
    // Hauteur moyenne d'un row (~64px + 8px margin)
    const rowHeight = 72.0;
    final targetOffset = (index * rowHeight).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _scrollController.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cat = widget.nav.category;

    return Stack(
      children: [
        ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(32, 12, 40, 32),
          itemCount: cat.rows.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 12, left: 8),
                child: Text(
                  cat.title,
                  style: TextStyle(
                    color: widget.theme.muted,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.2,
                  ),
                ),
              );
            }
            final rowIndex = index - 1;
            final def = cat.rows[rowIndex];
            return _SettingRowTile(
              def: def,
              isSelected: widget.nav.onContent && rowIndex == widget.nav.rowIndex,
              value: def.value?.call(widget.view, widget.settings) ?? '',
              theme: widget.theme,
            );
          },
        ),
        if (widget.nav.learning)
          RepaintBoundary(
            child: _LearningOverlay(theme: widget.theme),
          ),
      ],
    );
  }
}

class _SettingRowTile extends StatelessWidget {
  const _SettingRowTile({
    required this.def,
    required this.isSelected,
    required this.value,
    required this.theme,
  });

  final RowDef def;
  final bool isSelected;
  final String value;
  final LauncherTheme theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      decoration: BoxDecoration(
        color: isSelected ? Colors.white.withValues(alpha: 0.10) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        border: Border(
          left: BorderSide(
            color: isSelected ? theme.accent : Colors.transparent,
            width: 4,
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              def.label,
              style: TextStyle(
                color: theme.onSurface,
                fontSize: 20,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: def.action != null ? theme.accent : theme.muted,
              fontSize: 19,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (def.action != null) ...[
            const SizedBox(width: 10),
            Icon(Icons.chevron_right, color: theme.muted, size: 24),
          ],
        ],
      ),
    );
  }
}

class _LearningOverlay extends StatelessWidget {
  const _LearningOverlay({required this.theme});
  final LauncherTheme theme;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: theme.overlayScrim,
      child: Center(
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
              Text(
                'Press the button or combo to assign…',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.onSurface,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'The next gesture becomes your Guide binding.  (B to cancel)',
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.muted, fontSize: 15),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsHintBar extends StatelessWidget {
  const _SettingsHintBar({
    required this.onContent,
    required this.theme,
  });

  final bool onContent;
  final LauncherTheme theme;

  @override
  Widget build(BuildContext context) {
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
          _HintChip(button: 'A', label: onContent ? 'Select' : 'Enter', theme: theme),
          const SizedBox(width: 28),
          _HintChip(button: 'B', label: onContent ? 'Back' : 'Home', theme: theme),
        ],
      ),
    );
  }
}

class _HintChip extends StatelessWidget {
  const _HintChip({
    required this.button,
    required this.label,
    required this.theme,
  });

  final String button;
  final String label;
  final LauncherTheme theme;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Text(
            button,
            style: TextStyle(
              color: theme.onSurface,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(label, style: TextStyle(color: theme.muted, fontSize: 16)),
      ],
    );
  }
}
