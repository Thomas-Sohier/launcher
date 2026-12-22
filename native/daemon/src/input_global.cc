#include "input_global.h"

#include <dirent.h>
#include <fcntl.h>
#include <linux/input.h>
#include <sys/inotify.h>
#include <sys/ioctl.h>
#include <unistd.h>

#include <algorithm>
#include <array>
#include <cctype>
#include <cerrno>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <string>
#include <string_view>

namespace switch_launcher::daemon {

namespace {

constexpr const char* kDevInputDir = "/dev/input";
constexpr const char* kSysInputDir = "/sys/class/input";
constexpr size_t kKeyBitmapBytes = (KEY_MAX + 7) / 8 + 1;

constexpr uint32_t makeInputId(uint16_t device_id, uint16_t code) noexcept {
  return (static_cast<uint32_t>(device_id) << 16) | code;
}

std::string toLowerAscii(std::string_view input) {
  std::string out;
  out.reserve(input.size());
  for (char ch : input) {
    out.push_back(
        static_cast<char>(std::tolower(static_cast<unsigned char>(ch))));
  }
  return out;
}

bool isGamepadName(std::string_view name) {
  const std::string lower = toLowerAscii(name);
  static constexpr std::array<std::string_view, 14> kKeywords = {
      "joystick",  "gamepad",       "controller",    "xbox",
      "x-box",     "dualshock",     "dualsense",     "wireless controller",
      "pro controller", "joy-con",  "8bitdo",        "stadia",
      "steam deck", "legion",
  };
  for (std::string_view kw : kKeywords) {
    if (lower.find(kw) != std::string::npos) {
      return true;
    }
  }
  return false;
}

std::string readDeviceName(const std::string& event_node, int fd) {
  std::ifstream name_file(std::string(kSysInputDir) + "/" + event_node +
                          "/device/name");
  if (name_file.is_open()) {
    std::string line;
    if (std::getline(name_file, line) && !line.empty()) {
      return line;
    }
  }
  char buf[256] = {};
  if (::ioctl(fd, EVIOCGNAME(sizeof(buf) - 1), buf) >= 0 && buf[0] != '\0') {
    return std::string(buf);
  }
  return event_node;
}

int normalizeStick(int32_t raw, int32_t deadzone) noexcept {
  if (raw < -deadzone) {
    return -1;
  }
  if (raw > deadzone) {
    return 1;
  }
  return 0;
}

std::optional<DaemonNavKey> evKeyToNav(uint16_t code) noexcept {
  switch (code) {
    case BTN_SOUTH:
      return DaemonNavKey::kA;
    case BTN_EAST:
      return DaemonNavKey::kB;
    case BTN_WEST:
      return DaemonNavKey::kX;
    case BTN_NORTH:
      return DaemonNavKey::kY;
    case BTN_TL:
      return DaemonNavKey::kL;
    case BTN_TR:
      return DaemonNavKey::kR;
    case BTN_START:
      return DaemonNavKey::kPlus;
    case BTN_SELECT:
      return DaemonNavKey::kMinus;
    case BTN_DPAD_UP:
      return DaemonNavKey::kUp;
    case BTN_DPAD_DOWN:
      return DaemonNavKey::kDown;
    case BTN_DPAD_LEFT:
      return DaemonNavKey::kLeft;
    case BTN_DPAD_RIGHT:
      return DaemonNavKey::kRight;
    case KEY_VOLUMEUP:
      return DaemonNavKey::kVolumeUp;
    case KEY_VOLUMEDOWN:
      return DaemonNavKey::kVolumeDown;
    case KEY_POWER:
      return DaemonNavKey::kPower;
    default:
      return std::nullopt;
  }
}

bool isAxisNeutral(const input_absinfo& info) noexcept {
  if (info.minimum < 0 && info.maximum > 0) {
    const int64_t center =
        (static_cast<int64_t>(info.minimum) + info.maximum) / 2;
    int64_t tolerance =
        (static_cast<int64_t>(info.maximum) - info.minimum) / 20;
    if (tolerance < 1) {
      tolerance = 1;
    } else if (tolerance > 4096) {
      tolerance = 4096;
    }
    return std::llabs(static_cast<int64_t>(info.value) - center) <= tolerance;
  }
  return info.value == info.minimum;
}

}  // namespace

std::string_view daemonNavKeyName(DaemonNavKey key) noexcept {
  switch (key) {
    case DaemonNavKey::kUp:
      return "up";
    case DaemonNavKey::kDown:
      return "down";
    case DaemonNavKey::kLeft:
      return "left";
    case DaemonNavKey::kRight:
      return "right";
    case DaemonNavKey::kA:
      return "a";
    case DaemonNavKey::kB:
      return "b";
    case DaemonNavKey::kX:
      return "x";
    case DaemonNavKey::kY:
      return "y";
    case DaemonNavKey::kL:
      return "l";
    case DaemonNavKey::kR:
      return "r";
    case DaemonNavKey::kPlus:
      return "plus";
    case DaemonNavKey::kMinus:
      return "minus";
    case DaemonNavKey::kQuickMenu:
      return "quickMenu";
    case DaemonNavKey::kVolumeUp:
      return "volumeUp";
    case DaemonNavKey::kVolumeDown:
      return "volumeDown";
    case DaemonNavKey::kPower:
      return "power";
  }
  return "unknown";
}

void InputIsolationController::setKeyState(uint32_t key_id, bool is_down) {
  if (is_down) {
    active_keys_.insert(key_id);
  } else {
    active_keys_.erase(key_id);
  }
}

void InputIsolationController::setAxisState(uint32_t axis_id,
                                            int32_t normalized_value) {
  if (normalized_value == 0) {
    active_axes_.erase(axis_id);
  } else {
    active_axes_[axis_id] = normalized_value;
  }
}

void InputIsolationController::resetActiveInputs() noexcept {
  active_keys_.clear();
  active_axes_.clear();
}

InputIsolationResult InputIsolationController::beginAcquire() {
  if (state_ != InputIsolationState::kReleased) {
    return InputIsolationResult{
        .ok = false,
        .generation = generation_,
        .reason = "isolation transition or grab already active",
    };
  }
  state_ = InputIsolationState::kAcquiring;
  return InputIsolationResult{
      .ok = true,
      .generation = generation_,
      .reason = {},
  };
}

InputIsolationResult InputIsolationController::completeAcquire(
    bool force_fail,
    std::string_view fail_reason) {
  if (state_ != InputIsolationState::kAcquiring) {
    return InputIsolationResult{
        .ok = false,
        .generation = generation_,
        .reason = "not acquiring isolation",
    };
  }
  if (force_fail) {
    state_ = InputIsolationState::kReleased;
    return InputIsolationResult{
        .ok = false,
        .generation = generation_,
        .reason = fail_reason.empty() ? "acquire failed"
                                      : std::string(fail_reason),
    };
  }
  if (!isNeutral()) {
    return InputIsolationResult{
        .ok = false,
        .generation = generation_,
        .reason = "waiting for neutral input state",
    };
  }
  ++generation_;
  state_ = InputIsolationState::kAcquired;
  return InputIsolationResult{
      .ok = true,
      .generation = generation_,
      .reason = {},
  };
}

InputIsolationResult InputIsolationController::beginRelease(
    uint64_t expected_generation) {
  if (expected_generation != generation_) {
    return InputIsolationResult{
        .ok = false,
        .generation = generation_,
        .reason = "stale isolation generation",
    };
  }
  if (state_ != InputIsolationState::kAcquired) {
    return InputIsolationResult{
        .ok = false,
        .generation = generation_,
        .reason = "isolation is not acquired",
    };
  }
  state_ = InputIsolationState::kReleasing;
  return InputIsolationResult{
      .ok = true,
      .generation = generation_,
      .reason = {},
  };
}

InputIsolationResult InputIsolationController::completeRelease(
    bool force_fail,
    std::string_view fail_reason) {
  if (state_ != InputIsolationState::kReleasing) {
    return InputIsolationResult{
        .ok = false,
        .generation = generation_,
        .reason = "not releasing isolation",
    };
  }
  if (force_fail) {
    state_ = InputIsolationState::kAcquired;
    return InputIsolationResult{
        .ok = false,
        .generation = generation_,
        .reason = fail_reason.empty() ? "release failed"
                                      : std::string(fail_reason),
    };
  }
  if (!isNeutral()) {
    return InputIsolationResult{
        .ok = false,
        .generation = generation_,
        .reason = "waiting for neutral input state",
    };
  }
  state_ = InputIsolationState::kReleased;
  return InputIsolationResult{
      .ok = true,
      .generation = generation_,
      .reason = {},
  };
}

std::optional<DaemonNavEvent> InputIsolationController::routeNavEvent(
    const DaemonNavEvent& event) const noexcept {
  if (!frontend_active_) {
    return std::nullopt;
  }
  return event;
}

bool InputIsolationController::dispatchNavEvent(
    const DaemonNavEvent& event,
    const std::function<void(const DaemonNavEvent&)>& emit) const {
  auto routed = routeNavEvent(event);
  if (!routed.has_value()) {
    return false;
  }
  if (emit) {
    emit(*routed);
  }
  return true;
}

EvdevInputBackend::EvdevInputBackend(EvdevInputConfig config)
    : config_(config) {}

EvdevInputBackend::~EvdevInputBackend() {
  stop();
}

bool EvdevInputBackend::start() {
  if (inotify_fd_ >= 0) {
    return true;
  }
  inotify_fd_ = ::inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
  if (inotify_fd_ >= 0) {
    inotify_wd_ = ::inotify_add_watch(
        inotify_fd_, kDevInputDir,
        IN_CREATE | IN_DELETE | IN_ATTRIB | IN_MOVED_TO);
  }
  rescanDevices();
  return inotify_fd_ >= 0 || !devices_.empty();
}

void EvdevInputBackend::stop() {
  ungrabAllDevices();
  for (auto& device : devices_) {
    closeDevice(device);
  }
  devices_.clear();
  isolation_.resetActiveInputs();
  if (inotify_fd_ >= 0) {
    if (inotify_wd_ >= 0) {
      ::inotify_rm_watch(inotify_fd_, inotify_wd_);
      inotify_wd_ = -1;
    }
    ::close(inotify_fd_);
    inotify_fd_ = -1;
  }
}

void EvdevInputBackend::openDevice(const std::string& path) {
  for (const auto& existing : devices_) {
    if (existing.path == path) {
      return;
    }
  }
  const int fd = ::open(path.c_str(), O_RDONLY | O_NONBLOCK | O_CLOEXEC);
  if (fd < 0) {
    return;
  }

  const size_t slash = path.find_last_of('/');
  const std::string node =
      slash == std::string::npos ? path : path.substr(slash + 1);

  Device dev;
  dev.id = next_device_id_++;
  dev.fd = fd;
  dev.path = path;
  dev.name = readDeviceName(node, fd);
  dev.is_gamepad = isGamepadName(dev.name);

  refreshKernelNeutralState(dev);

  if (isolation_.state() == InputIsolationState::kAcquired) {
    setDeviceGrab(dev, true);
  }

  devices_.push_back(std::move(dev));
}

void EvdevInputBackend::closeDevice(Device& device) {
  if (device.fd >= 0) {
    if (device.grabbed) {
      setDeviceGrab(device, false);
    }
    ::close(device.fd);
    device.fd = -1;
  }
}

void EvdevInputBackend::rescanDevices() {
  DIR* dir = ::opendir(kDevInputDir);
  if (dir == nullptr) {
    return;
  }

  std::unordered_set<std::string> found_paths;
  while (dirent* entry = ::readdir(dir)) {
    const std::string_view name(entry->d_name);
    if (name.rfind("event", 0) != 0) {
      continue;
    }
    std::string full_path = std::string(kDevInputDir) + "/";
    full_path.append(name);
    found_paths.insert(full_path);
    openDevice(full_path);
  }
  ::closedir(dir);

  // Drop devices that disappeared from /dev/input.
  for (auto it = devices_.begin(); it != devices_.end();) {
    if (!found_paths.contains(it->path)) {
      closeDevice(*it);
      it = devices_.erase(it);
    } else {
      ++it;
    }
  }
}

void EvdevInputBackend::refreshKernelNeutralState(Device& device) {
  if (device.fd < 0) {
    return;
  }
  std::array<uint8_t, kKeyBitmapBytes> keys{};
  if (::ioctl(device.fd, EVIOCGKEY(keys.size()), keys.data()) >= 0) {
    for (uint16_t code = 0; code <= KEY_MAX; ++code) {
      const bool pressed = (keys[code >> 3] & (1u << (code & 7u))) != 0;
      isolation_.setKeyState(makeInputId(device.id, code), pressed);
    }
  }

  if (device.is_gamepad) {
    for (uint16_t axis = 0; axis < ABS_CNT; ++axis) {
      input_absinfo info{};
      if (::ioctl(device.fd, EVIOCGABS(axis), &info) < 0) {
        continue;
      }
      isolation_.setAxisState(makeInputId(device.id, axis),
                              isAxisNeutral(info) ? 0 : 1);
    }
  }
}

bool EvdevInputBackend::setDeviceGrab(Device& device, bool grab) {
  if (device.fd < 0) {
    return false;
  }
  const int flag = grab ? 1 : 0;
  if (::ioctl(device.fd, EVIOCGRAB, flag) < 0) {
    return false;
  }
  device.grabbed = grab;
  return true;
}

bool EvdevInputBackend::grabAllDevices() {
  for (auto& device : devices_) {
    if (!device.grabbed && !setDeviceGrab(device, true)) {
      ungrabAllDevices();
      return false;
    }
  }
  return true;
}

void EvdevInputBackend::ungrabAllDevices() {
  for (auto& device : devices_) {
    if (device.grabbed) {
      setDeviceGrab(device, false);
    }
  }
}

void EvdevInputBackend::tryCompleteIsolationTransition() {
  if (isolation_.state() == InputIsolationState::kAcquiring) {
    if (!isolation_.isNeutral()) {
      return;
    }
    if (!grabAllDevices()) {
      isolation_.completeAcquire(true, "EVIOCGRAB failed");
      return;
    }
    isolation_.completeAcquire();
  } else if (isolation_.state() == InputIsolationState::kReleasing) {
    if (!isolation_.isNeutral()) {
      return;
    }
    ungrabAllDevices();
    isolation_.completeRelease();
  }
}

InputIsolationResult EvdevInputBackend::requestAcquireIsolation() {
  auto begin = isolation_.beginAcquire();
  if (!begin.ok) {
    return begin;
  }
  for (auto& device : devices_) {
    refreshKernelNeutralState(device);
  }
  if (!isolation_.isNeutral()) {
    return InputIsolationResult{
        .ok = false,
        .generation = isolation_.generation(),
        .reason = "waiting for neutral input state",
    };
  }
  if (!grabAllDevices()) {
    return isolation_.completeAcquire(true, "EVIOCGRAB failed");
  }
  return isolation_.completeAcquire();
}

InputIsolationResult EvdevInputBackend::requestReleaseIsolation(
    uint64_t expected_generation) {
  auto begin = isolation_.beginRelease(expected_generation);
  if (!begin.ok) {
    return begin;
  }
  for (auto& device : devices_) {
    refreshKernelNeutralState(device);
  }
  if (!isolation_.isNeutral()) {
    return InputIsolationResult{
        .ok = false,
        .generation = isolation_.generation(),
        .reason = "waiting for neutral input state",
    };
  }
  ungrabAllDevices();
  return isolation_.completeRelease();
}

std::vector<int> EvdevInputBackend::pollFds() const {
  std::vector<int> fds;
  fds.reserve(devices_.size() + (inotify_fd_ >= 0 ? 1 : 0));
  if (inotify_fd_ >= 0) {
    fds.push_back(inotify_fd_);
  }
  for (const auto& device : devices_) {
    if (device.fd >= 0) {
      fds.push_back(device.fd);
    }
  }
  return fds;
}

void EvdevInputBackend::emitDiscreteAxis(
    int current,
    int last,
    DaemonNavKey neg,
    DaemonNavKey pos,
    const GlobalInputCallbacks& callbacks) const {
  if (last < 0 && current >= 0) {
    isolation_.dispatchNavEvent({.key = neg, .is_down = false},
                                callbacks.on_nav);
  }
  if (last > 0 && current <= 0) {
    isolation_.dispatchNavEvent({.key = pos, .is_down = false},
                                callbacks.on_nav);
  }
  if (current < 0 && last >= 0) {
    isolation_.dispatchNavEvent({.key = neg, .is_down = true},
                                callbacks.on_nav);
  }
  if (current > 0 && last <= 0) {
    isolation_.dispatchNavEvent({.key = pos, .is_down = true},
                                callbacks.on_nav);
  }
}

void EvdevInputBackend::handleEvent(Device& device,
                                    uint16_t type,
                                    uint16_t code,
                                    int32_t value,
                                    const GlobalInputCallbacks& callbacks) {
  if (type == EV_KEY) {
    // Ignore auto-repeat (value == 2) for isolation state transitions.
    if (value != 2) {
      isolation_.setKeyState(makeInputId(device.id, code), value != 0);
    }
    if (isolation_.state() == InputIsolationState::kAcquiring ||
        isolation_.state() == InputIsolationState::kReleasing) {
      tryCompleteIsolationTransition();
      return;
    }
    if (value == 2) {
      return;
    }
    const bool is_down = value != 0;
    if (code == config_.guide_key_code && callbacks.on_guide) {
      callbacks.on_guide(is_down);
    }
    if (config_.quick_menu_key_code != 0 &&
        code == config_.quick_menu_key_code && callbacks.on_quick_menu) {
      callbacks.on_quick_menu(is_down);
    }
    if (auto nav = evKeyToNav(code); nav.has_value()) {
      isolation_.dispatchNavEvent({.key = *nav, .is_down = is_down},
                                  callbacks.on_nav);
    }
    return;
  }

  if (type == EV_ABS) {
    if (device.is_gamepad) {
      int normalized = 0;
      if (code == ABS_X || code == ABS_Y) {
        normalized = normalizeStick(value, config_.stick_deadzone);
      } else if (code == ABS_HAT0X || code == ABS_HAT0Y) {
        normalized = value;
      }
      isolation_.setAxisState(makeInputId(device.id, code), normalized);
    }
    if (isolation_.state() == InputIsolationState::kAcquiring ||
        isolation_.state() == InputIsolationState::kReleasing) {
      tryCompleteIsolationTransition();
      return;
    }
    switch (code) {
      case ABS_HAT0X:
        emitDiscreteAxis(value, device.last_hat_x, DaemonNavKey::kLeft,
                         DaemonNavKey::kRight, callbacks);
        device.last_hat_x = value;
        break;
      case ABS_HAT0Y:
        emitDiscreteAxis(value, device.last_hat_y, DaemonNavKey::kUp,
                         DaemonNavKey::kDown, callbacks);
        device.last_hat_y = value;
        break;
      case ABS_X: {
        const int cur = normalizeStick(value, config_.stick_deadzone);
        if (cur != device.last_stick_x) {
          emitDiscreteAxis(cur, device.last_stick_x, DaemonNavKey::kLeft,
                           DaemonNavKey::kRight, callbacks);
          device.last_stick_x = cur;
        }
        break;
      }
      case ABS_Y: {
        const int cur = normalizeStick(value, config_.stick_deadzone);
        if (cur != device.last_stick_y) {
          emitDiscreteAxis(cur, device.last_stick_y, DaemonNavKey::kUp,
                           DaemonNavKey::kDown, callbacks);
          device.last_stick_y = cur;
        }
        break;
      }
      default:
        break;
    }
  }
}

void EvdevInputBackend::dispatchEvents(const GlobalInputCallbacks& callbacks) {
  bool hotplug_changed = false;
  if (inotify_fd_ >= 0) {
    alignas(inotify_event) uint8_t buf[4096];
    while (true) {
      const ssize_t n = ::read(inotify_fd_, buf, sizeof(buf));
      if (n > 0) {
        hotplug_changed = true;
        continue;
      }
      if (n < 0 && errno == EINTR) {
        continue;
      }
      break;
    }
  }

  std::vector<std::string> failed_paths;
  for (auto& device : devices_) {
    if (device.fd < 0) {
      continue;
    }
    std::array<input_event, 64> events{};
    while (true) {
      const ssize_t n = ::read(device.fd, events.data(),
                               sizeof(input_event) * events.size());
      if (n > 0) {
        const size_t count = static_cast<size_t>(n) / sizeof(input_event);
        for (size_t i = 0; i < count; ++i) {
          handleEvent(device, events[i].type, events[i].code, events[i].value,
                      callbacks);
        }
        continue;
      }
      if (n == 0) {
        break;
      }
      if (errno == EAGAIN || errno == EWOULDBLOCK) {
        break;
      }
      if (errno == EINTR) {
        continue;
      }
      // ENODEV or read error: schedule cleanup via rescan.
      failed_paths.push_back(device.path);
      break;
    }
  }

  for (const auto& path : failed_paths) {
    for (auto it = devices_.begin(); it != devices_.end(); ++it) {
      if (it->path == path) {
        closeDevice(*it);
        devices_.erase(it);
        break;
      }
    }
  }

  if (hotplug_changed) {
    rescanDevices();
  }
}

}  // namespace switch_launcher::daemon
