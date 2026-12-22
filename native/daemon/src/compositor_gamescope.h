#pragma once

#include <cstddef>
#include <cstdint>
#include <optional>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

#include "compositor_backend.h"

struct _XDisplay;

namespace switch_launcher::daemon {

// Gamescope appid range reserved for the launcher and non-Steam windows:
// real Steam appids are small integers, non-Steam shortcuts have bit 31 set
// (>= 0x80000000), so 0x7F000000..0x7FFFFFFF cannot collide.
inline constexpr uint32_t kLauncherAppId = 0x7F000000u;
inline constexpr uint32_t kLastAppId = 0x7FFFFFFFu;

// Pure, testable allocator mapping qualified window ids <-> gamescope appids.
class GamescopeAppIdAllocator {
 public:
  explicit GamescopeAppIdAllocator(uint32_t next = kLauncherAppId + 1) noexcept
      : next_(normalizeCandidate(next)) {}

  // Qualifies a 32-bit X11 window id with its XWayland session index so
  // multiple XWayland servers (STEAM_MULTIPLE_XWAYLANDS=1) do not collide.
  static constexpr int64_t qualify(int session, uint32_t xid) noexcept {
    return static_cast<int64_t>(
        (static_cast<uint64_t>(static_cast<uint32_t>(session)) << 32) | xid);
  }

  static constexpr int sessionOf(int64_t qualified_id) noexcept {
    return static_cast<int>(static_cast<uint64_t>(qualified_id) >> 32);
  }

  static constexpr uint32_t xidOf(int64_t qualified_id) noexcept {
    return static_cast<uint32_t>(static_cast<uint64_t>(qualified_id) &
                                 0xFFFFFFFFull);
  }

  // Returns the next free appid in [kLauncherAppId + 1, kLastAppId].
  // The returned id is not reserved until assign() is called.
  std::optional<uint32_t> allocate();

  void assign(int64_t window_id, uint32_t app_id);
  std::optional<uint32_t> get(int64_t window_id) const;
  void remove(int64_t window_id);

  // Returns the most recently assigned window carrying app_id, if any.
  std::optional<int64_t> windowOf(uint32_t app_id) const;

  size_t size() const noexcept { return entries_.size(); }
  void clear() noexcept;

 private:
  static constexpr uint32_t normalizeCandidate(uint32_t candidate) noexcept {
    if (candidate <= kLauncherAppId || candidate > kLastAppId) {
      return kLauncherAppId + 1;
    }
    return candidate;
  }

  uint32_t next_;
  std::vector<std::pair<int64_t, uint32_t>> entries_;
};

struct GamescopeConfig {
  // Empty string uses $DISPLAY.
  std::string primary_display;
  // Additional XWayland displays (e.g. STEAM_MULTIPLE_XWAYLANDS=1).
  std::vector<std::string> application_displays;
  int launcher_pid = 0;
};

// Gamescope compositor backend backed by libX11.
// Exposes X11 ConnectionNumber(dpy) fds for epoll integration.
class GamescopeCompositorBackend final : public CompositorBackend {
 public:
  explicit GamescopeCompositorBackend(GamescopeConfig config = {});
  ~GamescopeCompositorBackend() override;

  GamescopeCompositorBackend(const GamescopeCompositorBackend&) = delete;
  GamescopeCompositorBackend& operator=(const GamescopeCompositorBackend&) =
      delete;

  bool connect() override;
  void close() override;

  std::optional<CompositorWindow> findWindow(
      const std::unordered_set<int>& pids) override;
  bool presentApplication(int64_t window_id, bool fullscreen) override;
  bool adoptApplicationWindow(int64_t window_id) override;
  bool showApplication(std::optional<int64_t> window_id) override;
  bool showLauncher() override;
  bool wakeDisplay() override;

  std::vector<int> pollFds() const override;
  void dispatchEvents(const WindowEventCallback& on_event) override;

 private:
  struct Session {
    _XDisplay* display = nullptr;
    unsigned long root = 0;
    unsigned long atom_baselayer = 0;
    unsigned long atom_focused_window = 0;
    unsigned long atom_steam_game = 0;
    unsigned long atom_steam_overlay = 0;
    unsigned long atom_net_wm_pid = 0;
  };

  bool openSession(const std::string& display_name, Session& out);
  Session* sessionFor(int64_t qualified_id);
  const Session* sessionFor(int64_t qualified_id) const;

  std::optional<std::vector<uint32_t>> readCardinals(
      const Session& session,
      unsigned long xid,
      unsigned long atom) const;
  bool writeCardinals(const Session& session,
                      unsigned long xid,
                      unsigned long atom,
                      const std::vector<uint32_t>& values) const;
  std::vector<unsigned long> listChildren(const Session& session) const;
  std::optional<int> readPid(const Session& session, unsigned long xid) const;
  std::optional<uint32_t> ensureAppId(int64_t qualified_id);
  bool setBaseLayer(uint32_t app_id);

  std::optional<CompositorWindowEvent> handleOpened(int64_t qualified_id);
  std::optional<CompositorWindowEvent> handleDestroyed(int64_t qualified_id);
  std::optional<CompositorWindowEvent> handleRootProperty(
      int session_index,
      unsigned long atom);

  GamescopeConfig config_;
  std::vector<Session> sessions_;
  GamescopeAppIdAllocator app_ids_;
  std::unordered_map<int64_t, int> known_pids_;
  std::unordered_set<int64_t> announced_;

  std::optional<int64_t> current_app_window_;
  std::optional<int> current_app_pid_;
  std::optional<uint32_t> current_app_id_;
};

}  // namespace switch_launcher::daemon
