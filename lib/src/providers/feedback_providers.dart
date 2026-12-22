import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';

/// The press and bump signals of the focused element: the shell sends them,
/// the focus frames of every view answer.
final focusFeedbackProvider = Provider<FocusFeedback>((_) => FocusFeedback());
