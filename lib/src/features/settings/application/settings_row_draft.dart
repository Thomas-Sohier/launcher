// A value set on a Settings row but not written yet: the row shows it at once,
// the write waits for the finger or the arrows to pause.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

@immutable
class SettingsRowDraft {
  const SettingsRowDraft(this.row, this.position);

  final RowDef row;

  /// Position of the row's editor.
  final int position;

  @override
  bool operator ==(Object other) =>
      other is SettingsRowDraft &&
      identical(other.row, row) &&
      other.position == position;

  @override
  int get hashCode => Object.hash(identityHashCode(row), position);
}

final settingsRowDraftProvider =
    NotifierProvider<SettingsRowDraftNotifier, SettingsRowDraft?>(
      SettingsRowDraftNotifier.new,
    );

class SettingsRowDraftNotifier extends Notifier<SettingsRowDraft?> {
  /// The machine follows the finger closely; the file is written once the
  /// value has settled.
  static const machineDelay = Duration(milliseconds: 80);
  static const fileDelay = Duration(milliseconds: 250);

  Timer? _timer;

  /// One write at a time, in the order they were asked for.
  Future<void> _writes = Future.value();

  @override
  SettingsRowDraft? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  /// Shows [position] on [row] and writes it soon; at once for a choice, which
  /// is not dragged.
  void put(RowDef row, int position) {
    final pending = state;
    if (pending != null && !identical(pending.row, row)) unawaited(flush());
    state = SettingsRowDraft(row, position);
    _timer?.cancel();
    if (row.look != RowLook.slider) {
      unawaited(flush());
      return;
    }
    _timer = Timer(
      row.machine == null ? fileDelay : machineDelay,
      () => unawaited(flush()),
    );
  }

  /// Writes what is pending now. Failures are announced by [SettingsActions].
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    final draft = state;
    if (draft == null || draft == _writing) return _writes;
    _writing = draft;
    final actions = ref.read(settingsActionsProvider);
    final next = _writes.then((_) async {
      try {
        await actions.saveEdit(draft.row, draft.position);
      } catch (e, st) {
        Log.settings.warning('settings row draft save failed', e, st);
      } finally {
        if (ref.mounted) {
          if (_writing == draft) _writing = null;
          // Written or refused: the row shows the real value again.
          if (state == draft && _timer == null) state = null;
        }
      }
    });
    _writes = next.then<void>((_) {}, onError: (_, _) {});
    return _writes;
  }

  SettingsRowDraft? _writing;
}
