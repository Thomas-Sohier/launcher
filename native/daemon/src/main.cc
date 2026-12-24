// switch-launcherd: native mini-OSD server (docs/daemon-ipc.md).

#include "ipc_server.h"
#include "osd_wayland.h"
#include "protocol.h"

#include <sys/epoll.h>
#include <sys/signalfd.h>
#include <unistd.h>

#include <algorithm>
#include <array>
#include <cerrno>
#include <csignal>
#include <cstdio>
#include <cstring>
#include <string>
#include <string_view>
#include <vector>

namespace {

using namespace switch_launcher::daemon;

constexpr int kMaxEpollEvents = 32;

struct DaemonCliOptions {
  std::string socket_path;
  bool no_osd = false;
  bool show_help = false;
};

void printUsage(const char* argv0) {
  std::printf(
      "Usage: %s [options]\n"
      "\n"
      "Options:\n"
      "  --socket <path>      Unix socket path (default:\n"
      "                       $XDG_RUNTIME_DIR/switch-launcher/daemon.sock)\n"
      "  --compositor none    No effect, kept for start-embedder.sh\n"
      "  --no-osd             Disable native Wayland SHM OSD\n"
      "  -h, --help           Show this help message and exit\n",
      argv0);
}

// start-embedder.sh is deployed apart from this binary and keeps passing
// `--compositor none`, without which an older binary grabs the compositor.
bool checkCompositor(std::string_view value, std::string& error) {
  if (value == "none") return true;
  error = "Unsupported --compositor '" + std::string(value) +
          "': this binary only draws the OSD, only 'none' is accepted";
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
      if (!checkCompositor(argv[++i], error)) return false;
      continue;
    }
    if (arg.starts_with("--compositor=")) {
      if (!checkCompositor(arg.substr(13), error)) return false;
      continue;
    }
    error = "Unknown option: " + std::string(arg);
    return false;
  }
  return true;
}

class SwitchDaemonApp {
 public:
  explicit SwitchDaemonApp(const DaemonCliOptions& opts) : opts_(opts) {}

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
    addEpollFd(signal_fd_);

    if (!opts_.no_osd && !osd_.connect()) {
      std::fprintf(stderr,
                   "switch-launcherd: Wayland OSD unavailable (continuing)\n");
    }

    const std::string sock_path = opts_.socket_path.empty()
                                      ? defaultDaemonSocketPath()
                                      : opts_.socket_path;
    ipc_.setCommandHandler(
        [this](int fd, const DaemonCommand& cmd) { handleCommand(fd, cmd); });
    ipc_.setDisconnectHandler([this](int fd) { removeEpollFd(fd); });
    ipc_.setProtocolErrorHandler([](int fd, const std::string& reason) {
      std::fprintf(stderr, "switch-launcherd: IPC protocol error on fd %d: %s\n",
                   fd, reason.c_str());
    });

    std::string ipc_err;
    if (!ipc_.start(sock_path, ipc_err)) {
      std::fprintf(stderr, "switch-launcherd: failed to start IPC server: %s\n",
                   ipc_err.c_str());
      return false;
    }
    addEpollFd(ipc_.listenFd());

    syncOsdFds();
    std::fprintf(stderr, "switch-launcherd: ready (socket=%s, osd=%s)\n",
                 ipc_.socketPath().c_str(),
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

      bool dispatch_osd = false;
      for (int i = 0; i < n; ++i) {
        const int fd = events[i].data.fd;
        if (fd == signal_fd_) {
          handleSignalFd();
        } else if (fd == ipc_.listenFd()) {
          for (int client_fd : ipc_.acceptPending()) {
            addEpollFd(client_fd);
          }
        } else if (std::find(osd_fds_.begin(), osd_fds_.end(), fd) !=
                   osd_fds_.end()) {
          dispatch_osd = true;
        } else if (!ipc_.handleClientEvent(fd, events[i].events)) {
          removeEpollFd(fd);
        } else {
          syncClientEpollInterest(fd);
        }
      }

      if (dispatch_osd) {
        osd_.dispatchEvents();
      }
      syncOsdFds();
    }
    return 0;
  }

 private:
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

  JsonValue buildHelloResult() const {
    JsonValue osd_info = JsonValue::object();
    osd_info["available"] = osd_.isConnected();
    osd_info["visible"] = osd_.isVisible();

    JsonValue res = JsonValue::object();
    res["protocolVersion"] = kDaemonProtocolVersion;
    res["osd"] = std::move(osd_info);
    return res;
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

      case CommandKind::kShowOsd: {
        OsdRequest req;
        std::string parse_err;
        if (!OsdRequest::fromJson(cmd.params, req, parse_err)) {
          response = DaemonResponse::makeError(
              cmd.id, error_codes::kInvalidRequest, parse_err);
          break;
        }
        JsonValue ok_payload = JsonValue::object();
        ok_payload["shown"] = !opts_.no_osd && osd_.show(req);
        response = DaemonResponse::makeOk(cmd.id, std::move(ok_payload));
        break;
      }

      case CommandKind::kUnknown:
        response = DaemonResponse::makeError(
            cmd.id, error_codes::kUnsupportedCommand,
            "Unsupported command: " + cmd.cmd);
        break;
    }

    ipc_.sendResponse(client_fd, response);
  }

  void addEpollFd(int fd) {
    struct epoll_event ev {};
    ev.events = EPOLLIN;
    ev.data.fd = fd;
    epoll_ctl(epoll_fd_, EPOLL_CTL_ADD, fd, &ev);
  }

  void removeEpollFd(int fd) {
    epoll_ctl(epoll_fd_, EPOLL_CTL_DEL, fd, nullptr);
  }

  void syncClientEpollInterest(int fd) {
    struct epoll_event ev {};
    ev.events = EPOLLIN | (ipc_.wantsWrite(fd) ? EPOLLOUT : 0u);
    ev.data.fd = fd;
    epoll_ctl(epoll_fd_, EPOLL_CTL_MOD, fd, &ev);
  }

  // The OSD drops its descriptors when the Wayland connection is lost.
  void syncOsdFds() {
    std::vector<int> fds = osd_.pollFds();
    if (fds == osd_fds_) return;
    for (int fd : osd_fds_) removeEpollFd(fd);
    for (int fd : fds) addEpollFd(fd);
    osd_fds_ = std::move(fds);
  }

  void shutdown() {
    ipc_.stop();
    osd_.disconnect();
    if (signal_fd_ >= 0) {
      close(signal_fd_);
      signal_fd_ = -1;
    }
    if (epoll_fd_ >= 0) {
      close(epoll_fd_);
      epoll_fd_ = -1;
    }
  }

  DaemonCliOptions opts_;
  WaylandOsd osd_;
  IpcServer ipc_;

  int epoll_fd_ = -1;
  int signal_fd_ = -1;
  std::vector<int> osd_fds_;
  bool running_ = true;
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
