import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

enum ControllersErrorKind { accessDenied, deviceGone, device }

/// Erreur d'entrée typée : la présentation la traduit, [detail] reste brut.
@immutable
class ControllersError {
  const ControllersError(this.kind, this.detail);

  final ControllersErrorKind kind;
  final String detail;

  @override
  bool operator ==(Object other) =>
      other is ControllersError && other.kind == kind && other.detail == detail;

  @override
  int get hashCode => Object.hash(kind, detail);
}

final controllersErrorProvider =
    NotifierProvider<ControllersErrorNotifier, ControllersError?>(
      ControllersErrorNotifier.new,
    );

class ControllersErrorNotifier extends Notifier<ControllersError?> {
  @override
  ControllersError? build() {
    final service = ref.read(inputServiceProvider);
    final errors = service.onError.listen(report);
    // Le flux du service, pas un `ref.listen` sur les périphériques : Riverpod
    // met ce dernier en pause sans écouteur, et la liste rejouée à la reprise
    // effacerait une erreur plus récente qu'elle.
    final devices = service.onDevices.listen(_onDevices);
    ref.onDispose(() {
      errors.cancel();
      devices.cancel();
    });
    return null;
  }

  /// Efface l'erreur quand une manette répond et qu'aucune n'est en échec : un
  /// scan signale ses erreurs juste avant de publier la liste.
  void _onDevices(List<InputDeviceInfo> devices) {
    final pads = devices.where((device) => device.isGamepad);
    if (pads.any((pad) => pad.isConnected && pad.error == null) &&
        pads.every((pad) => pad.error == null)) {
      state = null;
    }
  }

  void report(Object error) {
    final detail = '$error';
    final lower = detail.toLowerCase();
    final kind = lower.contains('permission') || lower.contains('eacces')
        ? ControllersErrorKind.accessDenied
        : lower.contains('not found') || lower.contains('enoent')
        ? ControllersErrorKind.deviceGone
        : ControllersErrorKind.device;
    state = ControllersError(kind, detail);
  }
}
