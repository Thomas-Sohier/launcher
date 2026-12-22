// The virtual keyboard's session: null while it is closed.
//
// Any feature asks for a text with [TextEntryNotifier.open] and awaits the
// answer; the shell routes the keys here (app/shell/input/text_entry_input)
// and `TextEntryLayer` draws the keyboard above the current page.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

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
  const TextEntryState(this.request, this.keyboard);

  final TextEntryRequest request;
  final TextKeyboardModel keyboard;

  bool get canSubmit => request.allowEmpty || keyboard.text.trim().isNotEmpty;
}

final textEntryProvider = NotifierProvider<TextEntryNotifier, TextEntryState?>(
  TextEntryNotifier.new,
);

class TextEntryNotifier extends Notifier<TextEntryState?> {
  Completer<String?>? _answer;

  /// Counts the sessions: a held key never carries over to the next one.
  int get session => _session;
  int _session = 0;

  @override
  TextEntryState? build() {
    ref.onDispose(() => _complete(null));
    return null;
  }

  /// Opens the keyboard. The future completes with the validated text, or
  /// null when it is closed any other way (B, Escape, Guide, leaving the
  /// page, another request): it always completes.
  Future<String?> open(TextEntryRequest request) {
    _complete(null);
    final answer = _answer = Completer<String?>();
    _session++;
    state = TextEntryState(
      request,
      TextKeyboardModel(
        text: request.initialText,
        maxLength: request.maxLength,
        alphabet: ref.read(stringsProvider).isFrench
            ? KeyboardAlphabet.azerty
            : KeyboardAlphabet.qwerty,
      ),
    );
    return answer.future;
  }

  /// Applies an intent; false when it changed nothing (a wall, a full field).
  bool edit(TextKeyboardModel Function(TextKeyboardModel) change) {
    final current = state;
    if (current == null) return false;
    final next = change(current.keyboard);
    if (identical(next, current.keyboard)) return false;
    state = TextEntryState(current.request, next);
    return true;
  }

  /// OK; false (and stays open) while the text cannot be validated.
  bool submit() {
    final current = state;
    if (current == null || !current.canSubmit) return false;
    state = null;
    _complete(current.keyboard.text);
    return true;
  }

  /// Closes without an answer; false when it was not open.
  bool cancel() {
    if (state == null) return false;
    state = null;
    _complete(null);
    return true;
  }

  void _complete(String? value) {
    final answer = _answer;
    _answer = null;
    if (answer != null && !answer.isCompleted) answer.complete(value);
  }
}
