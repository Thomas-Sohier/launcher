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

/// State of the optional native Guide view.
@immutable
sealed class GuideViewStatus {
  const GuideViewStatus();

  /// Null until the view exists.
  int? get viewId;

  /// The window is up, with a menu or a notice.
  bool get onScreen;
}

/// No native Guide view exists.
final class GuideViewAbsent extends GuideViewStatus {
  const GuideViewAbsent({this.failure});

  /// Why the last attempt to open it failed; the menu then stays in the main
  /// view.
  final Object? failure;

  @override
  int? get viewId => null;

  @override
  bool get onScreen => false;

  @override
  bool operator ==(Object other) =>
      other is GuideViewAbsent && other.failure == failure;

  @override
  int get hashCode => Object.hash(GuideViewAbsent, failure);
}

/// The native view exists; it is kept from then on.
sealed class GuideViewCreated extends GuideViewStatus {
  const GuideViewCreated(this.viewId, {required this.aboveApplicationsOnly});

  @override
  final int viewId;

  /// The compositor leaves the window out while the launcher has the screen.
  final bool aboveApplicationsOnly;

  @override
  bool operator ==(Object other) =>
      other is GuideViewCreated &&
      other.runtimeType == runtimeType &&
      other.viewId == viewId &&
      other.aboveApplicationsOnly == aboveApplicationsOnly;

  @override
  int get hashCode => Object.hash(runtimeType, viewId, aboveApplicationsOnly);
}

/// The view exists and its window is hidden.
final class GuideViewHidden extends GuideViewCreated {
  const GuideViewHidden(super.viewId, {required super.aboveApplicationsOnly});

  @override
  bool get onScreen => false;
}

/// The window is shown as an interactive menu.
final class GuideViewMenu extends GuideViewCreated {
  const GuideViewMenu(super.viewId, {required super.aboveApplicationsOnly});

  @override
  bool get onScreen => true;
}

/// The window is up only to carry a passive notice.
final class GuideViewNotice extends GuideViewCreated {
  const GuideViewNotice(super.viewId, {required super.aboveApplicationsOnly});

  @override
  bool get onScreen => true;
}

final launcherViewsProvider =
    NotifierProvider<LauncherViewsNotifier, GuideViewStatus>(
      LauncherViewsNotifier.new,
    );

/// Owns the one optional secondary view and serializes native calls.
class LauncherViewsNotifier extends Notifier<GuideViewStatus>
    implements GuideWindowPort {
  /// The last native operation asked for; each one waits for the previous.
  Future<void>? _tail;

  Future<void> _serial(Future<void> Function() operation) {
    final previous = _tail;
    final next = previous == null
        ? Future<void>.sync(operation)
        : previous.catchError((Object _) {}).then((_) => operation());
    _tail = next;
    return next.whenComplete(() {
      if (identical(_tail, next)) _tail = null;
    });
  }

  @override
  GuideViewStatus build() => const GuideViewAbsent();

  @override
  Future<void> show() => showGuide();

  Future<void> showGuide() => _serial(() => _showGuide(notice: false));

  /// Shows the window for a passive notice. No-op while a menu is in it.
  Future<void> showNotice() => _serial(() => _showGuide(notice: true));

  /// Hides the window unless a menu has taken it since [showNotice].
  Future<void> hideNotice() => _serial(() async {
    if (ref.mounted && state is GuideViewNotice) await _hideGuide();
  });

  Future<void> _showGuide({required bool notice}) async {
    if (!ref.mounted) return;
    switch (state) {
      // Already up, and a notice never takes the window from a menu.
      case GuideViewMenu(:final aboveApplicationsOnly):
      case GuideViewNotice(:final aboveApplicationsOnly) when notice:
        // The launcher has just come back to the front.
        if (_leftOut(aboveApplicationsOnly)) await _hideGuide();
        return;
      case GuideViewAbsent() || GuideViewHidden() || GuideViewNotice():
        break;
    }
    final platform = ref.read(guideWindowPlatformProvider);
    final showing = Stopwatch()..start();
    try {
      final view = await _createView();
      if (view == null || !ref.mounted) return;
      final GuideViewCreated(:viewId, :aboveApplicationsOnly) = view;
      if (_leftOut(aboveApplicationsOnly)) {
        Log.guide.info('Guide window left out: the launcher has the screen');
        return;
      }
      await (notice ? platform.showNotice() : platform.show());
      if (!ref.mounted) return;
      state = notice
          ? GuideViewNotice(
              viewId,
              aboveApplicationsOnly: aboveApplicationsOnly,
            )
          : GuideViewMenu(viewId, aboveApplicationsOnly: aboveApplicationsOnly);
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
      state = switch (state) {
        GuideViewAbsent() => GuideViewAbsent(failure: error),
        final GuideViewCreated view => _hidden(view),
      };
    }
  }

  /// The view, created the first time.
  Future<GuideViewCreated?> _createView() async {
    if (state case final GuideViewCreated known) return known;
    final platform = ref.read(guideWindowPlatformProvider);
    final viewId = await platform.create();
    if (!ref.mounted) return null;
    final aboveOnly = await platform.aboveApplicationsOnly();
    if (!ref.mounted) return null;
    final view = GuideViewHidden(viewId, aboveApplicationsOnly: aboveOnly);
    state = view;
    // Let LauncherViewsRoot attach View(view: ...) before showing GTK.
    await Future<void>.delayed(Duration.zero);
    return view;
  }

  GuideViewHidden _hidden(GuideViewCreated view) => GuideViewHidden(
    view.viewId,
    aboveApplicationsOnly: view.aboveApplicationsOnly,
  );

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
    return ref.mounted && state is GuideViewCreated;
  }

  @override
  bool get visible => ref.mounted && state is GuideViewMenu;

  bool _leftOut(bool aboveApplicationsOnly) =>
      aboveApplicationsOnly && !_applicationInFront;

  bool get _applicationInFront =>
      ref.read(appControllerProvider)?.snapshot.applicationInFront ?? true;

  @override
  Future<void> hide() => hideGuide();

  Future<void> hideGuide() => _serial(_hideGuide);

  Future<void> _hideGuide() async {
    if (!ref.mounted || state is GuideViewAbsent) return;
    try {
      await ref.read(guideWindowPlatformProvider).hide();
      if (!ref.mounted) return;
      if (state case final GuideViewCreated view) state = _hidden(view);
      Log.guide.info('Guide window hidden');
    } catch (error, stack) {
      // The state is kept: never claim the native surface is hidden after an
      // unanswered call.
      Log.guide.warning('Guide window hide failed', error, stack);
    }
  }
}

/// Adapter used by AppController; it keeps the native service behind a port.
final guideWindowPortProvider = Provider<GuideWindowPort>(
  (ref) => ref.read(launcherViewsProvider.notifier),
);
