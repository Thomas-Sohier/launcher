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
import 'package:switch_launcher/src/shared/logging/log.dart';

const _guideWindowChannelName = 'switch_launcher/guide_window';

abstract interface class GuideWindowPlatform implements GuideWindowPort {
  Future<int> create();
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
  Future<void> show() => _channel.invokeMethod<void>('show');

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
    this.error,
  });

  final int? guideViewId;
  final bool guideVisible;
  final Object? error;

  bool get nativeGuideVisible => guideViewId != null && guideVisible;

  LauncherViewsState copyWith({
    int? guideViewId,
    bool? guideVisible,
    Object? error,
  }) => LauncherViewsState(
    guideViewId: guideViewId ?? this.guideViewId,
    guideVisible: guideVisible ?? this.guideVisible,
    error: error,
  );
}

final launcherViewsProvider =
    NotifierProvider<LauncherViewsNotifier, LauncherViewsState>(
      LauncherViewsNotifier.new,
    );

/// Owns the one optional secondary view and serializes native calls.
class LauncherViewsNotifier extends Notifier<LauncherViewsState>
    implements GuideWindowPort {
  Future<void>? _showOperation;
  Future<void>? _hideOperation;

  @override
  LauncherViewsState build() => const LauncherViewsState();

  @override
  Future<void> show() => showGuide();

  Future<void> showGuide() async {
    final current = _showOperation;
    if (current != null) {
      await current;
      return;
    }
    late final Future<void> operation;
    operation = _showGuide();
    _showOperation = operation;
    try {
      await operation;
    } finally {
      if (identical(_showOperation, operation)) _showOperation = null;
    }
  }

  Future<void> _showGuide() async {
    if (state.nativeGuideVisible) return;
    final platform = ref.read(guideWindowPlatformProvider);
    var viewId = state.guideViewId;
    final showing = Stopwatch()..start();
    try {
      viewId ??= await platform.create();
      if (state.guideViewId != viewId) {
        state = LauncherViewsState(guideViewId: viewId);
        // Let LauncherViewsRoot attach View(view: ...) before showing GTK.
        await Future<void>.delayed(Duration.zero);
      }
      await platform.show();
      state = state.copyWith(guideVisible: true);
      Log.guide.info(
        'Guide window shown (view $viewId, ${showing.elapsedMilliseconds} ms)',
      );
    } catch (error, stack) {
      Log.guide.warning(
        'Guide window show failed: falling back to the main view',
        error,
        stack,
      );
      // The lifecycle still receives a usable presentation: the main-view
      // overlay is the deliberate fallback when layer-shell is unavailable.
      state = state.copyWith(error: error, guideVisible: false);
    }
  }

  @override
  Future<void> hide() => hideGuide();

  Future<void> hideGuide() async {
    final current = _hideOperation;
    if (current != null) {
      await current;
      return;
    }
    late final Future<void> operation;
    operation = _hideGuide();
    _hideOperation = operation;
    try {
      await operation;
    } finally {
      if (identical(_hideOperation, operation)) _hideOperation = null;
    }
  }

  Future<void> _hideGuide() async {
    if (state.guideViewId == null) return;
    try {
      await ref.read(guideWindowPlatformProvider).hide();
      state = state.copyWith(guideVisible: false);
      Log.guide.info('Guide window hidden');
    } catch (error, stack) {
      Log.guide.warning('Guide window hide failed', error, stack);
      // Never claim the native surface is hidden after an unanswered call.
      state = state.copyWith(error: error);
    }
  }
}

/// Adapter used by AppController; it keeps the native service behind a port.
final guideWindowPortProvider = Provider<GuideWindowPort>(
  (ref) => ref.read(launcherViewsProvider.notifier),
);
