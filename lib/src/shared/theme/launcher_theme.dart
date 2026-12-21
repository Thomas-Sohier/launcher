// Layer 5 — visual identity (§5.4).
//
// Neutral graphite palette modelled on the console "Basic Black" theme,
// configurable accent (cyan default) for focus/selection, flat surfaces and a
// single pulsing focus frame shared by every screen.

import 'package:flutter/material.dart';

// --- Domain Model -----------------------------------------------------------

@immutable
class LauncherTheme {
  LauncherTheme({required this.accent})
    // 🎯 Mise en cache immédiate : ColorScheme.fromSeed n'est exécuté qu'UNE seule fois
    : material = ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF2D2D2D),
        colorScheme: ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.dark,
          surface: const Color(0xFF2D2D2D),
        ),
        fontFamily: fontFamily,
        textTheme: const TextTheme(
          // Shared reference scale at 1080p, read from a couch: Nunito's small
          // x-height and thin regular weight call for large, semi-bold text.
          // Feature widgets scale the resulting styles with their unit.
          displaySmall: TextStyle(fontSize: 40, fontWeight: FontWeight.w700),
          headlineSmall: TextStyle(fontSize: 33, fontWeight: FontWeight.w700),
          titleLarge: TextStyle(fontSize: 29, fontWeight: FontWeight.w600),
          bodyLarge: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
          bodyMedium: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
        ),
      );

  final Color accent;

  /// Bundled with the application (pubspec `fonts:`), never left to
  /// fontconfig: the kiosk renders what the captures show.
  static const fontFamily = 'Nunito';

  // Couleurs statiques constantes (0 coût mémoire)
  final Color background = const Color(0xFF2D2D2D);
  final Color surface = const Color(0xFF3A3A3A);
  final Color onSurface = const Color(0xFFFFFFFF);
  final Color muted = const Color(0xFFA5A5A5);
  final Color divider = const Color(0xFF545454);
  final Color tilePlaceholder = const Color(0xFF424242);
  final Color overlayScrim = const Color(0xB8000000);

  /// Denser than [overlayScrim]: the launch notice replaces the home screen
  /// rather than opening over it, so nothing behind it should compete.
  final Color launchScrim = const Color(0xE6000000);

  /// Destructive actions and alerts (power off, quit, low battery).
  final Color danger = const Color(0xFFFF6B6B);

  /// Second colour of the focus pulse, a brighter turquoise of the accent.
  Color get accentGlow =>
      Color.lerp(accent, const Color(0xFFB4FFF6), .55) ?? accent;

  final FocusFrameTokens focus = const FocusFrameTokens();
  final OverlayThemeTokens overlay = const OverlayThemeTokens();
  final DockThemeTokens dock = const DockThemeTokens();

  /// Design tokens used by the settings screen.
  final SettingsThemeTokens settings = const SettingsThemeTokens();

  /// Instance unique et immuable de ThemeData
  final ThemeData material;

  TextStyle scaledTextStyle(
    TextStyle? base,
    double scale,
    Color color, {
    FontWeight? weight,
    double? letterSpacing,
  }) {
    final style = base ?? material.textTheme.bodyMedium!;
    return style.copyWith(
      color: color,
      fontSize: (style.fontSize ?? 16) * scale,
      fontWeight: weight ?? style.fontWeight,
      letterSpacing: letterSpacing ?? style.letterSpacing,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LauncherTheme &&
          runtimeType == other.runtimeType &&
          accent == other.accent;

  @override
  int get hashCode => accent.hashCode;
}

/// The pulsing selection frame, expressed relative to the 1080p reference.
@immutable
class FocusFrameTokens {
  const FocusFrameTokens();

  final double gap = 4;
  final double thickness = 5;
  final double popOutset = 7;
  final double glowRadius = 14;
  final double glowOpacity = .45;
  final double innerLineOpacity = .55;
  final Duration pulse = const Duration(milliseconds: 900);

  /// Half-breaths (accent → glow or back) before the pulse rests on the
  /// accent. Even, so it ends where it started. Bounded: an endless pulse
  /// keeps the engine drawing every frame at idle (~57 % of a core).
  final int pulsePasses = 6;
  final Duration pop = const Duration(milliseconds: 220);
}

@immutable
class OverlayThemeTokens {
  const OverlayThemeTokens();

  final double referenceHeight = 1080;
  final double panelWidth = 620;
  final double panelRadius = 10;
  final double headerHorizontalPadding = 40;
  final double headerVerticalPadding = 30;
  final double itemIconSize = 30;
  final double itemHeight = 84;
  final double itemHorizontalPadding = 34;
  final double itemInset = 14;
  final double titleGap = 6;
  final Color panel = const Color(0xFF3A3A3A);
  final Color focusedFill = const Color(0x14FFFFFF);
  final Duration animation = const Duration(milliseconds: 140);

  double scaleFor(double height) => (height / referenceHeight).clamp(.7, 1.6);
}

@immutable
class DockThemeTokens {
  const DockThemeTokens();

  final Color fill = const Color(0xFF4A4A4A);
  final Color icon = const Color(0xFFEDEDED);
  final Color power = const Color(0xFFEDEDED);
  final double iconFraction = .46;
  final double labelGap = 16;
  final Duration animation = const Duration(milliseconds: 160);
}

/// Visual vocabulary of the settings screen, expressed at the 1080p reference
/// size. Widgets scale these dimensions with [scaleForHeight].
@immutable
class SettingsThemeTokens {
  const SettingsThemeTokens();

  // Palette.
  final Color page = const Color(0xFF2D2D2D);
  final Color header = const Color(0xFF2D2D2D);
  final Color sidebar = const Color(0xFF2D2D2D);
  final Color footer = const Color(0xFF2D2D2D);
  final Color divider = const Color(0xFF545454);
  final Color headerDivider = const Color(0xFF545454);
  final Color transparent = Colors.transparent;
  final Color softDivider = const Color(0xFF444444);
  final Color tile = const Color(0xFF353535);
  final Color currentTile = const Color(0xFF3A3A3A);
  final Color tileBorder = const Color(0xFF474747);
  final Color accentForeground = const Color(0xFF1E1E1E);
  final Color learningScrim = const Color(0xC8000000);
  final Color toggleOffBorder = const Color(0xFF6A6A6A);
  final Color toggleKnobOff = const Color(0xFFA8A8A8);
  final Color swatchBorder = const Color(0x40FFFFFF);

  // Responsive frame.
  final double referenceHeight = 1080;
  final double minimumScale = .72;
  final double maximumScale = 1.35;
  final double sidebarFraction = .305;
  final double sidebarMinimumWidth = 290;
  final double sidebarMaximumWidth = 520;

  // Dimensions and spacing.
  final double hairline = 1;
  final double headerHeight = 104;
  final double headerHorizontalPadding = 48;
  final double headerIconBox = 46;
  final double headerIconSize = 40;
  final double headerGap = 18;
  final double sidebarTopPadding = 28;
  final double sidebarBottomPadding = 20;
  final double sidebarDividerInset = 30;
  final double sidebarItemHeight = 74;
  final double sidebarItemHorizontalMargin = 14;
  final double sidebarItemVerticalMargin = 5;
  final double sidebarItemHorizontalPadding = 12;
  final double sidebarIconSize = 29;
  final double sidebarGap = 20;
  final double chevronSize = 27;
  final double valueChevronSize = 24;
  final double contentHorizontalPadding = 52;
  final double contentTopPadding = 38;
  final double contentBottomPadding = 30;
  final double headingBottomPadding = 28;
  final double headingIconSize = 38;
  final double headingGap = 18;
  final double rowHeight = 74;
  final double rowScrollExtent = 90;
  final double rowBottomMargin = 8;
  final double currentMarkerWidth = 5;
  final double rowHorizontalPadding = 24;
  final double rowVerticalPadding = 16;
  final double rowActionGap = 12;
  final double valuePartGap = 14;
  final double toggleWidth = 62;
  final double toggleHeight = 34;
  final double toggleInset = 4;
  final double swatchSize = 22;
  final double levelWidth = 120;
  final double levelHeight = 10;
  final double previewHeight = 34;
  final double learningWidth = 600;
  final double learningPadding = 38;
  final double learningIconSize = 54;
  final double learningTitleGap = 20;
  final double learningBodyGap = 12;
  final double learningHintGap = 28;
  final double folderPanelWidth = 860;
  final double folderRowHeight = 58;
  final int folderVisibleRows = 7;
  final double footerHeight = 84;
  final double footerHorizontalPadding = 42;
  final double footerHintGap = 30;
  final double hintButtonSize = 30;
  final double hintButtonBorderWidth = 1.5;
  final double hintGap = 9;
  final double cornerRadius = 3;
  final double learningCornerRadius = 4;
  final double focusBorderWidth = 3;

  // Typography lives in LauncherTheme.material.textTheme so every feature
  // shares the same semantic scale.
  // Effects and motion.
  final double focusedFillOpacity = .14;
  final Color focusedFill = const Color(0x14FFFFFF);
  final double headerGlowOpacity = .25;
  final double sidebarGlowOpacity = .22;
  final double rowGlowOpacity = .20;
  final double learningGlowOpacity = .18;
  final double focusGlowRadius = 10;
  final double headerGlowRadius = 14;
  final double learningGlowRadius = 22;
  final Duration sidebarAnimation = const Duration(milliseconds: 140);
  final Duration rowAnimation = const Duration(milliseconds: 120);
  final Duration scrollAnimation = const Duration(milliseconds: 140);

  double scaleForHeight(double height) =>
      (height / referenceHeight).clamp(minimumScale, maximumScale);

  double sidebarWidthFor(double width) =>
      (width * sidebarFraction).clamp(sidebarMinimumWidth, sidebarMaximumWidth);
}
