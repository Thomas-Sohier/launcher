#pragma once

#include <cstddef>
#include <cstdint>
#include <functional>
#include <mutex>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

#include "frame_pacer.h"
#include "locales.h"
#include "surface_backend.h"

namespace switch_launcher::embedder {

class EventLoop;

struct EngineHostConfig {
  std::string assets_path;
  std::string icu_path;
  std::string aot_path;
  std::vector<std::string> dart_entrypoint_args;
  // Dart reads the first one as Platform.localeName.
  std::vector<Locale> locales;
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

  // Told when the main window closes or the display is lost. Set before start().
  void setStopHandler(StopHandler handler);

  bool start(const EngineHostConfig& config);
  void shutdown();

  bool isRunning() const noexcept { return running_.has_value(); }
  // Whether the app has its Guide view.
  bool hasGuideView() const noexcept {
    return running_ && running_->guide_view_added;
  }
  bool isViewVisible(ViewId view_id) const;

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

  // Keys, keyboard focus, and the repetition that follows.
  void handleKeyboard(const KeyboardInput& input);

  // Replies to an incoming platform message handle.
  bool sendPlatformMessageResponse(const void* response_handle,
                                   const uint8_t* data,
                                   size_t size);

  // Presents `view_id` if it may be shown, returns true without swapping if not.
  bool presentViewIfVisible(ViewId view_id);

  // The engine's vsync_callback, from any thread.
  void requestVsync(intptr_t baton);

  SurfaceBackend& backend() noexcept { return backend_; }
  const SurfaceBackend& backend() const noexcept { return backend_; }
  // For the engine's platform task runner. The loop must not run again once
  // this host is destroyed: its pending engine tasks point to it.
  EventLoop& eventLoop() noexcept { return event_loop_; }
  void* engine() const noexcept {  // FlutterEngine
    return running_ ? running_->engine : nullptr;
  }

 private:
  // What exists from a successful start() to shutdown(). The surfaces and
  // their state belong to the backend alone.
  struct Running {
    void* engine = nullptr;    // FlutterEngine, null without HAVE_FLUTTER_ENGINE
    void* aot_data = nullptr;  // FlutterEngineAOTData
    // The engine's side of the Guide view; its surface may come and go.
    bool guide_view_added = false;
    Keyboard keyboard{};
    // The last state sent on flutter/lifecycle.
    std::optional<AppLifecycle> lifecycle{};
  };

  // Sends the keys and schedules the next repetition.
  void applyKeyboard(const Keyboard::Output& output);
  void sendKeyEvent(const KeyEvent& event);
  void updateLifecycle();
  void sendMessage(const char* channel, std::string_view data);
  // Sends the view its metrics and, if it is visible, asks for a frame.
  void refreshView(ViewId view_id);
  // Tells the pacer and the engine the screen's refresh rate.
  void updateDisplay();
  // The four below run on the platform thread, which called FlutterEngineRun.
  void onFrameDone();
  void onPacerTimer();
  void answerVsync(const std::optional<FramePacer::Vsync>& vsync);
  // Posts the timer for the pacer's deadline. Needs pacer_mutex_.
  void armPacerTimer();
  void registerBackendFds();
  void unregisterBackendFds();

  SurfaceBackend& backend_;
  EventLoop& event_loop_;
  PlatformMessageHandler message_handler_;
  StopHandler stop_handler_;

  std::optional<Running> running_;
  // The vsync callback comes from an engine thread.
  std::mutex pacer_mutex_;
  FramePacer pacer_;
  std::vector<int> registered_fds_;
};

}  // namespace switch_launcher::embedder
