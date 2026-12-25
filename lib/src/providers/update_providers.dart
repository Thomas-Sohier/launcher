// Self-update backend selection and state machine, Riverpod-wrapped.
//
// The only place that selects a platform backend for [AppUpdatePort].

import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/app/app_version.dart';
import 'package:switch_launcher/src/domain/update_channel.dart';
import 'package:switch_launcher/src/features/update/application/app_update_port.dart';
import 'package:switch_launcher/src/features/update/application/linux_app_update.dart';
import 'package:switch_launcher/src/features/update/application/update_check_store.dart';
import 'package:switch_launcher/src/features/update/models/app_update.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

AppUpdatePort _platformAppUpdatePort() => Platform.isLinux
    ? LinuxAppUpdate(executablePath: Platform.resolvedExecutable)
    : const UnsupportedAppUpdate();

/// Factory of the default backend; swapped by `test/flutter_test_config.dart`.
AppUpdatePort Function() createAppUpdatePort = _platformAppUpdatePort;

final appUpdatePortProvider = Provider<AppUpdatePort>(
  (_) => createAppUpdatePort(),
);

final updateCheckStoreProvider = Provider<UpdateCheckStore>(
  (_) => UpdateCheckStore.createDefault(),
);

final appUpdateProvider = NotifierProvider<AppUpdateNotifier, AppUpdateState>(
  AppUpdateNotifier.new,
);

/// True when a newer release has been detected (either manually or by the
/// passive 24-hour check) so the dock and Settings sidebar can show a subtle
/// badge.
final hasUpdateAvailableProvider = Provider<bool>((ref) {
  final state = ref.watch(appUpdateProvider);
  if (state is AppUpdateAvailable ||
      (state is AppUpdateError && state.update != null)) {
    return true;
  }
  return ref.watch(_passiveUpdateAvailableProvider);
});

final _passiveUpdateAvailableProvider =
    NotifierProvider<_PassiveUpdateBadgeNotifier, bool>(
      _PassiveUpdateBadgeNotifier.new,
    );

class _PassiveUpdateBadgeNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setAvailable({required bool available}) {
    if (state != available) state = available;
  }
}

/// Marks the running bundle as healthy after [kBootHealthConfirmDelay] of
/// stable operation so the session supervisor clears `update_pending` and does
/// not roll back a working release.
const kBootHealthConfirmDelay = Duration(seconds: 15);

/// Completes once a frame reached the screen.
final firstFrameRasterizedProvider = Provider<Future<void> Function()>(
  (_) =>
      () => WidgetsBinding.instance.waitUntilFirstFrameRasterized,
);

/// The delay starts with the first rasterized frame: a black screen is never
/// confirmed. Runs even when this installation cannot update itself, since a
/// supervisor may still be waiting for the confirmation.
final bootHealthMonitorProvider = Provider<void>((ref) {
  final port = ref.watch(appUpdatePortProvider);
  Timer? timer;
  var disposed = false;
  ref.onDispose(() {
    disposed = true;
    timer?.cancel();
  });
  unawaited(
    ref.read(firstFrameRasterizedProvider)().then((_) {
      if (disposed) return;
      timer = Timer(kBootHealthConfirmDelay, () {
        unawaited(port.confirmBootHealthy());
      });
    }),
  );
});

/// Silently checks GitHub Releases at most once every 24 hours when the
/// launcher starts on a self-updating install. Offline or network errors are
/// ignored without showing a toast.
final passiveUpdateCheckProvider = Provider<void>((ref) {
  final port = ref.watch(appUpdatePortProvider);
  if (!port.isSupported) return;
  unawaited(ref.read(appUpdateProvider.notifier).checkIfDue());
});

/// Coordinates update checks, staged installation, and restart requests.
class AppUpdateNotifier extends Notifier<AppUpdateState> {
  AppUpdatePort get _port => ref.read(appUpdatePortProvider);

  @override
  AppUpdateState build() {
    // What one channel offered says nothing about the other.
    ref.listen(settingsProvider.select((s) => s.updateChannel), (_, _) {
      if (state is AppUpdateInstalling) return;
      ref
          .read(_passiveUpdateAvailableProvider.notifier)
          .setAvailable(available: false);
      state = const AppUpdateIdle();
    });
    return const AppUpdateIdle();
  }

  UpdateChannel get _channel => ref.read(settingsProvider).updateChannel;

  Future<void> checkForUpdate() async {
    if (state is AppUpdateChecking || state is AppUpdateInstalling) return;
    if (!_port.isSupported) {
      final error = AppUpdateException(_port.unsupportedMessage);
      state = AppUpdateError(error.message);
      _showErrorToast(error);
      return;
    }
    state = const AppUpdateChecking();
    final channel = _channel;
    try {
      final update = await _port.checkLatest(kAppVersion, channel: channel);
      if (!ref.mounted) return;
      final now = ref.read(clockProvider)().toUtc();
      await _persistCheck(now, update, channel);
      if (!ref.mounted) return;
      if (update == null) {
        Log.app.info('update: already up to date ($kAppVersion)');
        ref
            .read(_passiveUpdateAvailableProvider.notifier)
            .setAvailable(available: false);
        state = const AppUpdateUpToDate();
      } else {
        Log.app.info('update: available ${update.tagName}');
        ref
            .read(_passiveUpdateAvailableProvider.notifier)
            .setAvailable(available: true);
        state = AppUpdateAvailable(update);
      }
    } on AppUpdateException catch (e) {
      Log.app.warning('update: check failed: $e');
      if (!ref.mounted) return;
      state = AppUpdateError(e.message);
      _showErrorToast(e);
    } on Object catch (e) {
      Log.app.warning('update: unexpected check failure: $e');
      if (!ref.mounted) return;
      state = AppUpdateError('$e');
      _showErrorToast(e);
    }
  }

  /// Passive background check, throttled by [interval] (24 h by default).
  /// Never shows an error toast when offline or unreachable, and never
  /// advertises a version that was rolled back.
  Future<void> checkIfDue({
    Duration interval = UpdateCheckState.defaultInterval,
  }) async {
    if (!_port.isSupported) return;
    if (state is AppUpdateChecking || state is AppUpdateInstalling) return;
    final channel = _channel;
    final store = ref.read(updateCheckStoreProvider);
    final saved = await store.load();
    if (!ref.mounted) return;
    final rolledBack = await _port.rolledBackVersion();
    if (!ref.mounted) return;
    final sameChannel = saved.channel == channel;
    final cached = saved.availableVersion;
    if (sameChannel &&
        cached != null &&
        cached != rolledBack &&
        _isNewer(cached)) {
      ref
          .read(_passiveUpdateAvailableProvider.notifier)
          .setAvailable(available: true);
    }
    final now = ref.read(clockProvider)().toUtc();
    if (sameChannel && !saved.isDue(now, interval)) return;
    try {
      final update = await _port.checkLatest(kAppVersion, channel: channel);
      if (!ref.mounted) return;
      await _persistCheck(now, update, channel);
      if (!ref.mounted) return;
      final advertise = update != null && update.version != rolledBack;
      ref
          .read(_passiveUpdateAvailableProvider.notifier)
          .setAvailable(available: advertise);
      if (advertise && state is AppUpdateIdle) {
        state = AppUpdateAvailable(update);
      }
    } on Object catch (e) {
      Log.app.fine('update: passive check skipped ($e)');
    }
  }

  static bool _isNewer(String version) {
    final other = AppVersion.tryParse(version);
    final current = AppVersion.tryParse(kAppVersion);
    return other != null && current != null && other.compareTo(current) > 0;
  }

  Future<void> _persistCheck(
    DateTime now,
    AvailableUpdate? update,
    UpdateChannel channel,
  ) async {
    try {
      await ref
          .read(updateCheckStoreProvider)
          .save(
            UpdateCheckState(
              lastCheckedAt: now,
              availableVersion: update?.version,
              availableTag: update?.tagName,
              channel: channel,
            ),
          );
    } on Object catch (e) {
      Log.app.fine('update: could not save check timestamp ($e)');
    }
  }

  Future<void> installUpdate() async {
    final update = switch (state) {
      AppUpdateAvailable(:final update) => update,
      AppUpdateError(:final update) when update != null => update,
      _ => null,
    };
    if (update == null) return;

    state = AppUpdateInstalling(
      update,
      stage: UpdateInstallStage.downloading,
      progress: 0,
    );
    try {
      await _port.install(
        update,
        onProgress: (stage, progress) {
          if (!ref.mounted) return;
          state = AppUpdateInstalling(update, stage: stage, progress: progress);
        },
      );
      if (!ref.mounted) return;
      state = AppUpdateInstalling(update, stage: UpdateInstallStage.restarting);
      await _port.restart();
    } on AppUpdateException catch (e) {
      Log.app.warning('update: install/restart failed: $e');
      if (!ref.mounted) return;
      state = AppUpdateError(e.message, update: update);
      _showErrorToast(e);
    } on Object catch (e) {
      Log.app.warning('update: unexpected install failure: $e');
      if (!ref.mounted) return;
      state = AppUpdateError('$e', update: update);
      _showErrorToast(e);
    }
  }

  /// Single entry point for the Settings row.
  Future<void> checkOrInstall() {
    return switch (state) {
      AppUpdateChecking() || AppUpdateInstalling() => Future<void>.value(),
      AppUpdateAvailable() => installUpdate(),
      AppUpdateError(:final update) when update != null => installUpdate(),
      _ => checkForUpdate(),
    };
  }

  void _showErrorToast(Object error) {
    final strings = ref.read(stringsProvider);
    final detail = error is AppUpdateException
        ? strings.text(error.message)
        : error;
    ref
        .read(toastProvider.notifier)
        .error(strings.labelled('Update failed', detail));
  }
}
