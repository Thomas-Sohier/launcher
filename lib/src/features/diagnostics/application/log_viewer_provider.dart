// Controller-friendly state & notifier for the launcher log viewer.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/diagnostics/application/log_reader_port.dart';
import 'package:switch_launcher/src/features/diagnostics/models/log_entry.dart';
import 'package:switch_launcher/src/providers/diagnostics_providers.dart';

/// Explicit load lifecycle for the log viewer (no ambiguous boolean stacks).
@immutable
sealed class LogLoadState {
  const LogLoadState();
}

final class LogLoadLoading extends LogLoadState {
  const LogLoadLoading();

  @override
  bool operator ==(Object other) => other is LogLoadLoading;

  @override
  int get hashCode => runtimeType.hashCode;
}

final class LogLoadReady extends LogLoadState {
  LogLoadReady(List<LogEntry> entries)
    : entries = List<LogEntry>.unmodifiable(entries);

  final List<LogEntry> entries;

  @override
  bool operator ==(Object other) =>
      other is LogLoadReady && listEquals(entries, other.entries);

  @override
  int get hashCode => Object.hashAll(entries);
}

final class LogLoadError extends LogLoadState {
  const LogLoadError(this.message);

  final String message;

  @override
  bool operator ==(Object other) =>
      other is LogLoadError && message == other.message;

  @override
  int get hashCode => message.hashCode;
}

/// Immutable state of the log viewer page.
@immutable
class LogViewerState {
  const LogViewerState({
    this.load = const LogLoadLoading(),
    this.levelFilter = LogLevelFilter.all,
    this.domainFilter,
    this.selectedIndex = 0,
  });

  final LogLoadState load;
  final LogLevelFilter levelFilter;

  /// Active domain filter (`null` shows all domains).
  final String? domainFilter;

  /// Selected index within [filteredEntries].
  final int selectedIndex;

  /// All loaded entries (newest first), empty while loading or on error.
  List<LogEntry> get entries => switch (load) {
    LogLoadReady(:final entries) => entries,
    LogLoadLoading() || LogLoadError() => const [],
  };

  bool get loading => load is LogLoadLoading;

  String? get error => switch (load) {
    LogLoadError(:final message) => message,
    LogLoadLoading() || LogLoadReady() => null,
  };

  /// Sorted unique logger domains present in [entries].
  List<String> get availableDomains {
    final domains = <String>{for (final e in entries) e.domain}.toList()
      ..sort();
    return List<String>.unmodifiable(domains);
  }

  /// Entries matching both [levelFilter] and [domainFilter].
  List<LogEntry> get filteredEntries {
    final domain = domainFilter;
    return List<LogEntry>.unmodifiable([
      for (final entry in entries)
        if (levelFilter.matches(entry.level) &&
            (domain == null || entry.domain == domain))
          entry,
    ]);
  }

  /// Currently selected entry, or `null` when [filteredEntries] is empty.
  LogEntry? get selectedEntry {
    final filtered = filteredEntries;
    if (selectedIndex < 0 || selectedIndex >= filtered.length) return null;
    return filtered[selectedIndex];
  }

  LogViewerState copyWith({
    LogLoadState? load,
    LogLevelFilter? levelFilter,
    String? domainFilter,
    bool clearDomainFilter = false,
    int? selectedIndex,
  }) => LogViewerState(
    load: load ?? this.load,
    levelFilter: levelFilter ?? this.levelFilter,
    domainFilter: clearDomainFilter
        ? null
        : (domainFilter ?? this.domainFilter),
    selectedIndex: selectedIndex ?? this.selectedIndex,
  );

  @override
  bool operator ==(Object other) =>
      other is LogViewerState &&
      load == other.load &&
      levelFilter == other.levelFilter &&
      domainFilter == other.domainFilter &&
      selectedIndex == other.selectedIndex;

  @override
  int get hashCode =>
      Object.hash(load, levelFilter, domainFilter, selectedIndex);
}

final logViewerProvider =
    NotifierProvider.autoDispose<LogViewerNotifier, LogViewerState>(
      LogViewerNotifier.new,
    );

class LogViewerNotifier extends Notifier<LogViewerState> {
  static const int defaultPageSize = 10;

  int _loadSeq = 0;

  @override
  LogViewerState build() {
    final reader = ref.watch(logReaderPortProvider);
    _loadSeq = 0;
    unawaited(_loadFrom(reader));
    return const LogViewerState();
  }

  /// Reloads recent log entries from [logReaderPortProvider].
  Future<void> refresh() {
    final reader = ref.read(logReaderPortProvider);
    state = state.copyWith(load: const LogLoadLoading(), selectedIndex: 0);
    return _loadFrom(reader);
  }

  Future<void> _loadFrom(LogReaderPort reader) async {
    final seq = ++_loadSeq;
    try {
      final entries = await reader.readRecent();
      if (!ref.mounted || seq != _loadSeq) return;
      final availableDomains = <String>{for (final e in entries) e.domain};
      final keepDomain =
          state.domainFilter != null &&
          availableDomains.contains(state.domainFilter);
      final next = state.copyWith(
        load: LogLoadReady(entries),
        clearDomainFilter: !keepDomain,
      );
      final maxIndex = next.filteredEntries.length - 1;
      state = next.copyWith(
        selectedIndex: maxIndex < 0 ? 0 : next.selectedIndex.clamp(0, maxIndex),
      );
    } on LogReadException catch (e) {
      if (!ref.mounted || seq != _loadSeq) return;
      state = state.copyWith(load: LogLoadError(e.message), selectedIndex: 0);
    } on Object catch (e) {
      if (!ref.mounted || seq != _loadSeq) return;
      state = state.copyWith(load: LogLoadError('$e'), selectedIndex: 0);
    }
  }

  /// Cycles through [LogLevelFilter.values] by [delta] with wrap-around.
  void cycleLevel(int delta) {
    if (delta == 0) return;
    const values = LogLevelFilter.values;
    final nextIndex = (state.levelFilter.index + delta) % values.length;
    state = state.copyWith(levelFilter: values[nextIndex], selectedIndex: 0);
  }

  /// Cycles through `[null (all), ...availableDomains]` by [delta].
  void cycleDomain(int delta) {
    if (delta == 0) return;
    final options = <String?>[null, ...state.availableDomains];
    if (options.length <= 1) return;
    final current = options.indexOf(state.domainFilter);
    final base = current < 0 ? 0 : current;
    final nextIndex = (base + delta) % options.length;
    final nextDomain = options[nextIndex];
    state = state.copyWith(
      domainFilter: nextDomain,
      clearDomainFilter: nextDomain == null,
      selectedIndex: 0,
    );
  }

  /// Moves [LogViewerState.selectedIndex] by [delta], clamped to filtered bounds.
  void moveSelection(int delta) {
    final count = state.filteredEntries.length;
    if (count == 0) {
      if (state.selectedIndex != 0) {
        state = state.copyWith(selectedIndex: 0);
      }
      return;
    }
    final next = (state.selectedIndex + delta).clamp(0, count - 1);
    if (next != state.selectedIndex) {
      state = state.copyWith(selectedIndex: next);
    }
  }

  /// Moves selection by [delta] pages of [pageSize] entries.
  void pageSelection(int delta, {int pageSize = defaultPageSize}) =>
      moveSelection(delta * pageSize);

  /// Directly selects [index] (for touch interaction), clamped to bounds.
  void selectIndex(int index) {
    final count = state.filteredEntries.length;
    if (count == 0) return;
    final clamped = index.clamp(0, count - 1);
    if (clamped != state.selectedIndex) {
      state = state.copyWith(selectedIndex: clamped);
    }
  }
}
