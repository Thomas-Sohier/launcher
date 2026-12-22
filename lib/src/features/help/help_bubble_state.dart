// The help bubble: what a setting does, in a few plain sentences. It lives in
// the shared modal slot. Texts are AppStrings keys.

import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

@immutable
class HelpBubbleState implements LauncherModal {
  const HelpBubbleState(this.title, this.paragraphs, {this.note});

  final String title;
  final List<String> paragraphs;

  /// Last line, set apart: when the setting applies, what is missing.
  final String? note;

  @override
  bool operator ==(Object other) =>
      other is HelpBubbleState &&
      title == other.title &&
      listEquals(paragraphs, other.paragraphs) &&
      note == other.note;

  @override
  int get hashCode => Object.hash(title, Object.hashAll(paragraphs), note);
}
