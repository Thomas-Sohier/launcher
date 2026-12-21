// UI state layer — Riverpod notifiers replacing the old ChangeNotifiers.
//
// Pure, synchronous view state: home-grid focus, settings-screen navigation,
// pause overlay selection and the transient toast. Each holds an immutable
// snapshot and exposes intent methods the shell/input router invoke; widgets
// watch the derived providers. No I/O, no Sway, no FFI here.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';

// --- Pause overlay ----------------------------------------------------------

/// Id of the application the Guide menu is about; null without one.
final guideApplicationIdProvider = Provider<String?>((ref) {
  final id = ref.watch(
    lifecycleSnapshotProvider.select((s) => s.value?.applicationId),
  );
  if (id != null && id.isNotEmpty) return id;
  return ref.watch(appControllerProvider)?.active?.entry.id;
});

/// How many applications "switch game" offers.
const switchCandidateCount = 3;

/// The most recently launched applications still in the catalogue, the
/// running one excluded.
final switchCandidatesProvider = Provider<List<CatalogApplication>>((ref) {
  final active = ref.watch(guideApplicationIdProvider);
  // Read from the history itself: going through the ordered catalogue would
  // recompute it from inside the Guide's first build.
  final history = ref.watch(launchHistoryProvider).value ?? const [];
  if (active == null || history.every((record) => record.id == active)) {
    return const [];
  }
  final byId = {
    for (final application in ref.watch(catalogApplicationsProvider))
      application.id: application,
  };
  return [
    for (final record in history)
      if (record.id != active) ?byId[record.id],
  ].take(switchCandidateCount).toList(growable: false);
});

/// Visible rows of the Guide menu, in order: the one source for the widget and
/// the cursor.
final overlayChoicesProvider = Provider<List<OverlayChoice>>((ref) {
  final canSwitch = ref.watch(
    switchCandidatesProvider.select((list) => list.isNotEmpty),
  );
  return [
    for (final choice in OverlayChoice.values)
      if (choice != OverlayChoice.switchGame || canSwitch) choice,
  ];
});

final overlayProvider = NotifierProvider<OverlayNotifier, OverlayChoice?>(
  OverlayNotifier.new,
);

class OverlayNotifier extends Notifier<OverlayChoice?> {
  @override
  OverlayChoice? build() => null;

  void show([OverlayChoice choice = OverlayChoice.resume]) => state = choice;
  void hide() => state = null;

  void move(int delta) {
    final order = ref.read(overlayChoicesProvider);
    final current = state ?? OverlayChoice.resume;
    final idx = (order.indexOf(current) + delta) % order.length;
    state = order[idx];
  }
}
