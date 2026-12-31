// Keys of the virtual keyboard, which owns all of them while it is open:
// controller, touch, and a physical keyboard typing straight into the text.

import 'package:flutter/services.dart';
import 'package:launcher_audio/launcher_audio.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/app/shell/input/shell_input.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';

/// Where a key came from.
enum _Source { pad, keyboard }

class TextEntryInput extends ShellInput {
  TextEntryInput(super.ref, {Duration Function()? monotonic})
    : _monotonic = monotonic ?? _stopwatch;

  /// Held on these, the controller repeats: the D-pad, X (delete) and the
  /// caret buttons, for long command lines.
  static const repeatable = {
    NavKey.up,
    NavKey.down,
    NavKey.left,
    NavKey.right,
    NavKey.x,
    NavKey.l,
    NavKey.r,
  };

  /// The same press reported by both sources arrives closer than this.
  static const echoWindow = Duration(milliseconds: 40);

  static final Stopwatch _clock = Stopwatch()..start();
  static Duration _stopwatch() => _clock.elapsed;

  final Duration Function() _monotonic;
  ({NavKey key, _Source source, Duration at})? _last;

  TextEntryNotifier get _entry => ref.read(textEntryProvider.notifier);

  /// True when the other source just sent [key]: one button seen twice (a pad
  /// that also emulates a keyboard).
  bool _isEcho(NavKey key, _Source source) {
    final now = _monotonic();
    final last = _last;
    if (last != null &&
        last.key == key &&
        last.source != source &&
        now - last.at < echoWindow) {
      return true;
    }
    _last = (key: key, source: source, at: now);
    return false;
  }

  /// A controller button (or its drawn glyph).
  void handle(NavKey key) {
    if (_isEcho(key, _Source.pad)) return;
    switch (key) {
      case NavKey.up:
        _move(KeyDirection.up);
      case NavKey.down:
        _move(KeyDirection.down);
      case NavKey.left:
        _move(KeyDirection.left);
      case NavKey.right:
        _move(KeyDirection.right);
      case NavKey.a:
        _press();
      case NavKey.b:
        _cancel();
      case NavKey.x:
        sfx(_entry.backspace() ? SoundEffect.select : SoundEffect.boundary);
      case NavKey.y:
        sfx(_entry.space() ? SoundEffect.select : SoundEffect.boundary);
      case NavKey.l:
        cursor(moved: _entry.moveCaret(-1));
      case NavKey.r:
        cursor(moved: _entry.moveCaret(1));
      case NavKey.plus:
        _submit();
      case NavKey.minus:
        sfx(SoundEffect.section);
        _entry.edit((k) => k.toggleLayer());
      case NavKey.l2 || NavKey.r2 || NavKey.quickMenu:
        sfx(SoundEffect.boundary);
      case NavKey.volumeUp ||
          NavKey.volumeDown ||
          NavKey.power ||
          NavKey.screenshot:
        break;
    }
  }

  /// A tap on a key: it is typed at once.
  void tap(int row, int column) {
    _entry.edit((k) => k.focus(row, column));
    _press();
  }

  static final _physical = <LogicalKeyboardKey, NavKey>{
    LogicalKeyboardKey.enter: NavKey.a,
    LogicalKeyboardKey.numpadEnter: NavKey.a,
    LogicalKeyboardKey.escape: NavKey.b,
    LogicalKeyboardKey.backspace: NavKey.b,
    LogicalKeyboardKey.arrowUp: NavKey.up,
    LogicalKeyboardKey.arrowDown: NavKey.down,
    LogicalKeyboardKey.arrowLeft: NavKey.left,
    LogicalKeyboardKey.arrowRight: NavKey.right,
  };

  /// A physical keyboard event while the keyboard is open; false leaves it to
  /// its usual handling (system shortcuts).
  bool handleKey(KeyEvent event) {
    final modifiers = HardwareKeyboard.instance;
    final character = event.character;
    final printable =
        character != null &&
        character.isNotEmpty &&
        character.codeUnitAt(0) >= 0x20 &&
        character.codeUnitAt(0) != 0x7F;
    // AltGr (Ctrl+Alt on Windows) types characters: # { [ | @ on AZERTY.
    if (modifiers.isMetaPressed ||
        (modifiers.isControlPressed && !modifiers.isAltPressed) ||
        (modifiers.isAltPressed && !printable)) {
      return false;
    }
    if (event is KeyUpEvent) return true;
    final key = event.logicalKey;
    final nav = _physical[key];
    if (nav != null && _isEcho(nav, _Source.keyboard)) return true;
    // Enter and Escape act once: held since before the keyboard opened, they
    // must not close it.
    final first = event is KeyDownEvent;
    switch (key) {
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (first) _submit();
      case LogicalKeyboardKey.escape:
        if (first) _cancel();
      case LogicalKeyboardKey.backspace:
        sfx(_entry.backspace() ? SoundEffect.select : SoundEffect.boundary);
      case LogicalKeyboardKey.delete:
        _edit((k) => k.deleteForward());
      case LogicalKeyboardKey.arrowLeft:
        cursor(moved: _entry.moveCaret(-1));
      case LogicalKeyboardKey.arrowRight:
        cursor(moved: _entry.moveCaret(1));
      case LogicalKeyboardKey.home:
        cursor(moved: _entry.edit((k) => k.moveCaret(-k.length)));
      case LogicalKeyboardKey.end:
        cursor(moved: _entry.edit((k) => k.moveCaret(k.length)));
      default:
        if (printable) {
          sfx(
            _entry.insertText(character)
                ? SoundEffect.select
                : SoundEffect.boundary,
          );
        }
    }
    return true;
  }

  void _move(KeyDirection direction) =>
      cursor(moved: _entry.edit((k) => k.move(direction)));

  void _edit(TextKeyboardModel Function(TextKeyboardModel) change) =>
      sfx(_entry.edit(change) ? SoundEffect.select : SoundEffect.boundary);

  /// A on the focused key.
  void _press() {
    final state = ref.read(textEntryProvider);
    if (state == null) return;
    if (state.keyboard.focusedKey.kind == VirtualKeyKind.ok) return _submit();
    sfx(_entry.pressFocused() ? SoundEffect.select : SoundEffect.boundary);
  }

  void _submit() =>
      sfx(_entry.submit() ? SoundEffect.select : SoundEffect.boundary);

  void _cancel() {
    if (_entry.cancel()) sfx(SoundEffect.back);
  }
}
