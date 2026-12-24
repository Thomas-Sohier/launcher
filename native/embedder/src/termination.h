#pragma once

#include <cstdint>
#include <functional>
#include <optional>

namespace switch_launcher::embedder {

// Why the process is ending.
enum class StopReason {
  kWindowClosed,  // the main window was asked to close
  kDisplayLost,   // the compositor or the X server is gone
};

// The one place that ends the process. The app is asked first, so that its own
// cleanup runs (controller, screens, play time); it is forced out if it does
// not answer. Platform thread only.
class Termination {
 public:
  // Dart takes at most 9 s (lib/src/providers/termination_providers.dart).
  static constexpr uint64_t kGraceNs = 12'000'000'000ULL;

  struct Hooks {
    // Asks the app to clean up and exit.
    std::function<void()> ask_app;
    std::function<void()> force_exit;
    std::function<void(uint64_t delay_ns, std::function<void()>)> after;
  };

  explicit Termination(Hooks hooks);

  // Only the first reason counts: the app is asked once.
  void stop(StopReason reason);

  std::optional<StopReason> reason() const noexcept { return reason_; }

 private:
  Hooks hooks_;
  std::optional<StopReason> reason_;
};

}  // namespace switch_launcher::embedder
