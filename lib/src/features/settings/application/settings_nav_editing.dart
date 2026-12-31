part of 'settings_providers.dart';

mixin _SettingsNavEditing on _SettingsNavBase {
  /// The input service would otherwise keep capturing for a row that is gone.
  void _abandonLearning() {
    if (state.activity is LearningButton) {
      ref.read(inputServiceProvider).cancelLearn();
    }
  }

  /// Learning and setting a value keep the focus where it is.
  @override
  bool get _busy => state.activity is! Browsing;

  /// Holds the focus on the selected row, starting from position [value] of
  /// its editor.
  bool startEditing(int value) {
    final cursor = state.cursor;
    if (_busy || cursor is! ContentCursor) return false;
    final editable = switch (cursor.subPage) {
      null || SubMenuSubPage() =>
        state.row?.editor != null || state.row?.machineEditor != null,
      ApplicationSubPage() => kApplicationRows[cursor.rowIndex].editor != null,
      CatalogApplicationSubPage() ||
      ArtworkSubPage() ||
      AddApplicationSubPage() ||
      GameFoldersSubPage() ||
      GameConfigSubPage() ||
      ConnectionsSubPage() ||
      WifiNetworkSubPage() ||
      ActivityStatsSubPage() ||
      LogViewerSubPage() ||
      HealthSubPage() => false,
    };
    if (!editable) return false;
    state = state.doing(EditingValue(value));
    return true;
  }

  /// Moves the value being set by [direction] steps, large ones when
  /// [large]; false at the bound.
  bool adjust(int direction, {bool large = false}) {
    final cursor = state.cursor;
    final value = state.editValue;
    if (cursor is! ContentCursor || value == null) return false;
    final int? next;
    switch (cursor.subPage) {
      case null:
      case SubMenuSubPage():
        next = switch (state.row) {
          RowDef(:final machineEditor?) => machineEditor.move(
            ref.read(settingsViewProvider),
            value,
            direction,
            large: large,
          ),
          final row => row?.editor?.move(
            ref.read(settingsProvider),
            value,
            direction,
            large: large,
          ),
        };
      case ApplicationSubPage(:final id):
        final entry = _entry(id);
        next = entry == null
            ? null
            : kApplicationRows[cursor.rowIndex].editor?.move(
                entry,
                value,
                direction,
                large: large,
              );
      case AddApplicationSubPage():
      case CatalogApplicationSubPage():
      case ArtworkSubPage():
      case GameFoldersSubPage():
      case GameConfigSubPage():
      case ConnectionsSubPage():
      case WifiNetworkSubPage():
      case ActivityStatsSubPage():
      case LogViewerSubPage():
      case HealthSubPage():
        next = null;
    }
    if (next == null || next == value) return false;
    state = state.doing(EditingValue(next));
    return true;
  }

  /// Moves the colour being chosen one line of the grid up or down; a shorter
  /// last line gives its last colour. False at the edge.
  bool adjustLine(int direction) {
    final value = state.editValue;
    final row = state.row;
    final editor = row?.editor;
    if (value == null || editor == null || row?.look != RowLook.swatches) {
      return false;
    }
    const columns = RowLook.swatchColumns;
    final settings = ref.read(settingsProvider);
    final first = editor.min(settings);
    final last = editor.max(settings);
    final line = (value - first) ~/ columns + direction;
    if (line < 0 || line > (last - first) ~/ columns) return false;
    final column = _column.of(state, (value - first) % columns);
    state = state.doing(
      EditingValue(math.min(first + line * columns + column, last)),
    );
    _column.keep(state, column);
    return true;
  }

  /// Lets go of the edited row; the caller saves the value or drops it.
  void stopEditing() {
    if (state.activity is EditingValue) state = state.doing(const Browsing());
  }

  /// The selected row waits for the next gesture.
  void startLearning() {
    if (!_busy) state = state.doing(const LearningButton());
  }

  void stopLearning() {
    if (state.activity is LearningButton) state = state.doing(const Browsing());
  }
}
