#pragma once

#include <cstdint>
#include <functional>
#include <optional>
#include <string>
#include <unordered_set>
#include <vector>

namespace switch_launcher::daemon {

struct CompositorWindow {
  int64_t id = 0;
  std::optional<int> pid;
  std::string app_id;
  std::string wm_class;

  bool operator==(const CompositorWindow&) const = default;
};

enum class WindowChange {
  kOpened,
  kClosed,
  kFocused,
};

struct CompositorWindowEvent {
  WindowChange change = WindowChange::kOpened;
  CompositorWindow window;

  bool operator==(const CompositorWindowEvent&) const = default;
};

using WindowEventCallback = std::function<void(const CompositorWindowEvent&)>;

// Abstract compositor backend integrated into the daemon epoll loop.
class CompositorBackend {
 public:
  virtual ~CompositorBackend() = default;

  virtual bool connect() = 0;
  virtual void close() = 0;

  virtual std::optional<CompositorWindow> findWindow(
      const std::unordered_set<int>& pids) = 0;
  virtual bool presentApplication(int64_t window_id, bool fullscreen) = 0;
  virtual bool adoptApplicationWindow(int64_t window_id) = 0;
  virtual bool showApplication(std::optional<int64_t> window_id) = 0;
  virtual bool showLauncher() = 0;
  virtual bool wakeDisplay() = 0;

  virtual std::vector<int> pollFds() const = 0;
  virtual void dispatchEvents(const WindowEventCallback& on_event) = 0;
};

}  // namespace switch_launcher::daemon
