#include "compositor_gamescope.h"

#include <X11/Xatom.h>
#include <X11/Xlib.h>

#include <algorithm>
#include <cstdint>
#include <optional>
#include <vector>

namespace switch_launcher::daemon {

namespace {

constexpr const char* kBaseLayerProp = "GAMESCOPECTRL_BASELAYER_APPID";
constexpr const char* kFocusedWindowProp = "GAMESCOPE_FOCUSED_WINDOW";
constexpr const char* kSteamGameProp = "STEAM_GAME";
constexpr const char* kSteamOverlayProp = "STEAM_OVERLAY";
constexpr const char* kNetWmPidProp = "_NET_WM_PID";

constexpr long kMaxCardinals = 1024;

// Xlib calls the global error handler synchronously on protocol errors (e.g. a
// window disappearing between CreateNotify/query and XGetWindowProperty).
int ignoreXError(Display* /*display*/, XErrorEvent* /*event*/) {
  return 0;
}

}  // namespace

std::optional<uint32_t> GamescopeAppIdAllocator::allocate() {
  std::unordered_set<uint32_t> in_use;
  in_use.reserve(entries_.size());
  for (const auto& entry : entries_) {
    in_use.insert(entry.second);
  }

  const uint32_t range_size = kLastAppId - kLauncherAppId;
  for (uint32_t i = 0; i < range_size; ++i) {
    const uint32_t candidate = next_;
    next_ = candidate >= kLastAppId ? (kLauncherAppId + 1) : (candidate + 1);
    if (!in_use.contains(candidate)) {
      return candidate;
    }
  }
  return std::nullopt;
}

void GamescopeAppIdAllocator::assign(int64_t window_id, uint32_t app_id) {
  remove(window_id);
  entries_.emplace_back(window_id, app_id);
}

std::optional<uint32_t> GamescopeAppIdAllocator::get(int64_t window_id) const {
  for (auto it = entries_.rbegin(); it != entries_.rend(); ++it) {
    if (it->first == window_id) {
      return it->second;
    }
  }
  return std::nullopt;
}

void GamescopeAppIdAllocator::remove(int64_t window_id) {
  entries_.erase(
      std::remove_if(entries_.begin(), entries_.end(),
                     [window_id](const std::pair<int64_t, uint32_t>& entry) {
                       return entry.first == window_id;
                     }),
      entries_.end());
}

std::optional<int64_t> GamescopeAppIdAllocator::windowOf(
    uint32_t app_id) const {
  for (auto it = entries_.rbegin(); it != entries_.rend(); ++it) {
    if (it->second == app_id) {
      return it->first;
    }
  }
  return std::nullopt;
}

void GamescopeAppIdAllocator::clear() noexcept {
  entries_.clear();
}

GamescopeCompositorBackend::GamescopeCompositorBackend(GamescopeConfig config)
    : config_(std::move(config)) {}

GamescopeCompositorBackend::~GamescopeCompositorBackend() {
  close();
}

bool GamescopeCompositorBackend::openSession(const std::string& display_name,
                                             Session& out) {
  const char* name = display_name.empty() ? nullptr : display_name.c_str();
  Display* dpy = XOpenDisplay(name);
  if (dpy == nullptr) {
    return false;
  }

  out.display = dpy;
  out.root = DefaultRootWindow(dpy);
  out.atom_baselayer = XInternAtom(dpy, kBaseLayerProp, False);
  out.atom_focused_window = XInternAtom(dpy, kFocusedWindowProp, False);
  out.atom_steam_game = XInternAtom(dpy, kSteamGameProp, False);
  out.atom_steam_overlay = XInternAtom(dpy, kSteamOverlayProp, False);
  out.atom_net_wm_pid = XInternAtom(dpy, kNetWmPidProp, False);

  XSelectInput(dpy, out.root, SubstructureNotifyMask | PropertyChangeMask);
  XSync(dpy, False);
  return true;
}

bool GamescopeCompositorBackend::connect() {
  if (!sessions_.empty()) {
    return true;
  }

  XSetErrorHandler(ignoreXError);

  Session primary;
  if (!openSession(config_.primary_display, primary)) {
    return false;
  }
  sessions_.push_back(primary);

  for (const auto& display_name : config_.application_displays) {
    Session secondary;
    if (openSession(display_name, secondary)) {
      sessions_.push_back(secondary);
    }
  }
  return true;
}

void GamescopeCompositorBackend::close() {
  for (auto& session : sessions_) {
    if (session.display != nullptr) {
      XCloseDisplay(session.display);
      session.display = nullptr;
    }
  }
  sessions_.clear();
  app_ids_.clear();
  known_pids_.clear();
  announced_.clear();
  current_app_window_.reset();
  current_app_pid_.reset();
  current_app_id_.reset();
}

GamescopeCompositorBackend::Session* GamescopeCompositorBackend::sessionFor(
    int64_t qualified_id) {
  const int index = GamescopeAppIdAllocator::sessionOf(qualified_id);
  if (index < 0 || static_cast<size_t>(index) >= sessions_.size()) {
    return nullptr;
  }
  return &sessions_[static_cast<size_t>(index)];
}

const GamescopeCompositorBackend::Session*
GamescopeCompositorBackend::sessionFor(int64_t qualified_id) const {
  const int index = GamescopeAppIdAllocator::sessionOf(qualified_id);
  if (index < 0 || static_cast<size_t>(index) >= sessions_.size()) {
    return nullptr;
  }
  return &sessions_[static_cast<size_t>(index)];
}

std::optional<std::vector<uint32_t>> GamescopeCompositorBackend::readCardinals(
    const Session& session,
    unsigned long xid,
    unsigned long atom) const {
  if (session.display == nullptr || atom == None) {
    return std::nullopt;
  }
  Atom actual_type = None;
  int actual_format = 0;
  unsigned long nitems = 0;
  unsigned long bytes_after = 0;
  unsigned char* prop = nullptr;

  const int status = XGetWindowProperty(
      session.display, static_cast<Window>(xid), static_cast<Atom>(atom), 0,
      kMaxCardinals, False, XA_CARDINAL, &actual_type, &actual_format, &nitems,
      &bytes_after, &prop);
  if (status != Success || prop == nullptr) {
    if (prop != nullptr) {
      XFree(prop);
    }
    return std::nullopt;
  }

  std::optional<std::vector<uint32_t>> result;
  if (actual_type == XA_CARDINAL && actual_format == 32) {
    const auto* longs = reinterpret_cast<const unsigned long*>(prop);
    std::vector<uint32_t> values;
    values.reserve(nitems);
    for (unsigned long i = 0; i < nitems; ++i) {
      values.push_back(static_cast<uint32_t>(longs[i]));
    }
    result = std::move(values);
  }
  XFree(prop);
  return result;
}

bool GamescopeCompositorBackend::writeCardinals(
    const Session& session,
    unsigned long xid,
    unsigned long atom,
    const std::vector<uint32_t>& values) const {
  if (session.display == nullptr || atom == None) {
    return false;
  }
  std::vector<unsigned long> longs;
  longs.reserve(values.size());
  for (uint32_t v : values) {
    longs.push_back(static_cast<unsigned long>(v));
  }
  XChangeProperty(session.display, static_cast<Window>(xid),
                  static_cast<Atom>(atom), XA_CARDINAL, 32, PropModeReplace,
                  reinterpret_cast<const unsigned char*>(longs.data()),
                  static_cast<int>(longs.size()));
  XSync(session.display, False);
  return true;
}

std::vector<unsigned long> GamescopeCompositorBackend::listChildren(
    const Session& session) const {
  std::vector<unsigned long> out;
  if (session.display == nullptr) {
    return out;
  }
  Window root_return = None;
  Window parent_return = None;
  Window* children = nullptr;
  unsigned int count = 0;
  const Status ok = XQueryTree(session.display, static_cast<Window>(session.root),
                               &root_return, &parent_return, &children, &count);
  if (ok == 0 || children == nullptr) {
    if (children != nullptr) {
      XFree(children);
    }
    return out;
  }
  out.reserve(count);
  for (unsigned int i = 0; i < count; ++i) {
    out.push_back(static_cast<unsigned long>(children[i]));
  }
  XFree(children);
  return out;
}

std::optional<int> GamescopeCompositorBackend::readPid(
    const Session& session,
    unsigned long xid) const {
  auto values = readCardinals(session, xid, session.atom_net_wm_pid);
  if (!values.has_value() || values->empty()) {
    return std::nullopt;
  }
  return static_cast<int>(values->front());
}

std::optional<uint32_t> GamescopeCompositorBackend::ensureAppId(
    int64_t qualified_id) {
  if (auto known = app_ids_.get(qualified_id); known.has_value()) {
    return known;
  }
  Session* session = sessionFor(qualified_id);
  if (session == nullptr) {
    return std::nullopt;
  }
  const unsigned long xid = GamescopeAppIdAllocator::xidOf(qualified_id);
  if (auto existing = readCardinals(*session, xid, session->atom_steam_game);
      existing.has_value() && !existing->empty()) {
    app_ids_.assign(qualified_id, existing->front());
    return existing->front();
  }
  auto allocated = app_ids_.allocate();
  if (!allocated.has_value()) {
    return std::nullopt;
  }
  if (!writeCardinals(*session, xid, session->atom_steam_game, {*allocated})) {
    return std::nullopt;
  }
  app_ids_.assign(qualified_id, *allocated);
  return allocated;
}

bool GamescopeCompositorBackend::setBaseLayer(uint32_t app_id) {
  if (sessions_.empty()) {
    return false;
  }
  const Session& primary = sessions_.front();
  return writeCardinals(primary, primary.root, primary.atom_baselayer, {app_id});
}

std::optional<CompositorWindow> GamescopeCompositorBackend::findWindow(
    const std::unordered_set<int>& pids) {
  if (pids.empty() || sessions_.empty()) {
    return std::nullopt;
  }
  for (size_t i = 0; i < sessions_.size(); ++i) {
    const auto children = listChildren(sessions_[i]);
    for (unsigned long xid : children) {
      auto pid = readPid(sessions_[i], xid);
      if (!pid.has_value() || !pids.contains(*pid)) {
        continue;
      }
      const int64_t qualified_id = GamescopeAppIdAllocator::qualify(
          static_cast<int>(i), static_cast<uint32_t>(xid));
      known_pids_[qualified_id] = *pid;
      ensureAppId(qualified_id);
      return CompositorWindow{
          .id = qualified_id, .pid = *pid, .app_id = {}, .wm_class = {}};
    }
  }
  return std::nullopt;
}

bool GamescopeCompositorBackend::presentApplication(int64_t window_id,
                                                    bool /*fullscreen*/) {
  auto app_id = ensureAppId(window_id);
  if (!app_id.has_value()) {
    return false;
  }
  current_app_window_ = window_id;
  if (auto it = known_pids_.find(window_id); it != known_pids_.end()) {
    current_app_pid_ = it->second;
  } else {
    current_app_pid_.reset();
  }
  current_app_id_ = *app_id;
  return setBaseLayer(*app_id);
}

bool GamescopeCompositorBackend::adoptApplicationWindow(int64_t window_id) {
  if (!current_app_id_.has_value()) {
    return false;
  }
  Session* session = sessionFor(window_id);
  if (session == nullptr) {
    return false;
  }
  const uint32_t app_id = *current_app_id_;
  if (app_ids_.get(window_id) != app_id) {
    const unsigned long xid = GamescopeAppIdAllocator::xidOf(window_id);
    if (!writeCardinals(*session, xid, session->atom_steam_game, {app_id})) {
      return false;
    }
    app_ids_.assign(window_id, app_id);
  }
  current_app_window_ = window_id;
  return true;
}

bool GamescopeCompositorBackend::showApplication(
    std::optional<int64_t> window_id) {
  const std::optional<int64_t> target =
      window_id.has_value() ? window_id : current_app_window_;
  if (!target.has_value()) {
    return false;
  }
  auto app_id = ensureAppId(*target);
  if (!app_id.has_value()) {
    return false;
  }
  current_app_window_ = *target;
  return setBaseLayer(*app_id);
}

bool GamescopeCompositorBackend::showLauncher() {
  if (sessions_.empty() || config_.launcher_pid <= 0) {
    return false;
  }
  const Session& primary = sessions_.front();
  bool found = false;
  for (unsigned long xid : listChildren(primary)) {
    auto pid = readPid(primary, xid);
    if (!pid.has_value() || *pid != config_.launcher_pid) {
      continue;
    }
    // Never tag the overlay Guide window with the launcher base-layer appid.
    if (readCardinals(primary, xid, primary.atom_steam_overlay).has_value()) {
      continue;
    }
    if (writeCardinals(primary, xid, primary.atom_steam_game,
                       {kLauncherAppId})) {
      found = true;
    }
  }
  if (!found) {
    return false;
  }
  return setBaseLayer(kLauncherAppId);
}

bool GamescopeCompositorBackend::wakeDisplay() {
  return true;
}

std::vector<int> GamescopeCompositorBackend::pollFds() const {
  std::vector<int> fds;
  fds.reserve(sessions_.size());
  for (const auto& session : sessions_) {
    if (session.display != nullptr) {
      fds.push_back(ConnectionNumber(session.display));
    }
  }
  return fds;
}

std::optional<CompositorWindowEvent> GamescopeCompositorBackend::handleOpened(
    int64_t qualified_id) {
  if (announced_.contains(qualified_id)) {
    return std::nullopt;
  }
  Session* session = sessionFor(qualified_id);
  if (session == nullptr) {
    return std::nullopt;
  }
  const unsigned long xid = GamescopeAppIdAllocator::xidOf(qualified_id);
  auto pid = readPid(*session, xid);
  if (!pid.has_value()) {
    return std::nullopt;
  }
  known_pids_[qualified_id] = *pid;
  announced_.insert(qualified_id);

  // Replacement window opened by the currently presented process inherits its
  // appid so Gamescope switches seamlessly from splash to main window.
  if (current_app_id_.has_value() && current_app_pid_.has_value() &&
      *pid == *current_app_pid_ && !app_ids_.get(qualified_id).has_value()) {
    if (writeCardinals(*session, xid, session->atom_steam_game,
                       {*current_app_id_})) {
      app_ids_.assign(qualified_id, *current_app_id_);
      current_app_window_ = qualified_id;
    }
  }

  return CompositorWindowEvent{
      .change = WindowChange::kOpened,
      .window = CompositorWindow{
          .id = qualified_id, .pid = *pid, .app_id = {}, .wm_class = {}},
  };
}

std::optional<CompositorWindowEvent>
GamescopeCompositorBackend::handleDestroyed(int64_t qualified_id) {
  if (announced_.erase(qualified_id) == 0) {
    return std::nullopt;
  }
  app_ids_.remove(qualified_id);
  std::optional<int> pid;
  if (auto it = known_pids_.find(qualified_id); it != known_pids_.end()) {
    pid = it->second;
    known_pids_.erase(it);
  }
  if (current_app_window_ == qualified_id) {
    current_app_window_ =
        current_app_id_.has_value() ? app_ids_.windowOf(*current_app_id_)
                                    : std::nullopt;
  }
  return CompositorWindowEvent{
      .change = WindowChange::kClosed,
      .window = CompositorWindow{
          .id = qualified_id, .pid = pid, .app_id = {}, .wm_class = {}},
  };
}

std::optional<CompositorWindowEvent>
GamescopeCompositorBackend::handleRootProperty(int session_index,
                                               unsigned long atom) {
  if (session_index != 0 || sessions_.empty()) {
    return std::nullopt;
  }
  const Session& primary = sessions_.front();
  if (atom != primary.atom_focused_window) {
    return std::nullopt;
  }
  auto focused = readCardinals(primary, primary.root, primary.atom_focused_window);
  if (!focused.has_value() || focused->empty()) {
    return std::nullopt;
  }
  const uint32_t focused_xid = focused->front();
  std::optional<int64_t> best_match;
  for (const auto& entry : known_pids_) {
    if (GamescopeAppIdAllocator::xidOf(entry.first) == focused_xid) {
      if (!best_match.has_value() || entry.first < *best_match) {
        best_match = entry.first;
      }
    }
  }
  if (!best_match.has_value()) {
    return std::nullopt;
  }
  return CompositorWindowEvent{
      .change = WindowChange::kFocused,
      .window = CompositorWindow{.id = *best_match,
                                 .pid = known_pids_[*best_match],
                                 .app_id = {},
                                 .wm_class = {}},
  };
}

void GamescopeCompositorBackend::dispatchEvents(
    const WindowEventCallback& on_event) {
  for (size_t i = 0; i < sessions_.size(); ++i) {
    Display* dpy = sessions_[i].display;
    if (dpy == nullptr) {
      continue;
    }
    while (XPending(dpy) > 0) {
      XEvent ev{};
      XNextEvent(dpy, &ev);

      std::optional<CompositorWindowEvent> translated;
      switch (ev.type) {
        case CreateNotify: {
          const int64_t id = GamescopeAppIdAllocator::qualify(
              static_cast<int>(i),
              static_cast<uint32_t>(ev.xcreatewindow.window));
          translated = handleOpened(id);
          break;
        }
        case DestroyNotify: {
          const int64_t id = GamescopeAppIdAllocator::qualify(
              static_cast<int>(i),
              static_cast<uint32_t>(ev.xdestroywindow.window));
          translated = handleDestroyed(id);
          break;
        }
        case PropertyNotify: {
          const unsigned long win =
              static_cast<unsigned long>(ev.xproperty.window);
          const unsigned long atom =
              static_cast<unsigned long>(ev.xproperty.atom);
          if (win == sessions_[i].root) {
            translated = handleRootProperty(static_cast<int>(i), atom);
          } else if (atom == sessions_[i].atom_net_wm_pid) {
            const int64_t id = GamescopeAppIdAllocator::qualify(
                static_cast<int>(i), static_cast<uint32_t>(win));
            if (!announced_.contains(id)) {
              translated = handleOpened(id);
            }
          }
          break;
        }
        default:
          break;
      }

      if (translated.has_value() && on_event) {
        on_event(*translated);
      }
    }
  }
}

}  // namespace switch_launcher::daemon
