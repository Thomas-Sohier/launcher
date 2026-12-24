#pragma once

#include <cstddef>
#include <cstdint>
#include <functional>
#include <string>
#include <unordered_map>
#include <vector>

#include "surface_backend.h"

namespace switch_launcher::embedder {

class EventLoop;

struct EngineHostConfig {
  std::string assets_path;
  std::string icu_path;
  std::string aot_path;
  std::vector<std::string> dart_entrypoint_args;
};

struct PlatformMessage {
  std::string channel;
  const uint8_t* data = nullptr;
  size_t size = 0;
  const void* response_handle = nullptr;
};

using PlatformMessageHandler = std::function<void(const PlatformMessage&)>;

// Hosts the Flutter engine (or a compile-time stub when HAVE_FLUTTER_ENGINE=0)
// together with a SurfaceBackend and the single epoll EventLoop.
//
// In real-engine mode, configures:
// - FlutterRendererConfig (OpenGL/EGL backed by SurfaceBackend)
// - FlutterCompositor (multi-view; skips swap when a view is hidden)
// - FlutterCustomTaskRunners (platform runner routed onto EventLoop)
class EngineHost {
 public:
  EngineHost(SurfaceBackend& backend, EventLoop& event_loop);
  ~EngineHost();

  EngineHost(const EngineHost&) = delete;
  EngineHost& operator=(const EngineHost&) = delete;
  EngineHost(EngineHost&&) = delete;
  EngineHost& operator=(EngineHost&&) = delete;

  void setPlatformMessageHandler(PlatformMessageHandler handler);
  // Entry point of the engine's platform messages.
  void handlePlatformMessage(const PlatformMessage& message);

  bool start(const EngineHostConfig& config);
  void shutdown();

  bool isRunning() const noexcept { return running_; }
  bool hasGuideView() const noexcept { return guide_view_created_; }
  bool isViewVisible(ViewId view_id) const noexcept;

  // Adds the secondary Guide view (kGuideViewId = 1) dynamically.
  // Idempotent if already created.
  bool createGuideView();

  // Updates Guide view visibility (hidden / interactive / notice).
  // Hidden views are unmapped and never swapped by present_view_callback.
  void setGuideVisible(SurfaceMode mode);

  // Sends current backend size and pixel ratio for `view_id` to Flutter.
  bool sendWindowMetrics(ViewId view_id);

  // Sends normalized pointer/touch events to Flutter.
  bool sendPointerEvents(const std::vector<NormalizedPointerEvent>& events);

  // Replies to an incoming platform message handle.
  bool sendPlatformMessageResponse(const void* response_handle,
                                   const uint8_t* data,
                                   size_t size);

  // Presents `view_id` only if it is currently visible.
  // Returns true without swapping if `view_id` is hidden.
  bool presentViewIfVisible(ViewId view_id);

  SurfaceBackend& backend() noexcept { return backend_; }
  const SurfaceBackend& backend() const noexcept { return backend_; }
  // For the engine's platform task runner. The loop must not run again once
  // this host is destroyed: its pending engine tasks point to it.
  EventLoop& eventLoop() noexcept { return event_loop_; }
  void* engine() const noexcept { return engine_; }  // FlutterEngine

 private:
  void registerBackendFds();
  void unregisterBackendFds();

  SurfaceBackend& backend_;
  EventLoop& event_loop_;
  PlatformMessageHandler message_handler_;

  void* engine_ = nullptr;    // FlutterEngine when HAVE_FLUTTER_ENGINE=1
  void* aot_data_ = nullptr;  // FlutterEngineAOTData when HAVE_FLUTTER_ENGINE=1

  bool running_ = false;
  bool guide_view_created_ = false;
  std::vector<int> registered_fds_;
  std::unordered_map<ViewId, SurfaceMode> view_modes_;
};

}  // namespace switch_launcher::embedder
