import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/providers/connectivity_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

final connectivityProvider =
    NotifierProvider<ConnectivityNotifier, ConnectivityStatus>(
      ConnectivityNotifier.new,
    );

/// Keeps [connectivityProvider] in step with the system while watched, that is
/// while the menu is on screen: a radio switched elsewhere shows at once.
final connectivityFollowerProvider = Provider.autoDispose<void>((ref) {
  final radios = ref.watch(connectivityProvider.notifier);
  final subscription = ref
      .watch(connectivityPortProvider)
      .watch()
      .listen(radios.observed);
  ref.onDispose(subscription.cancel);
});

/// Radios shown by the menu: read when it opens, updated optimistically on a
/// change, re-read after a failure (then the error is rethrown).
class ConnectivityNotifier extends Notifier<ConnectivityStatus> {
  @override
  ConnectivityStatus build() => ConnectivityStatus.unavailable;

  ConnectivityPort get _port => ref.read(connectivityPortProvider);

  /// A state announced by the system.
  void observed(ConnectivityStatus status) => state = status;

  Future<void> load() async {
    if (!ref.mounted) return;
    try {
      final status = await _port.read();
      if (!ref.mounted) return;
      state = status;
    } on Object catch (e) {
      Log.quickMenu.warning('radios unreadable', e);
      if (!ref.mounted) return;
      state = ConnectivityStatus.unavailable;
    }
  }

  /// Sets [row] to [on], or flips it when [on] is null. Throws
  /// [ConnectivityException]. Rows other than radios are ignored.
  Future<void> set(QuickRow row, {bool? on}) async {
    final s = state;
    try {
      switch (row) {
        case QuickRow.wifi:
          final next = on ?? !(s.wifi ?? false);
          state = s.copyWith(wifi: next);
          await _port.setWifi(on: next);
        case QuickRow.bluetooth:
          final next = on ?? !(s.bluetooth ?? false);
          state = s.copyWith(bluetooth: next);
          await _port.setBluetooth(on: next);
        case QuickRow.airplane:
          // Airplane mode on = every radio off.
          final enable = on ?? !(s.airplane ?? false);
          state = ConnectivityStatus(
            wifi: s.wifi == null ? null : !enable,
            bluetooth: s.bluetooth == null ? null : !enable,
          );
          await _port.setAirplaneMode(on: enable);
        default:
          return;
      }
    } on ConnectivityException {
      await load();
      rethrow;
    }
    // The system has the last word (radios come back with their own state).
    await load();
  }
}
