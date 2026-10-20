// Layer 5 — home footer: thin divider, controller/section info on the left and
// the contextual button hints on the right, as on the console HOME menu.

import 'package:flutter/material.dart';

import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';

class HomeFooter extends StatelessWidget {
  const HomeFooter({
    super.key,
    required this.theme,
    required this.metrics,
    required this.strings,
    required this.confirmLabel,
    this.sectionName,
    this.canSwitchSection = false,
    this.canGoBack = false,
  });

  final LauncherTheme theme;
  final ResponsiveMetrics metrics;
  final AppStrings strings;
  final String confirmLabel;
  final String? sectionName;
  final bool canSwitchSection;
  final bool canGoBack;

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    final unit = m.scale;
    final gap = m.safeInset * .5;
    final section = sectionName;
    return SizedBox(
      height: m.footerHeight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: m.safeInset * .55),
            child: ColoredBox(
              color: theme.divider,
              child: SizedBox(height: (unit * 1.5).clamp(1.0, 3.0)),
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: m.safeInset),
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Icon(
                          Icons.sports_esports_rounded,
                          color: theme.onSurface,
                          size: m.statusFontSize * 1.15,
                        ),
                        if (section != null) ...[
                          SizedBox(width: gap),
                          if (canSwitchSection)
                            ControllerButtonGlyph(
                              label: 'L',
                              theme: theme,
                              unit: unit,
                            ),
                          SizedBox(width: gap * .4),
                          Flexible(
                            child: Text(
                              section,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.scaledTextStyle(
                                theme.material.textTheme.bodyLarge,
                                unit,
                                theme.muted,
                              ),
                            ),
                          ),
                          SizedBox(width: gap * .4),
                          if (canSwitchSection)
                            ControllerButtonGlyph(
                              label: 'R',
                              theme: theme,
                              unit: unit,
                            ),
                        ],
                      ],
                    ),
                  ),
                  if (canGoBack) ...[
                    ControllerHint(
                      button: 'B',
                      label: strings.text('Back'),
                      theme: theme,
                      unit: unit,
                    ),
                    SizedBox(width: gap * 1.2),
                  ],
                  ControllerHint(
                    button: 'A',
                    label: confirmLabel,
                    theme: theme,
                    unit: unit,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
