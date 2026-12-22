#pragma once

#include "process_cgroup.h"
#include "protocol.h"

#include <sys/types.h>

#include <cstdint>
#include <functional>
#include <optional>
#include <string>

namespace switch_launcher::daemon {

/// Minimal compositor port required by LifecycleFsm (implemented by D2.2
/// Gamescope/Sway backends and mocked in unit tests).
class FsmCompositorPort {
 public:
  virtual ~FsmCompositorPort() = default;

  virtual bool focusApplication(const std::string& app_id,
                                pid_t pid,
                                bool fullscreen) = 0;
  virtual bool focusLauncher() = 0;
  virtual bool showOverlay() = 0;
  virtual bool hideOverlay() = 0;
  virtual bool showQuickMenu() = 0;
  virtual bool hideQuickMenu() = 0;
};

/// Minimal input-isolation port required by LifecycleFsm (implemented by D2.2
/// InputPlumber/evdev backend and mocked in unit tests).
class FsmInputPort {
 public:
  virtual ~FsmInputPort() = default;

  virtual bool acquireIsolation(uint64_t& out_generation,
                                std::string& out_error) = 0;
  virtual bool releaseIsolation(uint64_t generation,
                                uint64_t& out_generation,
                                std::string& out_error) = 0;
};

enum class OverlayMode {
  kNone,
  kGuide,
  kQuickMenu,
};

struct ActiveSession {
  std::string id;
  std::string title;
  ApplicationLaunchSpec spec;
  ProcessScope scope;
  bool window_found = false;
};

struct LifecycleOptions {
  int launch_timeout_ms = 15000;
  int close_timeout_ms = 3000;
  int isolation_timeout_ms = 2000;
  int steam_window_timeout_ms = 45000;
  bool close_steam_after_game = false;

  bool operator==(const LifecycleOptions&) const = default;
};

struct LifecycleCallbacks {
  std::function<void(const LifecycleSnapshot&)> on_snapshot;
  std::function<void(ControllerSignal)> on_signal;
  std::function<void(LifecycleErrorKind,
                     const std::string& title,
                     const std::string& detail)>
      on_error;
};

struct FsmActionResult {
  bool ok = true;
  std::string error_code;
  std::string message;

  static FsmActionResult success() { return {}; }
  static FsmActionResult failure(std::string code, std::string msg) {
    return FsmActionResult{false, std::move(code), std::move(msg)};
  }
};

/// Legal lifecycle state transitions mirroring docs/SPEC.md §6.2 and
/// lib/src/lifecycle/lifecycle_state.dart.
bool isValidTransition(LifecycleState from, LifecycleState to);

/// True while an asynchronous lifecycle transition is in flight.
bool isTransitioningState(LifecycleState state);

/// Daemon-side lifecycle finite-state machine matching docs/SPEC.md §6.2 and
/// §6.12 bis.
class LifecycleFsm {
 public:
  LifecycleFsm(ProcessPort& process,
               FsmCompositorPort& compositor,
               FsmInputPort& input,
               LifecycleCallbacks callbacks = {});

  FsmActionResult launch(const std::string& id,
                         const std::string& title,
                         const ApplicationLaunchSpec& spec);
  FsmActionResult cancelPendingLaunch();
  FsmActionResult onWindowFound();
  FsmActionResult handleGuide();
  FsmActionResult openGuideMenu();
  FsmActionResult retainAtLauncher();
  FsmActionResult returnToSession();
  FsmActionResult openQuickMenu();
  FsmActionResult closeQuickMenu();
  FsmActionResult closeActive();
  void onProcessExited(pid_t pid, int exit_code, int term_signal);
  void onLaunchTimeout();

  void updateOptions(const LifecycleOptions& options);

  LifecycleState state() const { return state_; }
  GuideState guideState() const { return guide_state_; }
  OverlayMode overlayMode() const { return overlay_mode_; }
  InputIsolationState inputIsolationState() const {
    return input_isolation_state_;
  }
  int64_t inputIsolationGeneration() const {
    return static_cast<int64_t>(input_isolation_generation_);
  }
  bool quickMenuOpen() const { return quick_menu_open_; }
  const LifecycleOptions& options() const { return options_; }
  const std::optional<ActiveSession>& activeSession() const {
    return session_;
  }

  LifecycleSnapshot snapshot() const;

 private:
  bool transitionTo(LifecycleState next);
  bool ensureIsolationAcquired(std::string& error_out);
  void releaseIsolationIfHeld();
  void clearSessionAndResetToStopped(bool focus_launcher, bool emit_home);
  void emitSnapshotIfChanged();
  void emitSignal(ControllerSignal signal);
  void emitError(LifecycleErrorKind kind,
                 const std::string& title,
                 const std::string& detail);

  ProcessPort& process_;
  FsmCompositorPort& compositor_;
  FsmInputPort& input_;
  LifecycleCallbacks callbacks_;
  LifecycleOptions options_;

  LifecycleState state_ = LifecycleState::kStopped;
  GuideState guide_state_ = GuideState::kClosed;
  OverlayMode overlay_mode_ = OverlayMode::kNone;
  InputIsolationState input_isolation_state_ = InputIsolationState::kReleased;
  uint64_t input_isolation_generation_ = 0;
  bool isolation_held_ = false;
  bool launching_ = false;
  bool application_in_front_ = false;
  bool quick_menu_open_ = false;

  std::optional<ActiveSession> session_;
  std::optional<LifecycleSnapshot> last_emitted_snapshot_;
};

}  // namespace switch_launcher::daemon
