part of 'settings_providers.dart';

mixin _SettingsNavMovement on _SettingsNavBase {
  bool up() => _step(-1);

  bool down() => _step(1);

  /// One row in the content pane, one category in the sidebar.
  bool _step(int direction) {
    if (_busy) return false;
    switch (state.cursor) {
      case ContentCursor(:final rowIndex):
        final rows = _selectable();
        final line = _lineOf(rowIndex);
        final next = direction < 0
            ? rows.where((i) => _lineOf(i) < line).lastOrNull
            : rows.where((i) => _lineOf(i) > line).firstOrNull;
        if (next == null) return false;
        // A line of several rows is entered by its start, or by the column the
        // cursor left through a full-width row.
        final column = _column.of(
          state,
          rows.where((i) => _lineOf(i) == line).toList().indexOf(rowIndex),
        );
        final entered = rows.where((i) => _lineOf(i) == _lineOf(next)).toList();
        state = state.onRow(entered[column.clamp(0, entered.length - 1)]);
        _column.keep(state, column);
      case SidebarCursor():
        final visible = _visibleCategoryIndexes();
        final pos = visible.indexOf(state.categoryIndex);
        final next = pos + direction;
        if (pos < 0 || next < 0 || next >= visible.length) return false;
        state = SettingsNavState(categoryIndex: visible[next]);
    }
    return true;
  }

  /// Moves to the row on the left or right on the same line; false when there
  /// is none.
  bool alongLine(int direction) {
    final rowIndex = state.rowIndex;
    if (_busy || rowIndex == null) return false;
    final line = _lineOf(rowIndex);
    final beside = _selectable().where((i) => _lineOf(i) == line);
    final next = direction < 0
        ? beside.where((i) => i < rowIndex).lastOrNull
        : beside.where((i) => i > rowIndex).firstOrNull;
    if (next == null) return false;
    state = state.onRow(next);
    return true;
  }

  /// First row of the line [index] is drawn on: itself for a full-width row.
  int _lineOf(int index) {
    if (state.subPage != null) return index;
    if (state.category.listsApplications && index <= 0) return -1;
    final rows = state.category.rows;
    var first = index;
    while (rows.elementAtOrNull(first)?.besidePrevious ?? false) {
      first--;
    }
    return first;
  }

  /// Jumps up by [step] selectable rows in the content pane, clamped to the
  /// first row.
  bool pageUp([int step = 5]) => _pageBy(-step);

  /// Jumps down by [step] selectable rows in the content pane, clamped to the
  /// last row.
  bool pageDown([int step = 5]) => _pageBy(step);

  bool _pageBy(int delta) {
    final rowIndex = state.rowIndex;
    if (_busy || rowIndex == null || delta == 0) return false;
    final rows = _selectable();
    final int nextRow;
    if (delta < 0) {
      final above = rows.where((i) => i < rowIndex).toList();
      if (above.isEmpty) return false;
      final offset = above.length + delta;
      nextRow = above[offset < 0 ? 0 : offset];
    } else {
      final below = rows.where((i) => i > rowIndex).toList();
      if (below.isEmpty) return false;
      final offset = delta - 1;
      nextRow = below[offset >= below.length ? below.length - 1 : offset];
    }
    state = state.onRow(nextRow);
    return true;
  }

  bool intoContent() {
    if (_busy || state.onContent) return false;
    final row = _entryRow(state.categoryIndex);
    if (row == null) return false;
    state = state.onRow(row);
    _enterGameConfig();
    return true;
  }

  /// The row each category was left on, until Settings opens again.
  final _lastRows = <int, int>{};

  void _keepRow() {
    final row = state.subPage?.returnRow ?? state.rowIndex;
    if (row != null) _lastRows[state.categoryIndex] = row;
  }

  /// Where the cursor enters a category: the row it was left on, or the nearest
  /// one above when that row is gone. Null without any row.
  int? _entryRow(int categoryIndex) {
    final rows = _rowsOf(kSettingsSchema[categoryIndex]);
    final last = _lastRows[categoryIndex] ?? 0;
    return rows.where((i) => i <= last).lastOrNull ?? rows.firstOrNull;
  }

  /// The game configuration has its own cursor: it starts on a row, like any
  /// other category.
  void _enterGameConfig() {
    if (state.onContent && state.category.embedsGameConfig) {
      ref.read(gameConfigNavProvider.notifier).enterContent();
    }
  }

  /// The finger is on the game configuration this page shows: the cursor
  /// follows. False when the page shows something else.
  bool focusGameConfig() {
    if (state.subPage is GameConfigSubPage) return true;
    if (_busy || state.subPage != null || !state.category.embedsGameConfig) {
      return false;
    }
    if (!state.onContent) state = state.onRow(0);
    return true;
  }

  bool backToSidebar() {
    if (_busy || !state.onContent || state.subPage != null) return false;
    _keepRow();
    state = SettingsNavState(categoryIndex: state.categoryIndex);
    return true;
  }

  /// Puts the cursor on row [index] of the page, or the nearest one.
  @override
  void moveTo(int index) {
    final rows = _selectable();
    if (rows.isEmpty) return;
    if (rows.contains(index)) {
      state = state.onRow(index);
      return;
    }
    state = state.onRow(
      rows.lastWhere((i) => i <= index, orElse: () => rows.first),
    );
  }

  bool nextCategory() => _turnCategory(1);

  bool previousCategory() => _turnCategory(-1);

  /// The next category round the list. False on a sub-page: only B leaves it.
  bool _turnCategory(int direction) {
    if (_busy || state.subPage != null) return false;
    final visible = _visibleCategoryIndexes();
    if (visible.length < 2) return false;
    final pos = visible.indexOf(state.categoryIndex);
    final target = visible[(pos + direction) % visible.length];
    _keepRow();
    final row = state.onContent ? _entryRow(target) : null;
    final next = SettingsNavState(categoryIndex: target);
    state = row == null ? next : next.onRow(row);
    _enterGameConfig();
    return true;
  }

  /// Touch: the cursor goes to category [index] in the sidebar. False when it
  /// already was there, is hidden, or while a row holds the focus.
  bool selectCategory(int index) {
    if (_busy || !_visibleCategoryIndexes().contains(index)) return false;
    if (!state.onContent && state.categoryIndex == index) return false;
    _keepRow();
    if (state.subPage != null) {
      if (state.subPage is GameConfigSubPage &&
          !state.category.embedsGameConfig) {
        ref.read(gameConfigNavProvider.notifier).openGlobal();
      }
      if (state.subPage is WifiNetworkSubPage) {
        ref.read(wifiHelpOpenProvider.notifier).close();
      }
      dismissPrompt();
    }
    state = SettingsNavState(categoryIndex: index);
    return true;
  }

  /// Touch: the cursor goes to row [index] of the page, if that row can take
  /// it.
  bool selectRow(int index) {
    if (_busy || !_selectable().contains(index)) {
      return false;
    }
    if (state.rowIndex == index) return false;
    state = state.onRow(index);
    return true;
  }
}
