#include "egl_session.h"

#include <EGL/egl.h>
#include <EGL/eglext.h>

#include <vector>

namespace switch_launcher::embedder {
namespace {

using EglGetPlatformDisplayFn = EGLDisplay (*)(EGLenum,
                                               void*,
                                               const EGLAttrib*);
using EglGetPlatformDisplayExtFn = EGLDisplay (*)(EGLenum,
                                                  void*,
                                                  const EGLint*);

EGLDisplay getPlatformDisplay(EGLenum platform, void* native_display) noexcept {
  if (auto* fn = reinterpret_cast<EglGetPlatformDisplayFn>(
          eglGetProcAddress("eglGetPlatformDisplay"));
      fn != nullptr) {
    EGLDisplay dpy = fn(platform, native_display, nullptr);
    if (dpy != EGL_NO_DISPLAY) {
      return dpy;
    }
  }
  if (auto* fn = reinterpret_cast<EglGetPlatformDisplayExtFn>(
          eglGetProcAddress("eglGetPlatformDisplayEXT"));
      fn != nullptr) {
    EGLDisplay dpy = fn(platform, native_display, nullptr);
    if (dpy != EGL_NO_DISPLAY) {
      return dpy;
    }
  }
  return eglGetDisplay(reinterpret_cast<EGLNativeDisplayType>(native_display));
}

EGLContext createEsContext(EGLDisplay dpy,
                           EGLConfig cfg,
                           EGLContext share) noexcept {
  static constexpr EGLint kEs3Attribs[] = {
      EGL_CONTEXT_CLIENT_VERSION,
      3,
      EGL_NONE,
  };
  EGLContext ctx = eglCreateContext(dpy, cfg, share, kEs3Attribs);
  if (ctx != EGL_NO_CONTEXT) {
    return ctx;
  }
  static constexpr EGLint kEs2Attribs[] = {
      EGL_CONTEXT_CLIENT_VERSION,
      2,
      EGL_NONE,
  };
  return eglCreateContext(dpy, cfg, share, kEs2Attribs);
}

}  // namespace

std::unique_ptr<EglSession> EglSession::create(uint32_t platform,
                                               void* native_display,
                                               const ConfigPicker& pick) {
  EGLDisplay dpy = getPlatformDisplay(platform, native_display);
  if (dpy == EGL_NO_DISPLAY) {
    return nullptr;
  }
  EGLint major = 0;
  EGLint minor = 0;
  if (eglInitialize(dpy, &major, &minor) != EGL_TRUE) {
    return nullptr;
  }
  // From here the destructor releases whatever was created.
  std::unique_ptr<EglSession> session(new EglSession(dpy));

  if (eglBindAPI(EGL_OPENGL_ES_API) != EGL_TRUE) {
    return nullptr;
  }

  static constexpr EGLint kConfigAttribs[] = {
      EGL_SURFACE_TYPE,
      EGL_WINDOW_BIT,
      EGL_RENDERABLE_TYPE,
      EGL_OPENGL_ES2_BIT,
      EGL_RED_SIZE,
      8,
      EGL_GREEN_SIZE,
      8,
      EGL_BLUE_SIZE,
      8,
      EGL_ALPHA_SIZE,
      8,
      EGL_NONE,
  };

  EGLint num_configs = 0;
  if (eglChooseConfig(dpy, kConfigAttribs, nullptr, 0, &num_configs) !=
          EGL_TRUE ||
      num_configs < 1) {
    return nullptr;
  }
  std::vector<EGLConfig> configs(static_cast<size_t>(num_configs));
  if (eglChooseConfig(dpy, kConfigAttribs, configs.data(), num_configs,
                      &num_configs) != EGL_TRUE ||
      num_configs < 1) {
    return nullptr;
  }
  configs.resize(static_cast<size_t>(num_configs));

  session->config_ = pick(dpy, configs);
  if (session->config_ == nullptr) {
    return nullptr;
  }
  session->context_ = createEsContext(dpy, session->config_, EGL_NO_CONTEXT);
  if (session->context_ == EGL_NO_CONTEXT) {
    return nullptr;
  }
  session->resource_context_ =
      createEsContext(dpy, session->config_, session->context_);
  if (session->resource_context_ == EGL_NO_CONTEXT) {
    return nullptr;
  }
  return session;
}

EglSession::~EglSession() {
  if (resource_context_ != nullptr) {
    eglDestroyContext(display_, resource_context_);
  }
  if (context_ != nullptr) {
    eglDestroyContext(display_, context_);
  }
  eglTerminate(display_);
}

void* EglSession::createWindowSurface(std::uintptr_t native_window) const {
  return eglCreateWindowSurface(display_, config_,
                                static_cast<EGLNativeWindowType>(native_window),
                                nullptr);
}

void EglSession::destroySurface(void* surface) const {
  eglDestroySurface(display_, surface);
}

bool EglSession::makeCurrent(void* surface, int swap_interval) const {
  if (eglMakeCurrent(display_, surface, surface, context_) != EGL_TRUE) {
    return false;
  }
  eglSwapInterval(display_, swap_interval);
  return true;
}

bool EglSession::makeResourceCurrent() const {
  return eglMakeCurrent(display_, EGL_NO_SURFACE, EGL_NO_SURFACE,
                        resource_context_) == EGL_TRUE;
}

bool EglSession::clearCurrent() const {
  return eglMakeCurrent(display_, EGL_NO_SURFACE, EGL_NO_SURFACE,
                        EGL_NO_CONTEXT) == EGL_TRUE;
}

bool EglSession::swapBuffers(void* surface) const {
  return eglSwapBuffers(display_, surface) == EGL_TRUE;
}

void* EglSession::resolveGlProc(const char* name) {
  if (name == nullptr) {
    return nullptr;
  }
  return reinterpret_cast<void*>(eglGetProcAddress(name));
}

}  // namespace switch_launcher::embedder
