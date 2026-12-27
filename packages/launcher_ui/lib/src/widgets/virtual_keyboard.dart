// The on-screen keyboard: a panel docked to the bottom edge over a scrim, with
// the text and its caret, the key grid and the controller hints. Presentation
// only — the state is a [TextKeyboardModel] and every word arrives translated.

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/src/keyboard/keyboard_layout.dart';
import 'package:launcher_ui/src/keyboard/text_keyboard_model.dart';
import 'package:launcher_ui/src/theme/keyboard_style.dart';
import 'package:launcher_ui/src/theme/launcher_motion.dart';
import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:launcher_ui/src/theme/launcher_surfaces.dart';
import 'package:launcher_ui/src/theme/lucide_icons.dart';
import 'package:launcher_ui/src/touch/touch_input.dart';
import 'package:launcher_ui/src/widgets/controller_hints.dart';
import 'package:launcher_ui/src/widgets/focus_frame.dart';
import 'package:material_ui/material_ui.dart';

/// The words of the keyboard, translated by the application.
@immutable
class KeyboardLabels {
  const KeyboardLabels({
    required this.type,
    required this.cancel,
    required this.delete,
    required this.space,
    required this.cursor,
    required this.symbols,
    required this.letters,
    required this.ok,
    required this.shift,
    required this.caretLeft,
    required this.caretRight,
  });

  final String type;
  final String cancel;
  final String delete;
  final String space;
  final String cursor;

  /// Name of the symbols layer and of the letters layer.
  final String symbols;
  final String letters;
  final String ok;
  final String shift;
  final String caretLeft;
  final String caretRight;
}

class VirtualKeyboard extends StatelessWidget {
  const VirtualKeyboard({
    super.key,
    required this.title,
    required this.model,
    required this.labels,
    this.placeholder,
    this.canSubmit = true,
  });

  final String title;
  final TextKeyboardModel model;
  final KeyboardLabels labels;

  /// Shown in the field while it is empty.
  final String? placeholder;

  /// False while OK would be refused (an empty value that is required).
  final bool canSubmit;

  @override
  Widget build(BuildContext context) => LauncherStyleScope.modal(
    child: LayoutBuilder(
      builder: (context, constraints) => LauncherStyleScope(
        unit: KeyboardStyle.unitFor(context.style.unit, constraints.maxHeight),
        child: Builder(builder: _panel),
      ),
    ),
  );

  Widget _panel(BuildContext context) {
    final style = context.style;
    final keyboard = style.keyboard;
    final motion = context.motion;
    final panel = Container(
      key: const ValueKey('virtual-keyboard'),
      width: double.infinity,
      decoration: style.surfaces.keyboardPanel,
      padding: EdgeInsets.fromLTRB(
        keyboard.padSide,
        keyboard.padTop,
        keyboard.padSide,
        keyboard.padBottom,
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: keyboard.maxWidth),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context),
              SizedBox(height: keyboard.headerGap),
              _Field(model: model, placeholder: placeholder),
              SizedBox(height: keyboard.fieldGap),
              for (final (row, keys) in model.rows.indexed)
                Row(
                  children: [
                    for (final (column, key) in keys.indexed)
                      Expanded(
                        flex: key.width,
                        child: _Key(
                          virtualKey: key,
                          position: (row, column),
                          focused: row == model.row && column == model.column,
                          model: model,
                          labels: labels,
                          canSubmit: canSubmit,
                        ),
                      ),
                  ],
                ),
              SizedBox(height: keyboard.footerGap),
              _hints(context),
            ],
          ),
        ),
      ),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motion.slow,
      curve: motion.standard,
      child: panel,
      builder: (context, t, child) => Stack(
        fit: StackFit.expand,
        children: [
          // Opaque to touches: nothing behind reacts while typing.
          Opacity(
            opacity: t,
            child: ColoredBox(color: style.colors.scrim),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: FractionalTranslation(
              translation: Offset(0, 1 - t),
              child: child,
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context) {
    final style = context.style;
    final limit = model.maxLength;
    return SizedBox(
      height: style.keyboard.headerHeight,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.dialogTitle,
            ),
          ),
          if (limit != null)
            Text('${model.length} / $limit', style: style.text.bodyMuted),
        ],
      ),
    );
  }

  Widget _hints(BuildContext context) {
    final style = context.style;
    final keyboard = style.keyboard;
    final layer = model.layer == KeyboardLayer.letters
        ? labels.symbols
        : labels.letters;
    final hints = <Widget>[
      // Two shoulder buttons, one action.
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Touchable(
            target: TouchKey(NavKey.l),
            child: ControllerButtonGlyph(label: 'L'),
          ),
          SizedBox(width: keyboard.glyphGap),
          const Touchable(
            target: TouchKey(NavKey.r),
            child: ControllerButtonGlyph(label: 'R'),
          ),
          SizedBox(width: style.settings.hintGap),
          Text(labels.cursor, style: style.text.body),
        ],
      ),
      ControllerHint(button: '−', label: layer),
      ControllerHint(button: 'Y', label: labels.space),
      ControllerHint(button: 'X', label: labels.delete),
      ControllerHint(button: '+', label: labels.ok),
      ControllerHint(button: 'B', label: labels.cancel),
      ControllerHint(button: 'A', label: labels.type),
    ];
    return SizedBox(
      height: keyboard.footerHeight,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, hint) in hints.indexed) ...[
              if (index > 0) SizedBox(width: keyboard.hintGap),
              hint,
            ],
          ],
        ),
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({
    required this.virtualKey,
    required this.position,
    required this.focused,
    required this.model,
    required this.labels,
    required this.canSubmit,
  });

  final VirtualKey virtualKey;
  final (int, int) position;
  final bool focused;
  final TextKeyboardModel model;
  final KeyboardLabels labels;
  final bool canSubmit;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final keyboard = style.keyboard;
    final kind = virtualKey.kind;
    final tone = switch (kind) {
      VirtualKeyKind.char => KeyCapTone.character,
      VirtualKeyKind.space => KeyCapTone.character,
      VirtualKeyKind.shift when model.shift != ShiftState.off => KeyCapTone.lit,
      VirtualKeyKind.ok when canSubmit => KeyCapTone.accent,
      _ => KeyCapTone.special,
    };
    Widget icon(IconData data) =>
        Icon(data, size: keyboard.keyIconSize, color: style.colors.onSurface);
    Widget word(String text, {Color? color}) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        text,
        style: color == null
            ? style.text.keyCapWord
            : style.text.keyCapWord.copyWith(color: color),
      ),
    );
    final (label, content) = switch (kind) {
      VirtualKeyKind.char => (
        virtualKey.value,
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(virtualKey.value, style: style.text.keyCap),
        ),
      ),
      VirtualKeyKind.shift => (
        labels.shift,
        icon(
          model.shift == ShiftState.locked
              ? LucideIcons.arrowBigUpDash
              : LucideIcons.arrowUp,
        ),
      ),
      VirtualKeyKind.layer =>
        model.layer == KeyboardLayer.letters
            ? (labels.symbols, word('?#&'))
            : (labels.letters, word('ABC')),
      VirtualKeyKind.space => (labels.space, icon(LucideIcons.space)),
      VirtualKeyKind.backspace => (labels.delete, icon(LucideIcons.delete)),
      VirtualKeyKind.caretLeft => (
        labels.caretLeft,
        icon(LucideIcons.chevronLeft),
      ),
      VirtualKeyKind.caretRight => (
        labels.caretRight,
        icon(LucideIcons.chevronRight),
      ),
      VirtualKeyKind.ok => (
        labels.ok,
        word(
          labels.ok,
          color: canSubmit ? style.colors.onAccent : style.colors.muted,
        ),
      ),
    };
    return Semantics(
      container: true,
      button: true,
      selected: focused,
      label: label,
      child: Touchable(
        target: TouchItem(TouchArea.keyboard, position),
        child: Padding(
          padding: keyboard.keyPadding,
          child: FocusFrame(
            active: focused,
            radius: style.radii.small,
            child: Container(
              height: keyboard.keyHeight,
              alignment: Alignment.center,
              padding: keyboard.keyLabelPadding,
              decoration: style.surfaces.keyCap(tone),
              child: ExcludeSemantics(child: content),
            ),
          ),
        ),
      ),
    );
  }
}

/// The text with its caret, scrolled so the caret stays in view.
class _Field extends StatefulWidget {
  const _Field({required this.model, required this.placeholder});

  final TextKeyboardModel model;
  final String? placeholder;

  @override
  State<_Field> createState() => _FieldState();
}

class _FieldState extends State<_Field> {
  /// Kept between builds: the text only moves when the caret reaches an edge.
  double _scroll = 0;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final keyboard = style.keyboard;
    final model = widget.model;
    return Semantics(
      textField: true,
      value: model.text,
      child: Container(
        height: keyboard.fieldHeight,
        padding: keyboard.fieldPadding,
        decoration: style.surfaces.textField,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // The painter measures exactly what the Text below draws.
            final textStyle = DefaultTextStyle.of(
              context,
            ).style.merge(style.text.fieldText);
            final width = constraints.maxWidth;
            final painter = TextPainter(
              text: TextSpan(text: model.text, style: textStyle),
              textScaler: MediaQuery.textScalerOf(context),
              textDirection: TextDirection.ltr,
              maxLines: 1,
            )..layout();
            final caret = painter
                .getOffsetForCaret(
                  TextPosition(offset: model.beforeCaret.length),
                  Rect.zero,
                )
                .dx;
            final textWidth = painter.width;
            painter.dispose();
            final margin = keyboard.caretMargin.clamp(0.0, width / 3);
            final end = textWidth + keyboard.caretWidth;
            if (caret - _scroll > width - margin) {
              _scroll = caret - width + margin;
            }
            if (caret - _scroll < margin) _scroll = caret - margin;
            _scroll = _scroll.clamp(0.0, end > width ? end - width : 0.0);
            return ClipRect(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  if (model.isEmpty)
                    if (widget.placeholder case final placeholder?)
                      Positioned.fill(
                        left: keyboard.caretWidth * 3,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            placeholder,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style.text.fieldPlaceholder,
                          ),
                        ),
                      ),
                  Positioned(
                    left: -_scroll,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: Text(
                        model.text,
                        maxLines: 1,
                        softWrap: false,
                        style: textStyle,
                      ),
                    ),
                  ),
                  Positioned(
                    key: const ValueKey('virtual-keyboard-caret'),
                    left: caret - _scroll,
                    top: (keyboard.fieldHeight - keyboard.caretHeight) / 2,
                    width: keyboard.caretWidth,
                    height: keyboard.caretHeight,
                    child: ColoredBox(color: style.colors.accent),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
