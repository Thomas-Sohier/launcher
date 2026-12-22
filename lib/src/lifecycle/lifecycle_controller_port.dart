// Layer 4 — LifecycleControllerPort: public contract of the lifecycle
// controller consumed by the shell, UI, and providers.
//
// Decouples the presentation layer from the concrete execution backend:
// [AppController] runs in-process (tests, desktop, fallback), while a future
// daemon client (D1.2+) can implement the same contract over IPC.

import 'dart:async';

import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_events.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_options.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_snapshot.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';

export 'package:switch_launcher/src/lifecycle/lifecycle_events.dart'
    show ControllerSignal;

abstract interface class LifecycleControllerPort {
  AppInstance? get active;
  GuideSessionState get guideState;
  bool get guideIsOpen;
  bool get guideSessionActive;
  bool get quickMenuOpen;
  bool get inputIsolationHeld;
  bool get hasActive;
  bool get hasPendingLaunch;
  LifecycleState get state;
  LifecycleSnapshot get snapshot;

  Stream<LifecycleState> get onState;
  Stream<ControllerSignal> get onSignal;
  Stream<LifecycleError> get onError;

  void updateOptions(LifecycleOptions next);
  Future<void> launch(CatalogApplication entry);
  void cancelPendingLaunch();
  Future<void> handleGuide();
  Future<void> openGuideMenu();
  Future<void> retainSessionAtLauncher();
  Future<bool> openQuickMenu();
  Future<void> closeQuickMenu();
  Future<void> pause();
  Future<void> resume();
  Future<void> returnToSession();
  Future<void> closeActive();
  Future<void> wakeDisplay();
  Future<void> presentLauncher({
    Duration timeout = const Duration(seconds: 15),
    Duration retryEvery = const Duration(milliseconds: 250),
  });
  Future<void> recoverOrphans();
  Future<void> dispose();
}
