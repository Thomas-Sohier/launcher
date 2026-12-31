// The virtual keyboard's session: null while it is closed.
//
// Any feature asks for a text with [TextEntryNotifier.open] and awaits the
// answer; the shell routes the keys here (app/shell/input/text_entry_input)
// and `TextEntryLayer` draws the keyboard above the current page.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/features/text_entry/application/key_injector_port.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// What to ask for. Every text arrives translated.
class TextEntryRequest {
  const TextEntryRequest({
    required this.title,
    this.initialText = '',
    this.placeholder,
    this.maxLength,
    this.allowEmpty = false,
  });

  final String title;
  final String initialText;

  /// Shown in the field while it is empty.
  final String? placeholder;

  /// In characters; null for no limit.
  final int? maxLength;

  /// Whether an empty text (or one made of spaces) can be validated.
  final bool allowEmpty;
}

class TextEntryState {
  const TextEntryState(
    this.request,
    this.keyboard, {
    this.externalMode = false,
  });

  final TextEntryRequest request;
  final TextKeyboardModel keyboard;

  /// True when typing directly into a running external application over view 1.
  final bool externalMode;

  bool get canSubmit =>
      externalMode || request.allowEmpty || keyboard.text.trim().isNotEmpty;
}

final textEntryProvider = NotifierProvider<TextEntryNotifier, TextEntryState?>(
  TextEntryNotifier.new,
);

class TextEntryNotifier extends Notifier<TextEntryState?> {
  Completer<String?>? _answer;
  KeyInjectorPort? _injector;
  VoidCallback? _onClose;

  /// Counts the sessions: a held key never carries over to the next one.
  int get session => _session;
  int _session = 0;

  @override
  TextEntryState? build() {
    ref.onDispose(() {
      _injector = null;
      _onClose = null;
      _complete(null);
    });
    return null;
  }

  KeyboardAlphabet get _alphabet => ref.read(stringsProvider).isFrench
      ? KeyboardAlphabet.azerty
      : KeyboardAlphabet.qwerty;

  /// Opens the keyboard. The future completes with the validated text, or
  /// null when it is closed any other way (B, Escape, Guide, leaving the
  /// page, another request): it always completes.
  Future<String?> open(TextEntryRequest request) {
    _injector = null;
    _onClose = null;
    _complete(null);
    final answer = _answer = Completer<String?>();
    _session++;
    state = TextEntryState(
      request,
      TextKeyboardModel(
        text: request.initialText,
        maxLength: request.maxLength,
        alphabet: _alphabet,
      ),
    );
    return answer.future;
  }

  /// Opens the keyboard in live external typing mode, forwarding keystrokes
  /// through [injector] while mirroring them in the preview buffer.
  void openExternal({
    required String title,
    required KeyInjectorPort injector,
    VoidCallback? onClose,
  }) {
    _complete(null);
    _injector = injector;
    _onClose = onClose;
    _session++;
    state = TextEntryState(
      TextEntryRequest(title: title, allowEmpty: true),
      TextKeyboardModel(alphabet: _alphabet),
      externalMode: true,
    );
  }

  /// Applies an intent; false when it changed nothing (a wall, a full field).
  bool edit(TextKeyboardModel Function(TextKeyboardModel) change) {
    final current = state;
    if (current == null) return false;
    final next = change(current.keyboard);
    if (identical(next, current.keyboard)) return false;
    state = TextEntryState(
      current.request,
      next,
      externalMode: current.externalMode,
    );
    return true;
  }

  /// Activates the currently focused key (A or touch tap).
  bool pressFocused() {
    final current = state;
    if (current == null) return false;
    final key = current.keyboard.focusedKey;
    if (key.kind == VirtualKeyKind.ok) return submit();
    if (!current.externalMode) return edit((k) => k.press());
    return switch (key.kind) {
      VirtualKeyKind.char => _typeExternalChar(key.value),
      VirtualKeyKind.space => space(),
      VirtualKeyKind.backspace => backspace(),
      VirtualKeyKind.caretLeft => moveCaret(-1),
      VirtualKeyKind.caretRight => moveCaret(1),
      VirtualKeyKind.shift || VirtualKeyKind.layer => edit((k) => k.press()),
      VirtualKeyKind.ok => submit(),
    };
  }

  void _inject(Future<void> Function() op) {
    unawaited(() async {
      try {
        await op();
      } on Object catch (e) {
        Log.input.warning('external keyboard inject failed: $e');
      }
    }());
  }

  bool _typeExternalChar(String char) {
    final injector = _injector;
    if (injector != null) _inject(() => injector.typeCharacter(char));
    return edit((k) => k.press());
  }

  /// Inserts typed text (from a physical keyboard).
  bool insertText(String value) {
    final current = state;
    if (current == null) return false;
    if (current.externalMode) {
      final injector = _injector;
      if (injector != null) {
        for (final rune in value.runes) {
          _inject(() => injector.typeCharacter(String.fromCharCode(rune)));
        }
      }
    }
    return edit((k) => k.insert(value));
  }

  /// Inserts a space (Y or Space key).
  bool space() {
    final current = state;
    if (current == null) return false;
    if (current.externalMode) {
      final injector = _injector;
      if (injector != null) _inject(() => injector.pressKey(SpecialKey.space));
      edit((k) => k.space());
      return true;
    }
    return edit((k) => k.space());
  }

  /// Deletes the character before the caret (X or Backspace key).
  bool backspace() {
    final current = state;
    if (current == null) return false;
    if (current.externalMode) {
      final injector = _injector;
      if (injector != null) {
        _inject(() => injector.pressKey(SpecialKey.backspace));
      }
      edit((k) => k.backspace());
      return true;
    }
    return edit((k) => k.backspace());
  }

  /// Moves the caret left (negative) or right (positive) (L / R / arrow keys).
  bool moveCaret(int delta) {
    final current = state;
    if (current == null) return false;
    if (current.externalMode) {
      final injector = _injector;
      if (injector != null && delta != 0) {
        _inject(
          () =>
              injector.pressKey(delta < 0 ? SpecialKey.left : SpecialKey.right),
        );
      }
      edit((k) => k.moveCaret(delta));
      return true;
    }
    return edit((k) => k.moveCaret(delta));
  }

  /// OK; false (and stays open) while the text cannot be validated.
  bool submit() {
    final current = state;
    if (current == null || !current.canSubmit) return false;
    final injector = _injector;
    final onClose = _onClose;
    _injector = null;
    _onClose = null;
    state = null;
    if (current.externalMode) {
      if (injector != null) _inject(() => injector.pressKey(SpecialKey.enter));
      onClose?.call();
    } else {
      _complete(current.keyboard.text);
    }
    return true;
  }

  /// Closes without an answer; false when it was not open.
  ///
  /// When [notifyClose] is false, external mode skips [onClose] (used when
  /// another overlay like Guide takes over view 1).
  bool cancel({bool notifyClose = true}) {
    final current = state;
    if (current == null) return false;
    final onClose = _onClose;
    _injector = null;
    _onClose = null;
    state = null;
    if (current.externalMode) {
      if (notifyClose) onClose?.call();
    } else {
      _complete(null);
    }
    return true;
  }

  void _complete(String? value) {
    final answer = _answer;
    _answer = null;
    if (answer != null && !answer.isCompleted) answer.complete(value);
  }
}
