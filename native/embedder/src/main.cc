#include <csignal>
#include <cstdlib>
#include <filesystem>
#include <iostream>
#include <memory>
#include <optional>
#include <string>
#include <string_view>

#include <sys/epoll.h>
#include <sys/signalfd.h>
#include <unistd.h>

#include "channels.h"
#include "engine_host.h"
#include "event_loop.h"
#include "hybrid_gamescope_backend.h"
#include "surface_backend.h"
#include "wayland_backend.h"
#include "x11_egl_backend.h"

namespace {

using switch_launcher::embedder::EngineHost;
using switch_launcher::embedder::EngineHostConfig;
using switch_launcher::embedder::EventLoop;
using switch_launcher::embedder::GuideWindowChannel;
using switch_launcher::embedder::GuideWindowDelegate;
using switch_launcher::embedder::HybridGamescopeBackend;
using switch_launcher::embedder::kGuideViewId;
using switch_launcher::embedder::kGuideWindowChannelName;
using switch_launcher::embedder::PlatformMessage;
using switch_launcher::embedder::SurfaceBackend;
using switch_launcher::embedder::SurfaceMode;
using switch_launcher::embedder::WaylandBackend;
using switch_launcher::embedder::X11EglBackend;

class EngineGuideDelegate final : public GuideWindowDelegate {
 public:
  explicit EngineGuideDelegate(EngineHost& host) noexcept : host_(host) {}

  std::optional<int64_t> createGuideView() override {
    if (!host_.createGuideView()) return std::nullopt;
    return kGuideViewId;
  }

  bool aboveApplicationsOnly() override {
    return host_.backend().aboveApplicationsOnly();
  }

  bool showGuide() override {
    if (!host_.hasGuideView()) return false;
    host_.setGuideVisible(SurfaceMode::kInteractive);
    return true;
  }

  bool showGuideNotice() override {
    if (!host_.hasGuideView()) return false;
    host_.setGuideVisible(SurfaceMode::kNotice);
    return true;
  }

  void hideGuide() override {
    if (!host_.hasGuideView()) return;
    host_.setGuideVisible(SurfaceMode::kHidden);
  }

 private:
  EngineHost& host_;
};

enum class BackendMode {
  kAuto,
  kWayland,
  kX11,
  kGamescope,
};

struct EmbedderConfig {
  std::string assets_path;
  std::string icu_path;
  std::string aot_path;
  BackendMode backend = BackendMode::kAuto;
  bool show_help = false;
};

constexpr std::string_view kUsage = R"(Usage: switch_launcher_embedder [options]

Options:
  --assets <path>                           path to flutter_assets directory
  --icu <path>                              path to icudtl.dat
  --aot <path>                              path to libapp.so (optional AOT)
  --backend <auto|wayland|x11|gamescope>    surface backend (default: auto)
  -h, --help                                show this help
)";

std::filesystem::path ExecutableDir() {
  std::error_code ec;
  const auto exe = std::filesystem::read_symlink("/proc/self/exe", ec);
  if (ec) {
    return std::filesystem::current_path(ec);
  }
  return exe.parent_path();
}

bool HasEnvVar(const char* name) {
  const char* val = std::getenv(name);
  return val != nullptr && val[0] != '\0';
}

std::optional<BackendMode> ParseBackend(std::string_view value) {
  if (value == "auto") return BackendMode::kAuto;
  if (value == "wayland") return BackendMode::kWayland;
  if (value == "x11") return BackendMode::kX11;
  if (value == "gamescope") return BackendMode::kGamescope;
  return std::nullopt;
}

std::string_view BackendName(BackendMode mode) {
  switch (mode) {
    case BackendMode::kAuto:
      return "auto";
    case BackendMode::kWayland:
      return "wayland";
    case BackendMode::kX11:
      return "x11";
    case BackendMode::kGamescope:
      return "gamescope";
  }
  return "auto";
}

BackendMode ResolveBackend(BackendMode requested) {
  if (requested != BackendMode::kAuto) {
    return requested;
  }
  if (HasEnvVar("GAMESCOPE_WAYLAND_DISPLAY") && HasEnvVar("DISPLAY")) {
    return BackendMode::kGamescope;
  }
  if (HasEnvVar("WAYLAND_DISPLAY")) {
    return BackendMode::kWayland;
  }
  if (HasEnvVar("DISPLAY")) {
    return BackendMode::kX11;
  }
  return BackendMode::kWayland;
}

std::unique_ptr<SurfaceBackend> CreateBackend(BackendMode mode) {
  switch (mode) {
    case BackendMode::kGamescope: {
      // Single X11 EGLDisplay + EGLContext for both Home (view 0) and
      // STEAM_OVERLAY (view 1): Flutter's single GL context shares backing
      // store FBOs directly with zero glReadPixels and ARGB32 alpha.
      switch_launcher::embedder::X11EglBackendOptions opts;
      opts.steam_overlay_support = true;
      opts.above_applications_only = false;
      return std::make_unique<X11EglBackend>(std::move(opts));
    }
    case BackendMode::kX11:
      return std::make_unique<X11EglBackend>();
    case BackendMode::kWayland:
    case BackendMode::kAuto:
      return std::make_unique<WaylandBackend>();
  }
  return std::make_unique<WaylandBackend>();
}

class ScopedSignalFd {
 public:
  ScopedSignalFd() = default;
  ~ScopedSignalFd() { close(); }

  ScopedSignalFd(const ScopedSignalFd&) = delete;
  ScopedSignalFd& operator=(const ScopedSignalFd&) = delete;

  bool open(sigset_t mask) {
    if (::sigprocmask(SIG_BLOCK, &mask, nullptr) != 0) {
      return false;
    }
    fd_ = ::signalfd(-1, &mask, SFD_NONBLOCK | SFD_CLOEXEC);
    return fd_ >= 0;
  }

  int fd() const noexcept { return fd_; }

  void drain() const noexcept {
    if (fd_ < 0) {
      return;
    }
    signalfd_siginfo info{};
    while (::read(fd_, &info, sizeof(info)) > 0) {
    }
  }

  void close() noexcept {
    if (fd_ >= 0) {
      ::close(fd_);
      fd_ = -1;
    }
  }

 private:
  int fd_ = -1;
};

std::optional<std::string_view> ExtractFlagValue(
    int argc,
    char* argv[],
    int* index,
    std::string_view flag) {
  const std::string_view current(argv[*index]);
  if (current == flag) {
    if (*index + 1 >= argc) {
      std::cerr << "Error: " << flag << " requires a value.\n";
      return std::nullopt;
    }
    ++(*index);
    return std::string_view(argv[*index]);
  }
  if (current.starts_with(flag) &&
      current.size() > flag.size() &&
      current[flag.size()] == '=') {
    return current.substr(flag.size() + 1);
  }
  return std::nullopt;
}

bool MatchesFlag(std::string_view arg, std::string_view flag) {
  if (arg == flag) return true;
  return arg.starts_with(flag) &&
         arg.size() > flag.size() &&
         arg[flag.size()] == '=';
}

bool ParseArgs(int argc, char* argv[], EmbedderConfig* config) {
  const auto exe_dir = ExecutableDir();
  config->assets_path = (exe_dir / "data" / "flutter_assets").string();
  config->icu_path = (exe_dir / "data" / "icudtl.dat").string();

  std::error_code ec;
  const auto default_aot = exe_dir / "lib" / "libapp.so";
  if (std::filesystem::exists(default_aot, ec) && !ec) {
    config->aot_path = default_aot.string();
  }

  for (int i = 1; i < argc; ++i) {
    const std::string_view arg(argv[i]);
    if (arg == "-h" || arg == "--help") {
      config->show_help = true;
      return true;
    }
    if (MatchesFlag(arg, "--assets")) {
      const auto value = ExtractFlagValue(argc, argv, &i, "--assets");
      if (!value) return false;
      config->assets_path = std::string(*value);
    } else if (MatchesFlag(arg, "--icu")) {
      const auto value = ExtractFlagValue(argc, argv, &i, "--icu");
      if (!value) return false;
      config->icu_path = std::string(*value);
    } else if (MatchesFlag(arg, "--aot")) {
      const auto value = ExtractFlagValue(argc, argv, &i, "--aot");
      if (!value) return false;
      config->aot_path = std::string(*value);
    } else if (MatchesFlag(arg, "--backend")) {
      const auto value = ExtractFlagValue(argc, argv, &i, "--backend");
      if (!value) return false;
      const auto parsed = ParseBackend(*value);
      if (!parsed) {
        std::cerr << "Error: invalid --backend value '" << *value
                  << "'. Expected auto, wayland, x11, or gamescope.\n";
        return false;
      }
      config->backend = *parsed;
    } else {
      std::cerr << "Error: unknown option '" << arg << "'.\n";
      return false;
    }
  }
  return true;
}

int RunEmbedder(const EmbedderConfig& config, BackendMode resolved_backend) {
#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
  std::cerr << "[embedder] backend=" << BackendName(resolved_backend)
            << " assets=" << config.assets_path
            << " icu=" << config.icu_path << '\n';

  EventLoop event_loop;
  if (!event_loop.isValid()) {
    std::cerr << "[embedder] failed to initialize epoll event loop\n";
    return 1;
  }

  sigset_t mask{};
  sigemptyset(&mask);
  sigaddset(&mask, SIGINT);
  sigaddset(&mask, SIGTERM);
  ScopedSignalFd sigfd;
  if (!sigfd.open(mask)) {
    std::cerr << "[embedder] failed to create signalfd\n";
    return 1;
  }
  event_loop.addFd(sigfd.fd(), EPOLLIN, [&event_loop, &sigfd](int, uint32_t) {
    sigfd.drain();
    event_loop.stop();
  });

  std::unique_ptr<SurfaceBackend> backend = CreateBackend(resolved_backend);
  EngineHost host(*backend, event_loop);
  EngineGuideDelegate guide_delegate(host);
  GuideWindowChannel guide_channel(guide_delegate);
  host.setPlatformMessageHandler(
      [&host, &guide_channel](const PlatformMessage& message) {
        if (message.channel == kGuideWindowChannelName) {
          const std::span<const uint8_t> payload(message.data, message.size);
          const auto response = guide_channel.handleMessage(payload);
          host.sendPlatformMessageResponse(
              message.response_handle,
              response.empty() ? nullptr : response.data(), response.size());
          return;
        }
        host.sendPlatformMessageResponse(message.response_handle, nullptr, 0);
      });

  EngineHostConfig host_config{
      .assets_path = config.assets_path,
      .icu_path = config.icu_path,
      .aot_path = config.aot_path,
      .dart_entrypoint_args = {},
  };
  if (!host.start(host_config)) {
    event_loop.removeFd(sigfd.fd());
    return 1;
  }

  event_loop.run();

  host.shutdown();
  event_loop.removeFd(sigfd.fd());
  return 0;
#else
  EventLoop event_loop;
  std::unique_ptr<SurfaceBackend> backend = CreateBackend(resolved_backend);
  EngineHost host(*backend, event_loop);
  EngineGuideDelegate guide_delegate(host);
  GuideWindowChannel guide_channel(guide_delegate);
  host.setPlatformMessageHandler(
      [&host, &guide_channel](const PlatformMessage& message) {
        if (message.channel == kGuideWindowChannelName) {
          const std::span<const uint8_t> payload(message.data, message.size);
          const auto response = guide_channel.handleMessage(payload);
          host.sendPlatformMessageResponse(
              message.response_handle,
              response.empty() ? nullptr : response.data(), response.size());
          return;
        }
        host.sendPlatformMessageResponse(message.response_handle, nullptr, 0);
      });
  ScopedSignalFd sigfd;
  (void)host;
  (void)sigfd;

  std::cerr << "[embedder-stub] built without FLUTTER_ENGINE_DIR\n"
            << "[embedder-stub] backend=" << BackendName(resolved_backend)
            << " assets=" << config.assets_path
            << " icu=" << config.icu_path
            << " aot=" << (config.aot_path.empty() ? "(none)" : config.aot_path)
            << '\n';
  return 0;
#endif
}

}  // namespace

int main(int argc, char* argv[]) {
  EmbedderConfig config;
  if (!ParseArgs(argc, argv, &config)) {
    std::cerr << kUsage;
    return 64;
  }
  if (config.show_help) {
    std::cout << kUsage;
    return 0;
  }

  const BackendMode resolved_backend = ResolveBackend(config.backend);
  return RunEmbedder(config, resolved_backend);
}
