#include "lifecycle_fsm.h"

namespace switch_launcher::daemon {

bool isValidTransition(LifecycleState from, LifecycleState to) {
  if (from == to) return true;
  switch (from) {
    case LifecycleState::kStopped:
      return to == LifecycleState::kStarting;
    case LifecycleState::kStarting:
      return to == LifecycleState::kRunning ||
             to == LifecycleState::kStopping ||
             to == LifecycleState::kFailed;
    case LifecycleState::kRunning:
      return to == LifecycleState::kPausing ||
             to == LifecycleState::kStopping ||
             to == LifecycleState::kStopped ||
             to == LifecycleState::kFailed;
    case LifecycleState::kPausing:
      return to == LifecycleState::kPaused || to == LifecycleState::kFailed;
    case LifecycleState::kPaused:
      return to == LifecycleState::kResuming ||
             to == LifecycleState::kStopping ||
             to == LifecycleState::kStopped ||
             to == LifecycleState::kFailed;
    case LifecycleState::kResuming:
      return to == LifecycleState::kRunning || to == LifecycleState::kFailed;
    case LifecycleState::kStopping:
      return to == LifecycleState::kStopped || to == LifecycleState::kFailed;
    case LifecycleState::kFailed:
      return to == LifecycleState::kStopped;
  }
  return false;
}

bool isTransitioningState(LifecycleState state) {
  return state == LifecycleState::kStarting ||
         state == LifecycleState::kPausing ||
         state == LifecycleState::kResuming ||
         state == LifecycleState::kStopping;
}

LifecycleFsm::LifecycleFsm(ProcessPort& process,
                           FsmCompositorPort& compositor,
                           FsmInputPort& input,
                           LifecycleCallbacks callbacks)
    : process_(process),
      compositor_(compositor),
      input_(input),
      callbacks_(std::move(callbacks)) {
  last_emitted_snapshot_ = snapshot();
}

LifecycleSnapshot LifecycleFsm::snapshot() const {
  LifecycleSnapshot snap;
  snap.state = state_;
  if (session_.has_value()) {
    snap.application_id = session_->id;
    snap.title = session_->title;
  }
  snap.guide_state = guide_state_;
  snap.input_isolation_state = input_isolation_state_;
  snap.input_isolation_generation =
      static_cast<int64_t>(input_isolation_generation_);
  snap.launching = launching_;
  snap.application_in_front = application_in_front_;
  snap.quick_menu_open = quick_menu_open_;
  return snap;
}

void LifecycleFsm::updateOptions(const LifecycleOptions& options) {
  options_ = options;
}

bool LifecycleFsm::transitionTo(LifecycleState next) {
  if (!isValidTransition(state_, next)) {
    return false;
  }
  state_ = next;
  return true;
}

bool LifecycleFsm::ensureIsolationAcquired(std::string& error_out) {
  if (isolation_held_ &&
      input_isolation_state_ == InputIsolationState::kAcquired) {
    return true;
  }
  input_isolation_state_ = InputIsolationState::kAcquiring;
  uint64_t new_gen = input_isolation_generation_;
  if (!input_.acquireIsolation(new_gen, error_out)) {
    input_isolation_state_ = InputIsolationState::kFailed;
    return false;
  }
  isolation_held_ = true;
  input_isolation_generation_ = new_gen;
  input_isolation_state_ = InputIsolationState::kAcquired;
  return true;
}

void LifecycleFsm::releaseIsolationIfHeld() {
  if (!isolation_held_) return;
  input_isolation_state_ = InputIsolationState::kReleasing;
  uint64_t new_gen = input_isolation_generation_;
  std::string err;
  if (!input_.releaseIsolation(input_isolation_generation_, new_gen, err)) {
    input_isolation_state_ = InputIsolationState::kFailed;
    const std::string title = session_.has_value() ? session_->title : "";
    emitError(LifecycleErrorKind::kInputStuck, title,
              err.empty() ? "Input isolation remains active" : err);
    return;
  }
  isolation_held_ = false;
  input_isolation_generation_ = new_gen;
  input_isolation_state_ = InputIsolationState::kReleased;
}

void LifecycleFsm::clearSessionAndResetToStopped(bool focus_launcher,
                                                 bool emit_home) {
  if (session_.has_value()) {
    process_.releaseScope(session_->scope);
    session_.reset();
  }
  launching_ = false;
  application_in_front_ = false;
  quick_menu_open_ = false;
  overlay_mode_ = OverlayMode::kNone;
  guide_state_ = GuideState::kClosed;

  if (state_ != LifecycleState::kStopped) {
    if (!transitionTo(LifecycleState::kStopped)) {
      state_ = LifecycleState::kFailed;
      (void)transitionTo(LifecycleState::kStopped);
    }
  }
  if (focus_launcher) {
    (void)compositor_.focusLauncher();
  }
  if (emit_home) {
    emitSignal(ControllerSignal::kHome);
  }
}

void LifecycleFsm::emitSnapshotIfChanged() {
  const LifecycleSnapshot current = snapshot();
  if (last_emitted_snapshot_.has_value() &&
      *last_emitted_snapshot_ == current) {
    return;
  }
  last_emitted_snapshot_ = current;
  if (callbacks_.on_snapshot) {
    callbacks_.on_snapshot(current);
  }
}

void LifecycleFsm::emitSignal(ControllerSignal signal) {
  if (callbacks_.on_signal) {
    callbacks_.on_signal(signal);
  }
}

void LifecycleFsm::emitError(LifecycleErrorKind kind,
                             const std::string& title,
                             const std::string& detail) {
  if (callbacks_.on_error) {
    callbacks_.on_error(kind, title, detail);
  }
}

FsmActionResult LifecycleFsm::launch(const std::string& id,
                                     const std::string& title,
                                     const ApplicationLaunchSpec& spec) {
  if (id.empty()) {
    return FsmActionResult::failure(error_codes::kInvalidRequest,
                                    "Application id must not be empty");
  }
  if (spec.executable.empty()) {
    return FsmActionResult::failure(error_codes::kInvalidRequest,
                                    "spec.executable must not be empty");
  }

  // SPEC §6.15: second launch while starting is ignored without error toast.
  if (state_ == LifecycleState::kStarting) {
    return FsmActionResult::failure(error_codes::kBusy,
                                    "Launch already in progress");
  }

  if (state_ == LifecycleState::kFailed) {
    (void)transitionTo(LifecycleState::kStopped);
  }

  if (state_ != LifecycleState::kStopped) {
    emitError(LifecycleErrorKind::kAlreadyRunning, title,
              "Cannot launch while another session is active");
    return FsmActionResult::failure(error_codes::kInvalidState,
                                    "Another session is already active");
  }

  // Close QuickMenu if it was open over Home.
  if (quick_menu_open_) {
    (void)closeQuickMenu();
  }

  (void)transitionTo(LifecycleState::kStarting);
  ActiveSession new_session;
  new_session.id = id;
  new_session.title = title;
  new_session.spec = spec;
  session_ = std::move(new_session);
  launching_ = true;
  application_in_front_ = false;
  guide_state_ = GuideState::kClosed;
  overlay_mode_ = OverlayMode::kNone;

  SpawnRequest req;
  req.executable = spec.executable;
  req.arguments = spec.arguments;
  req.cwd = spec.cwd;
  req.environment = spec.environment;
  req.wrapper = spec.wrapper;

  SpawnResult spawned = process_.spawn(req);
  if (!spawned.ok) {
    const std::string err =
        spawned.error.empty() ? "Failed to spawn process" : spawned.error;
    (void)transitionTo(LifecycleState::kFailed);
    emitError(LifecycleErrorKind::kLaunchFailed, title, err);
    emitSignal(ControllerSignal::kError);
    clearSessionAndResetToStopped(true, false);
    emitSnapshotIfChanged();
    return FsmActionResult::failure(error_codes::kIoError, err);
  }

  session_->scope = spawned.scope;
  emitSignal(ControllerSignal::kLaunching);
  emitSnapshotIfChanged();
  return FsmActionResult::success();
}

FsmActionResult LifecycleFsm::cancelPendingLaunch() {
  if (state_ != LifecycleState::kStarting || !session_.has_value()) {
    return FsmActionResult::failure(error_codes::kInvalidState,
                                    "No pending launch to cancel");
  }

  (void)transitionTo(LifecycleState::kStopping);
  launching_ = false;
  if (quick_menu_open_) {
    (void)compositor_.hideQuickMenu();
    quick_menu_open_ = false;
  }
  (void)compositor_.hideOverlay();
  (void)process_.terminate(session_->scope, options_.close_timeout_ms);
  releaseIsolationIfHeld();
  // SPEC §6.2: B during starting closes cleanly and returns home with no error.
  clearSessionAndResetToStopped(true, true);
  emitSnapshotIfChanged();
  return FsmActionResult::success();
}

FsmActionResult LifecycleFsm::onWindowFound() {
  if (state_ != LifecycleState::kStarting || !session_.has_value()) {
    return FsmActionResult::failure(error_codes::kInvalidState,
                                    "Not waiting for a window");
  }

  session_->window_found = true;
  (void)compositor_.focusApplication(session_->id, session_->scope.pid,
                                     session_->spec.fullscreen);
  (void)transitionTo(LifecycleState::kRunning);
  launching_ = false;
  application_in_front_ = true;
  emitSnapshotIfChanged();
  return FsmActionResult::success();
}

void LifecycleFsm::onLaunchTimeout() {
  if (state_ != LifecycleState::kStarting || !session_.has_value()) {
    return;
  }

  const std::string title = session_->title;
  (void)transitionTo(LifecycleState::kFailed);
  (void)process_.terminate(session_->scope, options_.close_timeout_ms);
  releaseIsolationIfHeld();
  emitError(LifecycleErrorKind::kNoWindow, title,
            "Application window did not appear before launch timeout");
  emitSignal(ControllerSignal::kError);
  clearSessionAndResetToStopped(true, false);
  emitSnapshotIfChanged();
}

FsmActionResult LifecycleFsm::handleGuide() {
  if (state_ == LifecycleState::kStopped || state_ == LifecycleState::kFailed ||
      !session_.has_value()) {
    return FsmActionResult::success();
  }

  // SPEC §6.2 / §6.12: ignore Guide during transitions.
  if (isTransitioningState(state_)) {
    return FsmActionResult::success();
  }

  // Guide always wins over QuickMenu (§6.2).
  if (quick_menu_open_) {
    return openGuideMenu();
  }

  if (overlay_mode_ == OverlayMode::kGuide &&
      guide_state_ == GuideState::kOpen) {
    return returnToSession();
  }

  return openGuideMenu();
}

FsmActionResult LifecycleFsm::openGuideMenu() {
  if (!session_.has_value() ||
      (state_ != LifecycleState::kRunning && state_ != LifecycleState::kPaused)) {
    if (isTransitioningState(state_)) {
      return FsmActionResult::failure(error_codes::kBusy,
                                      "Lifecycle transition in progress");
    }
    return FsmActionResult::failure(error_codes::kInvalidState,
                                    "No active session for Guide menu");
  }

  const GuideAction action = session_->spec.guide_action;
  if (action == GuideAction::kClose || action == GuideAction::kDisconnect) {
    return closeActive();
  }

  // If QuickMenu is open, dismiss it visually while keeping input isolation.
  const bool came_from_quick_menu = quick_menu_open_;
  if (quick_menu_open_) {
    (void)compositor_.hideQuickMenu();
    quick_menu_open_ = false;
  }

  const std::string title = session_->title;
  guide_state_ = GuideState::kAcquiring;
  emitSnapshotIfChanged();

  std::string iso_err;
  if (!ensureIsolationAcquired(iso_err)) {
    guide_state_ = GuideState::kError;
    emitError(LifecycleErrorKind::kGuideUnavailable, title,
              iso_err.empty() ? "Failed to acquire input isolation" : iso_err);
    emitSignal(ControllerSignal::kError);
    emitSnapshotIfChanged();
    return FsmActionResult::failure(error_codes::kIoError,
                                    iso_err.empty()
                                        ? "Failed to acquire input isolation"
                                        : iso_err);
  }

  // Only pause pausable applications configured with pauseMenu.
  const bool should_pause =
      (session_->spec.profile == LaunchProfile::kPausable) &&
      (action == GuideAction::kPauseMenu);

  if (should_pause && state_ == LifecycleState::kRunning) {
    (void)transitionTo(LifecycleState::kPausing);
    emitSnapshotIfChanged();

    if (!process_.pause(session_->scope)) {
      (void)transitionTo(LifecycleState::kFailed);
      guide_state_ = GuideState::kError;
      overlay_mode_ = OverlayMode::kNone;
      if (!came_from_quick_menu) {
        releaseIsolationIfHeld();
      }
      emitError(LifecycleErrorKind::kPauseFailed, title,
                "Failed to pause application process");
      emitSignal(ControllerSignal::kError);
      emitSnapshotIfChanged();
      return FsmActionResult::failure(error_codes::kIoError,
                                      "Failed to pause application process");
    }

    (void)transitionTo(LifecycleState::kPaused);
  }

  if (!compositor_.showOverlay()) {
    guide_state_ = GuideState::kError;
    overlay_mode_ = OverlayMode::kNone;
    emitError(LifecycleErrorKind::kGuideUnavailable, title,
              "Compositor failed to show Guide overlay");
    emitSignal(ControllerSignal::kError);
    emitSnapshotIfChanged();
    return FsmActionResult::failure(error_codes::kIoError,
                                    "Compositor failed to show Guide overlay");
  }

  overlay_mode_ = OverlayMode::kGuide;
  guide_state_ = GuideState::kOpen;
  application_in_front_ = true;
  emitSignal(ControllerSignal::kGuideMenu);
  emitSnapshotIfChanged();
  return FsmActionResult::success();
}

FsmActionResult LifecycleFsm::retainAtLauncher() {
  if (!session_.has_value() ||
      (state_ != LifecycleState::kPaused && state_ != LifecycleState::kRunning)) {
    return FsmActionResult::failure(error_codes::kInvalidState,
                                    "No active session to retain");
  }

  if (quick_menu_open_) {
    (void)compositor_.hideQuickMenu();
    quick_menu_open_ = false;
  }
  (void)compositor_.hideOverlay();

  if (!compositor_.focusLauncher()) {
    emitError(LifecycleErrorKind::kRetainFailed, session_->title,
              "Failed to focus launcher while retaining session");
    emitSignal(ControllerSignal::kError);
    return FsmActionResult::failure(error_codes::kIoError,
                                    "Failed to focus launcher");
  }

  // Keep isolation held while retaining session on Home (§6.12 bis).
  overlay_mode_ = OverlayMode::kNone;
  guide_state_ = GuideState::kRetained;
  application_in_front_ = false;
  emitSignal(ControllerSignal::kPausedOverlay);
  emitSnapshotIfChanged();
  return FsmActionResult::success();
}

FsmActionResult LifecycleFsm::returnToSession() {
  if (!session_.has_value() ||
      (state_ != LifecycleState::kPaused && state_ != LifecycleState::kRunning)) {
    return FsmActionResult::failure(error_codes::kInvalidState,
                                    "No active session to return to");
  }

  const std::string title = session_->title;
  guide_state_ = GuideState::kReturning;
  emitSnapshotIfChanged();

  if (quick_menu_open_) {
    (void)compositor_.hideQuickMenu();
    quick_menu_open_ = false;
  }
  (void)compositor_.hideOverlay();

  if (state_ == LifecycleState::kPaused) {
    (void)transitionTo(LifecycleState::kResuming);
    emitSnapshotIfChanged();

    if (!process_.resume(session_->scope)) {
      (void)transitionTo(LifecycleState::kFailed);
      guide_state_ = GuideState::kError;
      overlay_mode_ = OverlayMode::kNone;
      emitError(LifecycleErrorKind::kReturnFailed, title,
                "Failed to resume application process");
      emitSignal(ControllerSignal::kError);
      emitSnapshotIfChanged();
      return FsmActionResult::failure(error_codes::kIoError,
                                      "Failed to resume application process");
    }

    (void)transitionTo(LifecycleState::kRunning);
  }

  if (!compositor_.focusApplication(session_->id, session_->scope.pid,
                                    session_->spec.fullscreen)) {
    guide_state_ = GuideState::kError;
    overlay_mode_ = OverlayMode::kNone;
    emitError(LifecycleErrorKind::kReturnFailed, title,
              "Failed to focus application window");
    emitSignal(ControllerSignal::kError);
    emitSnapshotIfChanged();
    return FsmActionResult::failure(error_codes::kIoError,
                                    "Failed to focus application window");
  }

  overlay_mode_ = OverlayMode::kNone;
  guide_state_ = GuideState::kClosed;
  application_in_front_ = true;
  releaseIsolationIfHeld();
  emitSnapshotIfChanged();
  return FsmActionResult::success();
}

FsmActionResult LifecycleFsm::openQuickMenu() {
  if (quick_menu_open_) {
    return FsmActionResult::success();
  }

  std::string iso_err;
  if (!ensureIsolationAcquired(iso_err)) {
    const std::string title = session_.has_value() ? session_->title : "";
    emitError(LifecycleErrorKind::kQuickMenuUnavailable, title,
              iso_err.empty() ? "Failed to acquire input isolation" : iso_err);
    emitSignal(ControllerSignal::kError);
    emitSnapshotIfChanged();
    return FsmActionResult::failure(error_codes::kIoError,
                                    iso_err.empty()
                                        ? "Failed to acquire input isolation"
                                        : iso_err);
  }

  if (!compositor_.showQuickMenu()) {
    // Only release isolation if Guide doesn't own it.
    if (guide_state_ != GuideState::kOpen &&
        guide_state_ != GuideState::kRetained) {
      releaseIsolationIfHeld();
    }
    const std::string title = session_.has_value() ? session_->title : "";
    emitError(LifecycleErrorKind::kQuickMenuUnavailable, title,
              "Compositor failed to show QuickMenu");
    emitSignal(ControllerSignal::kError);
    emitSnapshotIfChanged();
    return FsmActionResult::failure(error_codes::kIoError,
                                    "Compositor failed to show QuickMenu");
  }

  // QuickMenu never pauses the active application.
  quick_menu_open_ = true;
  overlay_mode_ = OverlayMode::kQuickMenu;
  emitSnapshotIfChanged();
  return FsmActionResult::success();
}

FsmActionResult LifecycleFsm::closeQuickMenu() {
  if (!quick_menu_open_) {
    return FsmActionResult::success();
  }

  if (!compositor_.hideQuickMenu()) {
    const std::string title = session_.has_value() ? session_->title : "";
    emitError(LifecycleErrorKind::kQuickMenuStuck, title,
              "Compositor failed to hide QuickMenu");
    return FsmActionResult::failure(error_codes::kIoError,
                                    "Compositor failed to hide QuickMenu");
  }

  quick_menu_open_ = false;
  if (guide_state_ == GuideState::kOpen) {
    // Return to Guide menu while keeping isolation held (§6.12 bis).
    overlay_mode_ = OverlayMode::kGuide;
  } else {
    overlay_mode_ = OverlayMode::kNone;
    if (guide_state_ != GuideState::kRetained) {
      releaseIsolationIfHeld();
    }
  }
  emitSnapshotIfChanged();
  return FsmActionResult::success();
}

FsmActionResult LifecycleFsm::closeActive() {
  if (!session_.has_value() ||
      (state_ == LifecycleState::kStopped || state_ == LifecycleState::kFailed)) {
    return FsmActionResult::failure(error_codes::kNotFound,
                                    "No active session to close");
  }

  if (state_ == LifecycleState::kPausing ||
      state_ == LifecycleState::kResuming) {
    return FsmActionResult::failure(error_codes::kBusy,
                                    "Lifecycle transition in progress");
  }

  const std::string title = session_->title;
  if (quick_menu_open_) {
    (void)compositor_.hideQuickMenu();
    quick_menu_open_ = false;
  }
  (void)compositor_.hideOverlay();

  if (state_ != LifecycleState::kStopping) {
    (void)transitionTo(LifecycleState::kStopping);
  }
  launching_ = false;
  emitSnapshotIfChanged();

  const bool terminated =
      process_.terminate(session_->scope, options_.close_timeout_ms);
  if (!terminated) {
    emitError(LifecycleErrorKind::kCloseFailed, title,
              "Process group did not terminate cleanly");
    (void)transitionTo(LifecycleState::kFailed);
    releaseIsolationIfHeld();
    clearSessionAndResetToStopped(true, false);
    emitSnapshotIfChanged();
    return FsmActionResult::failure(error_codes::kTimeout,
                                    "Process group did not terminate cleanly");
  }

  releaseIsolationIfHeld();
  clearSessionAndResetToStopped(true, true);
  emitSnapshotIfChanged();
  return FsmActionResult::success();
}

void LifecycleFsm::onProcessExited(pid_t pid, int exit_code, int term_signal) {
  if (!session_.has_value() || session_->scope.pid != pid) {
    return;
  }

  if (state_ == LifecycleState::kStopping) {
    // Termination is already orchestrated by closeActive/cancelPendingLaunch.
    return;
  }

  const std::string title = session_->title;
  const bool was_paused =
      (state_ == LifecycleState::kPaused || state_ == LifecycleState::kPausing);

  if (quick_menu_open_) {
    (void)compositor_.hideQuickMenu();
    quick_menu_open_ = false;
  }
  (void)compositor_.hideOverlay();

  releaseIsolationIfHeld();

  const std::string detail =
      term_signal > 0
          ? ("Process terminated by signal " + std::to_string(term_signal))
          : ("Process exited with code " + std::to_string(exit_code));

  if (was_paused) {
    emitError(LifecycleErrorKind::kPausedSessionLost, title, detail);
  } else {
    emitError(LifecycleErrorKind::kAppStopped, title, detail);
  }

  clearSessionAndResetToStopped(true, true);
  emitSnapshotIfChanged();
}

}  // namespace switch_launcher::daemon
