// UI state of the "close the running software?" prompt: `null` means closed.
// The prompt lives in the shared modal slot; this is its read-only view for
// the widget.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

final sessionSwitchProvider = Provider<SessionSwitchState?>(
  (ref) => switch (ref.watch(modalProvider)) {
    final SessionSwitchState prompt => prompt,
    _ => null,
  },
);
