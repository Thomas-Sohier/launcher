// Shared-engine Guide window service.
//
// The native implementation is optional. Its port is intentionally small so
// lifecycle coordination can be tested without GTK, a compositor or a second
// Flutter engine.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

const _guideWindowChannelName = 'switch_launcher/guide_window';

/// The native calls behind [LauncherViewsNotifier].
abstract interface class GuideWindowPlatform {
  Future<int> create();

  /// Whether the compositor leaves the window out while the launcher itself has
  /// the screen: the menu then belongs in the main view.
  Future<bool> aboveApplicationsOnly();

  Future<void> show();
  Future<void> hide();

  /// Shows the window as a passive notice: it takes neither keyboard, pointer
  /// nor touch from what is underneath. [show] turns it back into a menu.
  Future<void> showNotice();
}

class MethodChannelGuideWindowPlatform implements GuideWindowPlatform {
  const MethodChannelGuideWindowPlatform();

  static const _channel = MethodChannel(_guideWindowChannelName);

  @override
  Future<int> create() async {
    final id = await _channel.invokeMethod<int>('create');
    if (id == null || id < 0) {
      throw StateError('The native Guide window returned an invalid view id.');
    }
    return id;
  }

  @override
  Future<bool> aboveApplicationsOnly() async =>
      await _channel.invokeMethod<bool>('aboveApplicationsOnly') ?? false;

  @override
  Future<void> show() => _channel.invokeMethod<void>('show');

  @override
  Future<void> showNotice() => _channel.invokeMethod<void>('showNotice');

  @override
  Future<void> hide() => _channel.invokeMethod<void>('hide');
}

final guideWindowPlatformProvider = Provider<GuideWindowPlatform>(
  (_) => const MethodChannelGuideWindowPlatform(),
);

@immutable
class LauncherViewsState {
  const LauncherViewsState({
    this.guideViewId,
    this.guideVisible = false,
    this.notice = false,
    this.error,
  });

  final int? guideViewId;
  final bool guideVisible;

  /// The window is up only to carry a passive notice.
  final bool notice;
  final Object? error;

  bool get nativeGuideVisible => guideViewId != null && guideVisible && !notice;

  LauncherViewsState copyWith({
    int? guideViewId,
    bool? guideVisible,
    bool? notice,
    Object? error,
  }) => LauncherViewsState(
    guideViewId: guideViewId ?? this.guideViewId,
    guideVisible: guideVisible ?? this.guideVisible,
    notice: notice ?? this.notice,
    error: error,
  );

  @override
  bool operator ==(Object other) =>
      other is LauncherViewsState &&
      other.guideViewId == guideViewId &&
      other.guideVisible == guideVisible &&
      other.notice == notice &&
      other.error == error;

  @override
  int get hashCode => Object.hash(guideViewId, guideVisible, notice, error);
}

final launcherViewsProvider =
    NotifierProvider<LauncherViewsNotifier, LauncherViewsState>(
      LauncherViewsNotifier.new,
    );

/// Owns the one optional secondary view and serializes native calls.
class LauncherViewsNotifier extends Notifier<LauncherViewsState>
    implements GuideWindowPort {
  /// The last native operation asked for; each one waits for the previous.
  Future<void>? _tail;
  var _aboveApplicationsOnly = false;

  Future<void> _serial(Future<void> Function() operation) {
    final previous = _tail;
    final next = previous == null
        ? operation()
        : previous.then((_) => operation());
    _tail = next;
    return next.whenComplete(() {
      if (identical(_tail, next)) _tail = null;
    });
  }

  @override
  LauncherViewsState build() => const LauncherViewsState();

  @override
  Future<void> show() => showGuide();

  Future<void> showGuide() => _serial(() => _showGuide(notice: false));

  /// Shows the window for a passive notice. No-op while a menu is in it.
  Future<void> showNotice() => _serial(() => _showGuide(notice: true));

  /// Hides the window unless a menu has taken it since [showNotice].
  Future<void> hideNotice() => _serial(() async {
    if (ref.mounted && state.notice) await _hideGuide();
  });

  Future<void> _showGuide({required bool notice}) async {
    if (!ref.mounted) return;
    if (state.guideVisible && (notice || !state.notice)) {
      // The launcher has just come back to the front.
      if (_aboveApplicationsOnly && !_applicationInFront) await _hideGuide();
      return;
    }
    final platform = ref.read(guideWindowPlatformProvider);
    int? viewId;
    final showing = Stopwatch()..start();
    try {
      viewId = await _createView();
      if (!ref.mounted) return;
      if (_aboveApplicationsOnly && !_applicationInFront) {
        Log.guide.info('Guide window left out: the launcher has the screen');
        return;
      }
      await (notice ? platform.showNotice() : platform.show());
      if (!ref.mounted) return;
      state = state.copyWith(guideVisible: true, notice: notice);
      Log.guide.info(
        'Guide window shown (view $viewId${notice ? ', notice' : ''}, '
        '${showing.elapsedMilliseconds} ms)',
      );
    } catch (error, stack) {
      Log.guide.warning(
        'Guide window show failed: falling back to the main view',
        error,
        stack,
      );
      if (!ref.mounted) return;
      // The lifecycle still receives a usable presentation: the main-view
      // overlay is the deliberate fallback when layer-shell is unavailable.
      state = state.copyWith(error: error, guideVisible: false, notice: false);
    }
  }

  /// Id of the view, created the first time.
  Future<int?> _createView() async {
    final known = state.guideViewId;
    if (known != null) return known;
    final platform = ref.read(guideWindowPlatformProvider);
    final viewId = await platform.create();
    if (!ref.mounted) return null;
    _aboveApplicationsOnly = await platform.aboveApplicationsOnly();
    if (!ref.mounted) return null;
    state = LauncherViewsState(guideViewId: viewId);
    // Let LauncherViewsRoot attach View(view: ...) before showing GTK.
    await Future<void>.delayed(Duration.zero);
    return viewId;
  }

  @override
  Future<bool> drawsAboveApplication() async {
    await _serial(() async {
      if (!ref.mounted) return;
      try {
        await _createView();
      } catch (error, stack) {
        // show() tries again, then falls back to the main view.
        Log.guide.warning('Guide window not created', error, stack);
      }
    });
    return ref.mounted && _aboveApplicationsOnly;
  }

  @override
  bool get visible => ref.mounted && state.nativeGuideVisible;

  bool get _applicationInFront =>
      ref.read(appControllerProvider)?.snapshot.applicationInFront ?? true;

  @override
  Future<void> hide() => hideGuide();

  Future<void> hideGuide() => _serial(_hideGuide);

  Future<void> _hideGuide() async {
    if (!ref.mounted || state.guideViewId == null) return;
    try {
      await ref.read(guideWindowPlatformProvider).hide();
      if (!ref.mounted) return;
      state = state.copyWith(guideVisible: false, notice: false);
      Log.guide.info('Guide window hidden');
    } catch (error, stack) {
      Log.guide.warning('Guide window hide failed', error, stack);
      if (!ref.mounted) return;
      // Never claim the native surface is hidden after an unanswered call.
      state = state.copyWith(error: error);
    }
  }
}

/// Adapter used by AppController; it keeps the native service behind a port.
final guideWindowPortProvider = Provider<GuideWindowPort>(
  (ref) => ref.read(launcherViewsProvider.notifier),
);
