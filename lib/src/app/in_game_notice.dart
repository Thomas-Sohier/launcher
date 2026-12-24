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
  _Slot _slot = const _Free();

  void show(InGameNotice notice) {
    final topic = notice.topic;
    if (topic != null) {
      _pending.removeWhere((n) => n.topic == topic);
      final current = switch (_slot) {
        _Free() => null,
        _Sending(:final notice) || _Showing(:final notice) => notice,
      };
      if (current?.topic == topic) {
        _present(notice);
        return;
      }
    }
    _pending.add(notice);
    if (_slot is _Free) _next();
  }

  void _next() {
    if (_pending.isEmpty) {
      _slot = const _Free();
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
    _cancelExpiry();
    final duration = _ref.read(batteryAlertDurationProvider);
    if (_inGame) {
      final osd = _ref.read(nativeOsdPortProvider);
      if (osd.isAvailable) {
        final sending = _Sending(notice);
        _slot = sending;
        unawaited(_presentNative(sending, duration));
        return;
      }
    }
    _hold(notice, duration);
    _presentFlutter(notice);
  }

  /// The notice's time only starts once the daemon has answered, which may take
  /// longer than that time: a fallback never comes after a newer notice.
  Future<void> _presentNative(_Sending sending, Duration duration) async {
    final notice = sending.notice;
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
    // Replaced by a newer notice of the same subject, or disposed.
    if (!identical(_slot, sending)) return;
    _hold(notice, duration);
    if (!shown) _presentFlutter(notice);
  }

  void _hold(InGameNotice notice, Duration duration) {
    _slot = _Showing(notice, Timer(duration, _next));
  }

  void _presentFlutter(InGameNotice notice) {
    _ref
        .read(toastProvider.notifier)
        .show(notice.message, severity: notice.severity);
    if (_inGame) {
      unawaited(_ref.read(launcherViewsProvider.notifier).showNotice());
    }
  }

  void _cancelExpiry() {
    if (_slot case _Showing(:final expiry)) expiry.cancel();
  }

  void _dispose() {
    _cancelExpiry();
    _slot = const _Free();
    _pending.clear();
  }
}

/// Who has the one notice on screen.
sealed class _Slot {
  const _Slot();
}

class _Free extends _Slot {
  const _Free();
}

/// Waiting for the native OSD to take [notice] or not.
class _Sending extends _Slot {
  const _Sending(this.notice);

  final InGameNotice notice;
}

class _Showing extends _Slot {
  const _Showing(this.notice, this.expiry);

  final InGameNotice notice;
  final Timer expiry;
}
