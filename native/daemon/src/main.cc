#include "compositor_gamescope.h"
#include "compositor_sway.h"
#include "input_global.h"
#include "ipc_server.h"
#include "lifecycle_fsm.h"
#include "osd_wayland.h"
#include "process_cgroup.h"
#include "protocol.h"

#include <sys/epoll.h>
#include <sys/signalfd.h>
#include <sys/timerfd.h>
#include <unistd.h>

#include <algorithm>
#include <array>
#include <cerrno>
#include <chrono>
#include <csignal>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace {

using namespace switch_launcher::daemon;

constexpr int kMaxEpollEvents = 32;
constexpr int kExitPollFallbackMs = 250;

enum class CompositorMode {
  kAuto,
  kGamescope,
  kSway,
  kNone,
};

struct DaemonCliOptions {
  std::string socket_path;
  CompositorMode compositor_mode = CompositorMode::kAuto;
  bool no_osd = false;
  bool show_help = false;
};

void printUsage(const char* argv0) {
  std::printf(
      "Usage: %s [options]\n"
      "\n"
      "Options:\n"
      "  --socket <path>                   Unix socket path (default:\n"
      "                                    $SWITCH_LAUNCHER_DAEMON_SOCK or\n"
      "                                    $XDG_RUNTIME_DIR/switch-launcher/daemon.sock)\n"
      "  --compositor <auto|gamescope|sway|none>\n"
      "                                    Compositor backend (default: auto)\n"
      "  --no-osd                          Disable native Wayland SHM OSD\n"
      "  -h, --help                        Show this help message and exit\n",
      argv0);
}

bool parseCompositorMode(std::string_view value, CompositorMode& out) {
  if (value == "auto") {
    out = CompositorMode::kAuto;
    return true;
  }
  if (value == "gamescope") {
    out = CompositorMode::kGamescope;
    return true;
  }
  if (value == "sway") {
    out = CompositorMode::kSway;
    return true;
  }
  if (value == "none") {
    out = CompositorMode::kNone;
    return true;
  }
  return false;
}

bool parseCli(int argc, char* argv[], DaemonCliOptions& out, std::string& error) {
  for (int i = 1; i < argc; ++i) {
    const std::string_view arg(argv[i]);
    if (arg == "-h" || arg == "--help") {
      out.show_help = true;
      return true;
    }
    if (arg == "--no-osd") {
      out.no_osd = true;
      continue;
    }
    if (arg == "--socket") {
      if (i + 1 >= argc) {
        error = "Missing value for --socket";
        return false;
      }
      out.socket_path = argv[++i];
      continue;
    }
    if (arg.starts_with("--socket=")) {
      out.socket_path = std::string(arg.substr(9));
      continue;
    }
    if (arg == "--compositor") {
      if (i + 1 >= argc) {
        error = "Missing value for --compositor";
        return false;
      }
      if (!parseCompositorMode(argv[++i], out.compositor_mode)) {
        error = "Invalid value for --compositor (expected auto|gamescope|sway|none)";
        return false;
      }
      continue;
    }
    if (arg.starts_with("--compositor=")) {
      if (!parseCompositorMode(arg.substr(13), out.compositor_mode)) {
        error = "Invalid value for --compositor (expected auto|gamescope|sway|none)";
        return false;
      }
      continue;
    }
    error = "Unknown option: " + std::string(arg);
    return false;
  }
  return true;
}

int64_t nowUnixMs() noexcept {
  using namespace std::chrono;
  return duration_cast<milliseconds>(system_clock::now().time_since_epoch())
      .count();
}

NavKey toProtocolNavKey(DaemonNavKey key) noexcept {
  switch (key) {
    case DaemonNavKey::kUp: return NavKey::kUp;
    case DaemonNavKey::kDown: return NavKey::kDown;
    case DaemonNavKey::kLeft: return NavKey::kLeft;
    case DaemonNavKey::kRight: return NavKey::kRight;
    case DaemonNavKey::kA: return NavKey::kA;
    case DaemonNavKey::kB: return NavKey::kB;
    case DaemonNavKey::kX: return NavKey::kX;
    case DaemonNavKey::kY: return NavKey::kY;
    case DaemonNavKey::kL: return NavKey::kL;
    case DaemonNavKey::kR: return NavKey::kR;
    case DaemonNavKey::kPlus: return NavKey::kPlus;
    case DaemonNavKey::kMinus: return NavKey::kMinus;
    case DaemonNavKey::kQuickMenu: return NavKey::kQuickMenu;
    case DaemonNavKey::kVolumeUp: return NavKey::kVolumeUp;
    case DaemonNavKey::kVolumeDown: return NavKey::kVolumeDown;
    case DaemonNavKey::kPower: return NavKey::kPower;
  }
  return NavKey::kA;
}

bool envNonEmpty(const char* name) {
  const char* val = std::getenv(name);
  return val != nullptr && val[0] != '\0';
}

bool armOneShotTimer(int fd, int64_t ms) {
  if (fd < 0) return false;
  struct itimerspec spec {};
  if (ms > 0) {
    spec.it_value.tv_sec = static_cast<time_t>(ms / 1000);
    spec.it_value.tv_nsec = static_cast<long>((ms % 1000) * 1000000LL);
  }
  return timerfd_settime(fd, 0, &spec, nullptr) == 0;
}

bool armPeriodicTimer(int fd, int64_t ms) {
  if (fd < 0) return false;
  struct itimerspec spec {};
  if (ms > 0) {
    spec.it_value.tv_sec = static_cast<time_t>(ms / 1000);
    spec.it_value.tv_nsec = static_cast<long>((ms % 1000) * 1000000LL);
    spec.it_interval = spec.it_value;
  }
  return timerfd_settime(fd, 0, &spec, nullptr) == 0;
}

void drainTimerFd(int fd) {
  uint64_t ticks = 0;
  while (read(fd, &ticks, sizeof(ticks)) > 0) {
  }
}

class CompositorBridge final : public FsmCompositorPort {
 public:
  void setBackend(CompositorBackend* backend, std::string name) {
    backend_ = backend;
    name_ = std::move(name);
  }

  const std::string& name() const noexcept { return name_; }
  CompositorBackend* backend() const noexcept { return backend_; }

  std::optional<int64_t> activeWindowId() const noexcept {
    return active_window_id_;
  }
  void setActiveWindowId(std::optional<int64_t> window_id) noexcept {
    active_window_id_ = window_id;
  }

  bool focusApplication(const std::string&, pid_t pid, bool fullscreen) override {
    if (backend_ == nullptr) {
      return true;
    }
    if (!active_window_id_.has_value() && pid > 0) {
      std::unordered_set<int> pids;
      pids.insert(static_cast<int>(pid));
      if (auto win = backend_->findWindow(pids); win.has_value()) {
        active_window_id_ = win->id;
      }
    }
    if (active_window_id_.has_value()) {
      return backend_->presentApplication(*active_window_id_, fullscreen) ||
             backend_->showApplication(active_window_id_);
    }
    return backend_->showApplication(std::nullopt);
  }

  bool focusLauncher() override {
    if (backend_ == nullptr) {
      return true;
    }
    return backend_->showLauncher();
  }

  bool showOverlay() override { return true; }
  bool hideOverlay() override { return true; }
  bool showQuickMenu() override { return true; }
  bool hideQuickMenu() override { return true; }

 private:
  CompositorBackend* backend_ = nullptr;
  std::string name_ = "none";
  std::optional<int64_t> active_window_id_;
};

class InputBridge final : public FsmInputPort {
 public:
  explicit InputBridge(EvdevInputBackend& backend) : backend_(backend) {}

  bool acquireIsolation(uint64_t& out_generation,
                        std::string& out_error) override {
    if (backend_.isolationState() == InputIsolationState::kAcquired) {
      out_generation = backend_.isolationGeneration();
      return true;
    }
    auto res = backend_.requestAcquireIsolation();
    if (!res.ok) {
      // Allow daemon operation without physical evdev devices / permissions.
      out_generation = ++fallback_generation_;
      out_error.clear();
      return true;
    }
    out_generation = res.generation;
    return true;
  }

  bool releaseIsolation(uint64_t generation,
                        uint64_t& out_generation,
                        std::string& out_error) override {
    if (backend_.isolationState() == InputIsolationState::kReleased) {
      out_generation = std::max(generation, fallback_generation_);
      return true;
    }
    auto res = backend_.requestReleaseIsolation(generation);
    if (!res.ok) {
      out_generation = generation;
      out_error.clear();
      return true;
    }
    out_generation = res.generation;
    return true;
  }

 private:
  EvdevInputBackend& backend_;
  uint64_t fallback_generation_ = 0;
};

enum class FdRole {
  kSignal,
  kIpcListen,
  kIpcClient,
  kCompositor,
  kInput,
  kOsd,
  kLaunchTimer,
  kExitPollTimer,
  kChildPidfd,
};

class SwitchDaemonApp {
 public:
  explicit SwitchDaemonApp(const DaemonCliOptions& opts)
      : opts_(opts),
        input_bridge_(input_),
        fsm_(process_, compositor_bridge_, input_bridge_, makeCallbacks()) {}

  ~SwitchDaemonApp() { shutdown(); }

  bool init() {
    if (!setupSignalFd()) {
      return false;
    }

    epoll_fd_ = epoll_create1(EPOLL_CLOEXEC);
    if (epoll_fd_ < 0) {
      std::fprintf(stderr, "switch-launcherd: epoll_create1 failed: %s\n",
                   std::strerror(errno));
      return false;
    }

    launch_timer_fd_ =
        timerfd_create(CLOCK_MONOTONIC, TFD_NONBLOCK | TFD_CLOEXEC);
    exit_poll_timer_fd_ =
        timerfd_create(CLOCK_MONOTONIC, TFD_NONBLOCK | TFD_CLOEXEC);

    addEpollFd(signal_fd_, EPOLLIN, FdRole::kSignal);
    if (launch_timer_fd_ >= 0) {
      addEpollFd(launch_timer_fd_, EPOLLIN, FdRole::kLaunchTimer);
    }
    if (exit_poll_timer_fd_ >= 0) {
      addEpollFd(exit_poll_timer_fd_, EPOLLIN, FdRole::kExitPollTimer);
    }

    initCompositor();
    if (!input_.start()) {
      std::fprintf(stderr,
                   "switch-launcherd: evdev input backend unavailable (continuing)\n");
    }
    input_.setFrontendActive(true);

    if (!opts_.no_osd) {
      if (!osd_.connect()) {
        std::fprintf(stderr,
                     "switch-launcherd: Wayland OSD unavailable (continuing)\n");
      }
    }

    const std::string sock_path = opts_.socket_path.empty()
                                      ? defaultDaemonSocketPath()
                                      : opts_.socket_path;
    ipc_.setCommandHandler(
        [this](int fd, const DaemonCommand& cmd) { handleCommand(fd, cmd); });
    ipc_.setDisconnectHandler(
        [this](int fd) { removeEpollFd(fd); });
    ipc_.setProtocolErrorHandler([this](int fd, const std::string& reason) {
      std::fprintf(stderr, "switch-launcherd: IPC protocol error on fd %d: %s\n",
                   fd, reason.c_str());
    });

    std::string ipc_err;
    if (!ipc_.start(sock_path, ipc_err)) {
      std::fprintf(stderr, "switch-launcherd: failed to start IPC server: %s\n",
                   ipc_err.c_str());
      return false;
    }
    addEpollFd(ipc_.listenFd(), EPOLLIN, FdRole::kIpcListen);

    reconcileDynamicFds();
    std::fprintf(stderr,
                 "switch-launcherd: ready (socket=%s, compositor=%s, osd=%s)\n",
                 ipc_.socketPath().c_str(), compositor_bridge_.name().c_str(),
                 osd_.isConnected() ? "wayland" : "off");
    return true;
  }

  int run() {
    std::array<struct epoll_event, kMaxEpollEvents> events{};
    while (running_) {
      const int n = epoll_wait(epoll_fd_, events.data(), kMaxEpollEvents, -1);
      if (n < 0) {
        if (errno == EINTR) {
          continue;
        }
        std::fprintf(stderr, "switch-launcherd: epoll_wait failed: %s\n",
                     std::strerror(errno));
        return 1;
      }

      bool dispatch_compositor = false;
      bool dispatch_input = false;
      bool dispatch_osd = false;

      for (int i = 0; i < n; ++i) {
        const int fd = events[i].data.fd;
        const uint32_t ev = events[i].events;
        auto it = fd_roles_.find(fd);
        if (it == fd_roles_.end()) {
          continue;
        }
        const FdRole role = it->second;
        switch (role) {
          case FdRole::kSignal:
            handleSignalFd();
            break;
          case FdRole::kIpcListen:
            for (int client_fd : ipc_.acceptPending()) {
              const uint32_t interest =
                  EPOLLIN | (ipc_.wantsWrite(client_fd) ? EPOLLOUT : 0u);
              addEpollFd(client_fd, interest, FdRole::kIpcClient);
            }
            break;
          case FdRole::kIpcClient:
            if (!ipc_.handleClientEvent(fd, ev)) {
              removeEpollFd(fd);
            } else {
              syncClientEpollInterest(fd);
            }
            break;
          case FdRole::kCompositor:
            dispatch_compositor = true;
            break;
          case FdRole::kInput:
            dispatch_input = true;
            break;
          case FdRole::kOsd:
            dispatch_osd = true;
            break;
          case FdRole::kLaunchTimer:
            drainTimerFd(launch_timer_fd_);
            fsm_.onLaunchTimeout();
            syncExitWatchers();
            break;
          case FdRole::kExitPollTimer:
            drainTimerFd(exit_poll_timer_fd_);
            pollActiveProcessExit();
            break;
          case FdRole::kChildPidfd:
            pollActiveProcessExit();
            break;
        }
      }

      if (dispatch_compositor && compositor_ != nullptr) {
        compositor_->dispatchEvents(
            [this](const CompositorWindowEvent& event) {
              handleCompositorEvent(event);
            });
      }
      if (dispatch_input) {
        input_.dispatchEvents(makeInputCallbacks());
      }
      if (dispatch_osd) {
        osd_.dispatchEvents();
      }

      syncAllClientEpollInterests();
      reconcileDynamicFds();
    }
    return 0;
  }

 private:
  LifecycleCallbacks makeCallbacks() {
    LifecycleCallbacks cb;
    cb.on_snapshot = [this](const LifecycleSnapshot& snap) {
      updateFrontendActive(snap);
      if (snap.state != LifecycleState::kStarting) {
        armOneShotTimer(launch_timer_fd_, 0);
      }
      ipc_.broadcast(DaemonEvent::makeSnapshot(snap));
    };
    cb.on_signal = [this](ControllerSignal signal) {
      ipc_.broadcast(DaemonEvent::makeSignal(signal));
    };
    cb.on_error = [this](LifecycleErrorKind kind, const std::string& title,
                         const std::string& detail) {
      ipc_.broadcast(DaemonEvent::makeError(kind, title, detail));
    };
    return cb;
  }

  GlobalInputCallbacks makeInputCallbacks() {
    GlobalInputCallbacks cb;
    cb.on_nav = [this](const DaemonNavEvent& event) {
      ipc_.broadcast(
          DaemonEvent::makeNav(toProtocolNavKey(event.key), event.is_down));
    };
    cb.on_guide = [this](bool is_down) {
      ipc_.broadcast(DaemonEvent::makeGuidePressed(is_down));
    };
    cb.on_quick_menu = [this](bool is_down) {
      ipc_.broadcast(DaemonEvent::makeQuickMenuPressed(is_down));
    };
    return cb;
  }

  void updateFrontendActive(const LifecycleSnapshot& snap) {
    const bool frontend_active = !snap.application_in_front ||
                                 snap.guide_state == GuideState::kOpen ||
                                 snap.guide_state == GuideState::kRetained ||
                                 snap.quick_menu_open;
    input_.setFrontendActive(frontend_active);
  }

  bool setupSignalFd() {
    sigset_t mask;
    sigemptyset(&mask);
    sigaddset(&mask, SIGINT);
    sigaddset(&mask, SIGTERM);
    if (sigprocmask(SIG_BLOCK, &mask, nullptr) != 0) {
      std::fprintf(stderr, "switch-launcherd: sigprocmask failed: %s\n",
                   std::strerror(errno));
      return false;
    }
    signal_fd_ = signalfd(-1, &mask, SFD_NONBLOCK | SFD_CLOEXEC);
    if (signal_fd_ < 0) {
      std::fprintf(stderr, "switch-launcherd: signalfd failed: %s\n",
                   std::strerror(errno));
      return false;
    }
    return true;
  }

  void handleSignalFd() {
    struct signalfd_siginfo info {};
    while (read(signal_fd_, &info, sizeof(info)) == sizeof(info)) {
      if (info.ssi_signo == SIGINT || info.ssi_signo == SIGTERM) {
        running_ = false;
      }
    }
  }

  void initCompositor() {
    CompositorMode mode = opts_.compositor_mode;
    if (mode == CompositorMode::kAuto) {
      if (envNonEmpty("SWAYSOCK")) {
        mode = CompositorMode::kSway;
      } else if (envNonEmpty("GAMESCOPE_WAYLAND_DISPLAY") ||
                 envNonEmpty("DISPLAY")) {
        mode = CompositorMode::kGamescope;
      } else {
        mode = CompositorMode::kNone;
      }
    }

    if (mode == CompositorMode::kSway) {
      auto sway = std::make_unique<SwayCompositorBackend>();
      if (sway->connect()) {
        compositor_ = std::move(sway);
        compositor_bridge_.setBackend(compositor_.get(), "sway");
        return;
      }
      std::fprintf(stderr,
                   "switch-launcherd: Sway backend failed to connect\n");
    } else if (mode == CompositorMode::kGamescope) {
      GamescopeConfig cfg;
      cfg.launcher_pid = static_cast<int>(getpid());
      auto gs = std::make_unique<GamescopeCompositorBackend>(std::move(cfg));
      if (gs->connect()) {
        compositor_ = std::move(gs);
        compositor_bridge_.setBackend(compositor_.get(), "gamescope");
        return;
      }
      std::fprintf(stderr,
                   "switch-launcherd: Gamescope backend failed to connect\n");
    }
    compositor_bridge_.setBackend(nullptr, "none");
  }

  void handleCompositorEvent(const CompositorWindowEvent& event) {
    const auto& session = fsm_.activeSession();
    if (!session.has_value()) {
      return;
    }
    if (event.change == WindowChange::kOpened && event.window.pid.has_value() &&
        *event.window.pid == static_cast<int>(session->scope.pid)) {
      compositor_bridge_.setActiveWindowId(event.window.id);
      if (compositor_ != nullptr) {
        (void)compositor_->adoptApplicationWindow(event.window.id);
      }
      (void)fsm_.onWindowFound();
    } else if (event.change == WindowChange::kClosed &&
               compositor_bridge_.activeWindowId().has_value() &&
               event.window.id == *compositor_bridge_.activeWindowId()) {
      compositor_bridge_.setActiveWindowId(std::nullopt);
    }
  }

  void pollActiveProcessExit() {
    const auto& session = fsm_.activeSession();
    if (!session.has_value()) {
      syncExitWatchers();
      return;
    }
    ProcessScope scope = session->scope;
    const ProcessExitStatus st = process_.pollExit(scope);
    if (st.exited) {
      compositor_bridge_.setActiveWindowId(std::nullopt);
      removeTrackedPidfd();
      armOneShotTimer(launch_timer_fd_, 0);
      armPeriodicTimer(exit_poll_timer_fd_, 0);
      fsm_.onProcessExited(scope.pid, st.exit_code, st.term_signal);
    }
  }

  void removeTrackedPidfd() {
    if (tracked_pidfd_ >= 0) {
      removeEpollFd(tracked_pidfd_);
      tracked_pidfd_ = -1;
    }
  }

  void syncExitWatchers() {
    const auto& session = fsm_.activeSession();
    if (!session.has_value()) {
      removeTrackedPidfd();
      armPeriodicTimer(exit_poll_timer_fd_, 0);
      armOneShotTimer(launch_timer_fd_, 0);
      return;
    }

    const int pidfd = session->scope.pidfd;
    if (pidfd >= 0) {
      if (tracked_pidfd_ != pidfd) {
        removeTrackedPidfd();
        addEpollFd(pidfd, EPOLLIN, FdRole::kChildPidfd);
        tracked_pidfd_ = pidfd;
      }
      armPeriodicTimer(exit_poll_timer_fd_, 0);
    } else {
      removeTrackedPidfd();
      armPeriodicTimer(exit_poll_timer_fd_, kExitPollFallbackMs);
    }

    if (fsm_.state() == LifecycleState::kStarting) {
      armOneShotTimer(launch_timer_fd_, fsm_.options().launch_timeout_ms);
    } else {
      armOneShotTimer(launch_timer_fd_, 0);
    }
  }

  JsonValue buildHelloResult() const {
    JsonValue res = JsonValue::object();
    res["protocolVersion"] = kDaemonProtocolVersion;
    res["snapshot"] = fsm_.snapshot().toJson();

    if (const auto& session = fsm_.activeSession(); session.has_value()) {
      JsonValue app = JsonValue::object();
      app["id"] = session->id;
      app["title"] = session->title;
      app["pid"] = static_cast<int64_t>(session->scope.pid);
      res["activeApp"] = std::move(app);
    }

    JsonValue osd_info = JsonValue::object();
    osd_info["available"] = osd_.isConnected();
    osd_info["visible"] = osd_.isVisible();
    if (const auto& req = osd_.timerState().current(); req.has_value()) {
      osd_info["active"] = req->toJson();
    }
    res["osd"] = std::move(osd_info);

    JsonValue input_info = JsonValue::object();
    input_info["isolationState"] =
        std::string(toString(fsm_.inputIsolationState()));
    input_info["generation"] = fsm_.inputIsolationGeneration();
    input_info["frontendActive"] = input_.frontendActive();
    res["inputState"] = std::move(input_info);

    JsonValue caps = JsonValue::object();
    caps["compositor"] = compositor_bridge_.name();
    caps["waylandOsd"] = osd_.isConnected();
    caps["evdevInput"] = !input_.pollFds().empty();
    caps["volumePercent"] = volume_percent_;
    caps["muted"] = volume_muted_;
    caps["brightnessPercent"] = brightness_percent_;
    res["capabilities"] = std::move(caps);

    return res;
  }

  DaemonResponse makeFsmResponse(int64_t id,
                                 const FsmActionResult& result,
                                 JsonValue ok_payload = JsonValue::object()) {
    if (result.ok) {
      return DaemonResponse::makeOk(id, std::move(ok_payload));
    }
    const std::string code =
        result.error_code.empty() ? error_codes::kInvalidState
                                  : result.error_code;
    return DaemonResponse::makeError(id, code, result.message);
  }

  void handleCommand(int client_fd, const DaemonCommand& cmd) {
    DaemonResponse response;
    switch (cmd.kind) {
      case CommandKind::kHello: {
        if (const auto* ver = cmd.params.find("protocolVersion");
            ver != nullptr && ver->isInt() &&
            ver->asInt() != kDaemonProtocolVersion) {
          response = DaemonResponse::makeError(
              cmd.id, error_codes::kIncompatibleVersion,
              "Unsupported protocol version");
        } else {
          response = DaemonResponse::makeOk(cmd.id, buildHelloResult());
        }
        break;
      }

      case CommandKind::kLaunch: {
        const auto* id_val = cmd.params.find("id");
        const auto* title_val = cmd.params.find("title");
        const auto* spec_val = cmd.params.find("spec");
        if (id_val == nullptr || !id_val->isString() ||
            title_val == nullptr || !title_val->isString() ||
            spec_val == nullptr || !spec_val->isObject()) {
          response = DaemonResponse::makeError(
              cmd.id, error_codes::kInvalidRequest,
              "launch requires string 'id', string 'title', and object 'spec'");
          break;
        }
        ApplicationLaunchSpec spec;
        std::string parse_err;
        if (!ApplicationLaunchSpec::fromJson(*spec_val, spec, parse_err)) {
          response = DaemonResponse::makeError(
              cmd.id, error_codes::kInvalidRequest, parse_err);
          break;
        }
        const auto res =
            fsm_.launch(id_val->asString(), title_val->asString(), spec);
        syncExitWatchers();
        if (res.ok && compositor_ != nullptr &&
            fsm_.activeSession().has_value()) {
          std::unordered_set<int> pids;
          pids.insert(static_cast<int>(fsm_.activeSession()->scope.pid));
          if (auto win = compositor_->findWindow(pids); win.has_value()) {
            compositor_bridge_.setActiveWindowId(win->id);
            (void)fsm_.onWindowFound();
            syncExitWatchers();
          }
        }
        JsonValue ok_payload = JsonValue::object();
        ok_payload["accepted"] = true;
        response = makeFsmResponse(cmd.id, res, std::move(ok_payload));
        break;
      }

      case CommandKind::kCancelPendingLaunch: {
        const auto res = fsm_.cancelPendingLaunch();
        syncExitWatchers();
        JsonValue ok_payload = JsonValue::object();
        ok_payload["cancelled"] = res.ok;
        response = makeFsmResponse(cmd.id, res, std::move(ok_payload));
        break;
      }

      case CommandKind::kGuide:
        response = makeFsmResponse(cmd.id, fsm_.handleGuide());
        break;

      case CommandKind::kOpenGuideMenu:
        response = makeFsmResponse(cmd.id, fsm_.openGuideMenu());
        break;

      case CommandKind::kRetainAtLauncher:
        response = makeFsmResponse(cmd.id, fsm_.retainAtLauncher());
        break;

      case CommandKind::kReturnToSession:
        response = makeFsmResponse(cmd.id, fsm_.returnToSession());
        break;

      case CommandKind::kCloseActive: {
        const auto res = fsm_.closeActive();
        compositor_bridge_.setActiveWindowId(std::nullopt);
        syncExitWatchers();
        response = makeFsmResponse(cmd.id, res);
        break;
      }

      case CommandKind::kOpenQuickMenu:
        response = makeFsmResponse(cmd.id, fsm_.openQuickMenu());
        break;

      case CommandKind::kCloseQuickMenu:
        response = makeFsmResponse(cmd.id, fsm_.closeQuickMenu());
        break;

      case CommandKind::kSetVolume: {
        if (const auto* pct = cmd.params.find("percent");
            pct != nullptr && pct->isInt()) {
          volume_percent_ = std::clamp<int64_t>(pct->asInt(), 0, 100);
        } else if (const auto* delta = cmd.params.find("delta");
                   delta != nullptr && delta->isInt()) {
          volume_percent_ =
              std::clamp<int64_t>(volume_percent_ + delta->asInt(), 0, 100);
        }
        if (const auto* muted = cmd.params.find("muted");
            muted != nullptr && muted->isBool()) {
          volume_muted_ = muted->asBool();
        }
        if (!opts_.no_osd && osd_.isConnected()) {
          OsdRequest req;
          req.kind = OsdKind::kVolume;
          req.level = volume_muted_ ? 0 : volume_percent_;
          (void)osd_.show(req);
        }
        ipc_.broadcast(
            DaemonEvent::makeActivity("volume", "daemon", nowUnixMs()));
        JsonValue ok_payload = JsonValue::object();
        ok_payload["percent"] = volume_percent_;
        ok_payload["muted"] = volume_muted_;
        response = DaemonResponse::makeOk(cmd.id, std::move(ok_payload));
        break;
      }

      case CommandKind::kSetBrightness: {
        if (const auto* pct = cmd.params.find("percent");
            pct != nullptr && pct->isInt()) {
          brightness_percent_ = std::clamp<int64_t>(pct->asInt(), 0, 100);
        } else if (const auto* delta = cmd.params.find("delta");
                   delta != nullptr && delta->isInt()) {
          brightness_percent_ =
              std::clamp<int64_t>(brightness_percent_ + delta->asInt(), 0, 100);
        }
        if (!opts_.no_osd && osd_.isConnected()) {
          OsdRequest req;
          req.kind = OsdKind::kBrightness;
          req.level = brightness_percent_;
          (void)osd_.show(req);
        }
        ipc_.broadcast(
            DaemonEvent::makeActivity("brightness", "daemon", nowUnixMs()));
        JsonValue ok_payload = JsonValue::object();
        ok_payload["percent"] = brightness_percent_;
        response = DaemonResponse::makeOk(cmd.id, std::move(ok_payload));
        break;
      }

      case CommandKind::kShowOsd: {
        OsdRequest req;
        std::string parse_err;
        if (!OsdRequest::fromJson(cmd.params, req, parse_err)) {
          response = DaemonResponse::makeError(
              cmd.id, error_codes::kInvalidRequest, parse_err);
          break;
        }
        const bool shown = !opts_.no_osd && osd_.show(req);
        ipc_.broadcast(DaemonEvent::makeActivity("osd", "daemon", nowUnixMs()));
        JsonValue ok_payload = JsonValue::object();
        ok_payload["shown"] = shown;
        response = DaemonResponse::makeOk(cmd.id, std::move(ok_payload));
        break;
      }

      case CommandKind::kUpdateOptions: {
        LifecycleOptions next = fsm_.options();
        if (const auto* v = cmd.params.find("launchTimeoutMs");
            v != nullptr && v->isInt()) {
          next.launch_timeout_ms = static_cast<int>(std::max<int64_t>(100, v->asInt()));
        }
        if (const auto* v = cmd.params.find("closeTimeoutMs");
            v != nullptr && v->isInt()) {
          next.close_timeout_ms = static_cast<int>(std::max<int64_t>(100, v->asInt()));
        }
        if (const auto* v = cmd.params.find("isolationTimeoutMs");
            v != nullptr && v->isInt()) {
          next.isolation_timeout_ms = static_cast<int>(std::max<int64_t>(100, v->asInt()));
        }
        if (const auto* v = cmd.params.find("steamWindowTimeoutMs");
            v != nullptr && v->isInt()) {
          next.steam_window_timeout_ms = static_cast<int>(std::max<int64_t>(100, v->asInt()));
        }
        if (const auto* v = cmd.params.find("closeSteamAfterGame");
            v != nullptr && v->isBool()) {
          next.close_steam_after_game = v->asBool();
        }
        fsm_.updateOptions(next);
        JsonValue ok_payload = JsonValue::object();
        ok_payload["updated"] = true;
        response = DaemonResponse::makeOk(cmd.id, std::move(ok_payload));
        break;
      }

      case CommandKind::kWakeDisplay:
        if (compositor_ != nullptr) {
          (void)compositor_->wakeDisplay();
        }
        response = DaemonResponse::makeOk(cmd.id);
        break;

      case CommandKind::kPresentLauncher:
        if (compositor_ != nullptr) {
          (void)compositor_->showLauncher();
        }
        response = DaemonResponse::makeOk(cmd.id);
        break;

      case CommandKind::kUnknown:
        response = DaemonResponse::makeError(
            cmd.id, error_codes::kUnsupportedCommand,
            "Unsupported command: " + cmd.cmd);
        break;
    }

    ipc_.sendResponse(client_fd, response);
    syncClientEpollInterest(client_fd);
  }

  void addEpollFd(int fd, uint32_t events, FdRole role) {
    if (fd < 0 || epoll_fd_ < 0) return;
    struct epoll_event ev {};
    ev.events = events;
    ev.data.fd = fd;
    if (epoll_ctl(epoll_fd_, EPOLL_CTL_ADD, fd, &ev) == 0) {
      fd_roles_[fd] = role;
    } else if (errno == EEXIST) {
      epoll_ctl(epoll_fd_, EPOLL_CTL_MOD, fd, &ev);
      fd_roles_[fd] = role;
    }
  }

  void removeEpollFd(int fd) {
    if (fd < 0 || epoll_fd_ < 0) return;
    epoll_ctl(epoll_fd_, EPOLL_CTL_DEL, fd, nullptr);
    fd_roles_.erase(fd);
  }

  void syncClientEpollInterest(int fd) {
    if (fd_roles_.find(fd) == fd_roles_.end()) return;
    struct epoll_event ev {};
    ev.events = EPOLLIN | (ipc_.wantsWrite(fd) ? EPOLLOUT : 0u);
    ev.data.fd = fd;
    epoll_ctl(epoll_fd_, EPOLL_CTL_MOD, fd, &ev);
  }

  void syncAllClientEpollInterests() {
    for (int fd : ipc_.clientFds()) {
      syncClientEpollInterest(fd);
    }
  }

  void reconcileDynamicRole(FdRole role, const std::vector<int>& desired_vec) {
    std::unordered_set<int> desired(desired_vec.begin(), desired_vec.end());
    std::vector<int> to_remove;
    for (const auto& [fd, existing_role] : fd_roles_) {
      if (existing_role == role && desired.find(fd) == desired.end()) {
        to_remove.push_back(fd);
      }
    }
    for (int fd : to_remove) {
      removeEpollFd(fd);
    }
    for (int fd : desired) {
      if (fd_roles_.find(fd) == fd_roles_.end()) {
        addEpollFd(fd, EPOLLIN, role);
      }
    }
  }

  void reconcileDynamicFds() {
    reconcileDynamicRole(
        FdRole::kCompositor,
        compositor_ != nullptr ? compositor_->pollFds() : std::vector<int>{});
    reconcileDynamicRole(FdRole::kInput, input_.pollFds());
    reconcileDynamicRole(FdRole::kOsd, osd_.pollFds());
  }

  void shutdown() {
    ipc_.stop();
    osd_.disconnect();
    input_.stop();
    if (compositor_ != nullptr) {
      compositor_->close();
      compositor_.reset();
    }
    compositor_bridge_.setBackend(nullptr, "none");
    if (launch_timer_fd_ >= 0) {
      close(launch_timer_fd_);
      launch_timer_fd_ = -1;
    }
    if (exit_poll_timer_fd_ >= 0) {
      close(exit_poll_timer_fd_);
      exit_poll_timer_fd_ = -1;
    }
    if (signal_fd_ >= 0) {
      close(signal_fd_);
      signal_fd_ = -1;
    }
    if (epoll_fd_ >= 0) {
      close(epoll_fd_);
      epoll_fd_ = -1;
    }
    fd_roles_.clear();
  }

  DaemonCliOptions opts_;
  LinuxProcessPort process_;
  EvdevInputBackend input_;
  std::unique_ptr<CompositorBackend> compositor_;
  CompositorBridge compositor_bridge_;
  InputBridge input_bridge_;
  LifecycleFsm fsm_;
  WaylandOsd osd_;
  IpcServer ipc_;

  int epoll_fd_ = -1;
  int signal_fd_ = -1;
  int launch_timer_fd_ = -1;
  int exit_poll_timer_fd_ = -1;
  int tracked_pidfd_ = -1;
  std::unordered_map<int, FdRole> fd_roles_;
  bool running_ = true;

  int64_t volume_percent_ = 50;
  bool volume_muted_ = false;
  int64_t brightness_percent_ = 50;
};

}  // namespace

int main(int argc, char* argv[]) {
  DaemonCliOptions opts;
  std::string cli_error;
  if (!parseCli(argc, argv, opts, cli_error)) {
    std::fprintf(stderr, "switch-launcherd: %s\n", cli_error.c_str());
    printUsage(argv[0]);
    return 2;
  }
  if (opts.show_help) {
    printUsage(argv[0]);
    return 0;
  }

  SwitchDaemonApp app(opts);
  if (!app.init()) {
    return 1;
  }
  return app.run();
}
