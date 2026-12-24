#include "termination.h"

#include <iostream>
#include <utility>

namespace switch_launcher::embedder {
namespace {

const char* describe(StopReason reason) noexcept {
  switch (reason) {
    case StopReason::kWindowClosed:
      return "main window closed";
    case StopReason::kDisplayLost:
      return "display connection lost";
  }
  return "";
}

}  // namespace

Termination::Termination(Hooks hooks) : hooks_(std::move(hooks)) {}

void Termination::stop(StopReason reason) {
  if (reason_) {
    return;
  }
  reason_ = reason;
  std::cerr << "[embedder] stopping: " << describe(reason) << '\n';
  // Armed before asking: nothing may keep the process alive.
  hooks_.after(kGraceNs, [this] {
    std::cerr << "[embedder] the app did not exit in time\n";
    hooks_.force_exit();
  });
  hooks_.ask_app();
}

}  // namespace switch_launcher::embedder
