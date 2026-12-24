// Notices the player must see, also above a running game: the native OSD there
// when there is one, else a toast, with the Guide window in notice mode (no
// focus, no input, no pause) over a game. One at a time.

import 'dart:async';
import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/app/guide_window.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/osd_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// [topic] : un nouvel avis du même sujet remplace l'ancien sans attendre.
typedef InGameNotice = ({
  String message,
  int percent,
  bool critical,
  ToastSeverity severity,
  String? topic,
});

/// How long one notice keeps the notice window up: the life of a toast.
final batteryAlertDurationProvider = Provider<Duration>(
  (_) => const Duration(seconds: 4),
);

final inGameNoticeProvider = Provider<InGameNotices>((ref) {
  final notices = InGameNotices._(ref);
  ref.onDispose(notices._dispose);
  return notices;
});

class InGameNotices {
  InGameNotices._(this._ref);

  final Ref _ref;
  final _pending = Queue<InGameNotice>();
  InGameNotice? _current;
  Timer? _timer;

  void show(InGameNotice notice) {
    final topic = notice.topic;
    if (topic != null) {
      _pending.removeWhere((n) => n.topic == topic);
      if (_current?.topic == topic) {
        _present(notice);
        return;
      }
    }
    _pending.add(notice);
    if (_current == null) _next();
  }

  void _next() {
    if (_pending.isEmpty) {
      _current = null;
      // No-op when a menu took the window over in the meantime.
      unawaited(_ref.read(launcherViewsProvider.notifier).hideNotice());
      return;
    }
    _present(_pending.removeFirst());
  }

  bool get _inGame =>
      _ref.read(applicationOnScreenProvider) &&
      _ref.read(modalProvider) is! QuickMenuState;

  void _present(InGameNotice notice) {
    final duration = _ref.read(batteryAlertDurationProvider);
    _current = notice;
    _timer?.cancel();
    _timer = Timer(duration, _next);
    if (_inGame) {
      final osd = _ref.read(nativeOsdPortProvider);
      if (osd.isAvailable) {
        unawaited(_presentNative(notice, duration));
        return;
      }
    }
    _presentFlutter(notice);
  }

  Future<void> _presentNative(InGameNotice notice, Duration duration) async {
    var shown = false;
    try {
      shown = await _ref
          .read(nativeOsdPortProvider)
          .showBatteryAlert(
            notice.message,
            percent: notice.percent,
            critical: notice.critical,
            duration: duration,
          );
    } on Object catch (e) {
      Log.battery.warning('native notice failed', e);
    }
    // Replaced meanwhile by a newer notice of the same subject: stale.
    final replaced =
        notice.topic != null &&
        _current?.topic == notice.topic &&
        !identical(_current, notice);
    if (shown || replaced || !_ref.mounted) return;
    _presentFlutter(notice);
  }

  void _presentFlutter(InGameNotice notice) {
    _ref
        .read(toastProvider.notifier)
        .show(notice.message, severity: notice.severity);
    if (_inGame) {
      unawaited(_ref.read(launcherViewsProvider.notifier).showNotice());
    }
  }

  void _dispose() {
    _timer?.cancel();
    _pending.clear();
  }
}
