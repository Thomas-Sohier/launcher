#pragma once

#include <cstdint>
#include <functional>
#include <optional>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#include "protocol.h"

namespace switch_launcher::daemon {

// Navigation keys aligned with NavKey / docs/daemon-ipc.md v1.
enum class DaemonNavKey {
  kUp,
  kDown,
  kLeft,
  kRight,
  kA,
  kB,
  kX,
  kY,
  kL,
  kR,
  kPlus,
  kMinus,
  kQuickMenu,
  kVolumeUp,
  kVolumeDown,
  kPower,
};

// Returns the wire name used in docs/daemon-ipc.md.
std::string_view daemonNavKeyName(DaemonNavKey key) noexcept;

struct DaemonNavEvent {
  DaemonNavKey key = DaemonNavKey::kA;
  bool is_down = false;

  bool operator==(const DaemonNavEvent&) const = default;
};

struct InputIsolationResult {
  bool ok = false;
  uint64_t generation = 0;
  std::string reason;
};

// Pure state machine governing exclusive input isolation and strict frontend
// event gating:
//  - Generation increments monotonically on each successful acquisition.
//  - Acquisition and release only complete once all tracked keys/axes are
//    neutral.
//  - Nav events are forwarded ONLY when frontend_active == true (zero bytes
//    forwarded to the frontend while a game is in the foreground).
class InputIsolationController {
 public:
  InputIsolationState state() const noexcept { return state_; }
  uint64_t generation() const noexcept { return generation_; }

  bool frontendActive() const noexcept { return frontend_active_; }
  void setFrontendActive(bool active) noexcept { frontend_active_ = active; }

  void setKeyState(uint32_t key_id, bool is_down);
  void setAxisState(uint32_t axis_id, int32_t normalized_value);
  void resetActiveInputs() noexcept;

  bool isNeutral() const noexcept {
    return active_keys_.empty() && active_axes_.empty();
  }

  size_t activeKeyCount() const noexcept { return active_keys_.size(); }
  size_t activeAxisCount() const noexcept { return active_axes_.size(); }

  InputIsolationResult beginAcquire();
  InputIsolationResult completeAcquire(bool force_fail = false,
                                       std::string_view fail_reason = {});

  InputIsolationResult beginRelease(uint64_t expected_generation);
  InputIsolationResult completeRelease(bool force_fail = false,
                                       std::string_view fail_reason = {});

  // Returns event ONLY when frontend_active_ is true; otherwise nullopt.
  std::optional<DaemonNavEvent> routeNavEvent(
      const DaemonNavEvent& event) const noexcept;

  // Emits event via callback ONLY when frontend_active_ is true.
  bool dispatchNavEvent(
      const DaemonNavEvent& event,
      const std::function<void(const DaemonNavEvent&)>& emit) const;

 private:
  InputIsolationState state_ = InputIsolationState::kReleased;
  uint64_t generation_ = 0;
  bool frontend_active_ = false;
  std::unordered_set<uint32_t> active_keys_;
  std::unordered_map<uint32_t, int32_t> active_axes_;
};

struct GlobalInputCallbacks {
  std::function<void(const DaemonNavEvent&)> on_nav;
  std::function<void(bool is_down)> on_guide;
  std::function<void(bool is_down)> on_quick_menu;
};

struct EvdevInputConfig {
  // EV_KEY code that triggers the Guide button callback.
  uint16_t guide_key_code = 0x13c;  // BTN_MODE
  // Optional EV_KEY code that triggers the QuickMenu callback (0 = disabled).
  uint16_t quick_menu_key_code = 0;
  // Deadzone applied to ABS_X / ABS_Y left-stick navigation.
  int32_t stick_deadzone = 16000;
};

// Linux evdev global input backend with inotify hotplug on /dev/input and
// EVIOCGRAB exclusive isolation. Exposes all device fds and the inotify fd
// via pollFds() for epoll integration.
class EvdevInputBackend {
 public:
  explicit EvdevInputBackend(EvdevInputConfig config = {});
  ~EvdevInputBackend();

  EvdevInputBackend(const EvdevInputBackend&) = delete;
  EvdevInputBackend& operator=(const EvdevInputBackend&) = delete;

  bool start();
  void stop();

  void setFrontendActive(bool active) noexcept {
    isolation_.setFrontendActive(active);
  }
  bool frontendActive() const noexcept { return isolation_.frontendActive(); }

  InputIsolationState isolationState() const noexcept {
    return isolation_.state();
  }
  uint64_t isolationGeneration() const noexcept {
    return isolation_.generation();
  }

  InputIsolationResult requestAcquireIsolation();
  InputIsolationResult requestReleaseIsolation(uint64_t expected_generation);

  std::vector<int> pollFds() const;
  void dispatchEvents(const GlobalInputCallbacks& callbacks);

  const InputIsolationController& isolation() const noexcept {
    return isolation_;
  }

 private:
  struct Device {
    uint16_t id = 0;
    int fd = -1;
    std::string path;
    std::string name;
    bool is_gamepad = false;
    bool grabbed = false;
    int last_hat_x = 0;
    int last_hat_y = 0;
    int last_stick_x = 0;
    int last_stick_y = 0;
  };

  void rescanDevices();
  void openDevice(const std::string& path);
  void closeDevice(Device& device);
  void refreshKernelNeutralState(Device& device);
  bool setDeviceGrab(Device& device, bool grab);
  bool grabAllDevices();
  void ungrabAllDevices();
  void tryCompleteIsolationTransition();
  void handleEvent(Device& device,
                   uint16_t type,
                   uint16_t code,
                   int32_t value,
                   const GlobalInputCallbacks& callbacks);
  void emitDiscreteAxis(int current,
                        int last,
                        DaemonNavKey neg,
                        DaemonNavKey pos,
                        const GlobalInputCallbacks& callbacks) const;

  EvdevInputConfig config_;
  InputIsolationController isolation_;
  int inotify_fd_ = -1;
  int inotify_wd_ = -1;
  uint16_t next_device_id_ = 1;
  std::vector<Device> devices_;
};

}  // namespace switch_launcher::daemon
