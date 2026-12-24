#pragma once

#include <cstdint>
#include <functional>
#include <memory>
#include <span>

namespace switch_launcher::embedder {

// The EGL side shared by the X11 and Wayland backends: an initialized display,
// its config and the render and resource contexts, which share their objects.
// Handles stay opaque (void*) so that headers do not pull in EGL or Xlib.
class EglSession {
 public:
  // Picks one of the RGBA8888 window configs of `display`, best match first.
  // Returning nullptr makes create() fail.
  using ConfigPicker =
      std::function<void*(void* display, std::span<void* const> configs)>;

  // `platform` is an EGL_PLATFORM_*_KHR value matching `native_display`.
  // Returns nullptr on failure, with nothing left to release.
  static std::unique_ptr<EglSession> create(uint32_t platform,
                                            void* native_display,
                                            const ConfigPicker& pick);
  ~EglSession();

  EglSession(const EglSession&) = delete;
  EglSession& operator=(const EglSession&) = delete;

  // Returns nullptr on failure.
  void* createWindowSurface(std::uintptr_t native_window) const;
  void destroySurface(void* surface) const;

  bool makeCurrent(void* surface, int swap_interval) const;
  // Surfaceless: the resource context only uploads.
  bool makeResourceCurrent() const;
  bool clearCurrent() const;
  bool swapBuffers(void* surface) const;

  static void* resolveGlProc(const char* name);

 private:
  explicit EglSession(void* display) noexcept : display_(display) {}

  void* display_;
  void* config_ = nullptr;
  void* context_ = nullptr;
  void* resource_context_ = nullptr;
};

}  // namespace switch_launcher::embedder
