#include "engine_host.h"

#include <sys/epoll.h>

#include <iostream>
#include <utility>

#include "event_loop.h"
#include "input_router.h"

#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
#include <GLES3/gl3.h>
#include <flutter_embedder.h>
#endif

namespace switch_launcher::embedder {

#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
namespace {

using GlGenFramebuffersFn = void (*)(GLsizei, GLuint*);
using GlDeleteFramebuffersFn = void (*)(GLsizei, const GLuint*);
using GlBindFramebufferFn = void (*)(GLenum, GLuint);
using GlGenTexturesFn = void (*)(GLsizei, GLuint*);
using GlDeleteTexturesFn = void (*)(GLsizei, const GLuint*);
using GlBindTextureFn = void (*)(GLenum, GLuint);
using GlTexParameteriFn = void (*)(GLenum, GLenum, GLint);
using GlTexImage2DFn = void (*)(GLenum,
                                GLint,
                                GLint,
                                GLsizei,
                                GLsizei,
                                GLint,
                                GLenum,
                                GLenum,
                                const void*);
using GlFramebufferTexture2DFn =
    void (*)(GLenum, GLenum, GLenum, GLuint, GLint);
using GlCheckFramebufferStatusFn = GLenum (*)(GLenum);
using GlClearColorFn = void (*)(GLfloat, GLfloat, GLfloat, GLfloat);
using GlClearFn = void (*)(GLbitfield);
using GlDisableFn = void (*)(GLenum);
using GlEnableFn = void (*)(GLenum);
using GlIsEnabledFn = GLboolean (*)(GLenum);
using GlBlitFramebufferFn = void (*)(GLint,
                                     GLint,
                                     GLint,
                                     GLint,
                                     GLint,
                                     GLint,
                                     GLint,
                                     GLint,
                                     GLbitfield,
                                     GLenum);

struct GlBackingStore {
  SurfaceBackend* backend = nullptr;
  ViewId view_id = kMainViewId;
  GLuint fbo = 0;
  GLuint texture = 0;
  int width = 0;
  int height = 0;
};

template <typename Fn>
Fn resolveProc(const SurfaceBackend& backend, const char* name) {
  return reinterpret_cast<Fn>(backend.resolveGlProc(name));
}

FlutterEngine asEngine(void* p) noexcept {
  return reinterpret_cast<FlutterEngine>(p);
}

FlutterEngineAOTData asAotData(void* p) noexcept {
  return reinterpret_cast<FlutterEngineAOTData>(p);
}

bool onMakeCurrent(void* user_data) {
  auto* host = static_cast<EngineHost*>(user_data);
  return host->backend().makeCurrent(kMainViewId);
}

bool onClearCurrent(void* user_data) {
  auto* host = static_cast<EngineHost*>(user_data);
  return host->backend().clearCurrent();
}

bool onPresent(void* user_data) {
  auto* host = static_cast<EngineHost*>(user_data);
  return host->presentViewIfVisible(kMainViewId);
}

uint32_t onFboCallback(void* /*user_data*/) { return 0; }

bool onMakeResourceCurrent(void* user_data) {
  auto* host = static_cast<EngineHost*>(user_data);
  return host->backend().makeResourceCurrent();
}

void* onGlProcResolver(void* user_data, const char* name) {
  auto* host = static_cast<EngineHost*>(user_data);
  return host->backend().resolveGlProc(name);
}

void destroyBackingStore(GlBackingStore* store) {
  if (store == nullptr) {
    return;
  }
  if (store->backend != nullptr && (store->fbo != 0 || store->texture != 0)) {
    // GL object deletes silently no-op (leaking ~16 MB per 2560x1600 RGBA8
    // FBO) if no context is current on this thread.
    if (store->backend->makeCurrent(store->view_id) ||
        store->backend->makeCurrent(kMainViewId)) {
      auto delete_fbo =
          resolveProc<GlDeleteFramebuffersFn>(*store->backend,
                                              "glDeleteFramebuffers");
      auto delete_tex =
          resolveProc<GlDeleteTexturesFn>(*store->backend, "glDeleteTextures");
      if (store->fbo != 0 && delete_fbo != nullptr) {
        delete_fbo(1, &store->fbo);
        store->fbo = 0;
      }
      if (store->texture != 0 && delete_tex != nullptr) {
        delete_tex(1, &store->texture);
        store->texture = 0;
      }
    }
  }
  delete store;
}

bool onCreateBackingStore(const FlutterBackingStoreConfig* config,
                          FlutterBackingStore* backing_store_out,
                          void* user_data) {
  auto* host = static_cast<EngineHost*>(user_data);
  SurfaceBackend& backend = host->backend();

  if (!backend.makeCurrent(config->view_id) &&
      !backend.makeCurrent(kMainViewId)) {
    return false;
  }

  auto gen_fbo = resolveProc<GlGenFramebuffersFn>(backend, "glGenFramebuffers");
  auto bind_fbo =
      resolveProc<GlBindFramebufferFn>(backend, "glBindFramebuffer");
  auto gen_tex = resolveProc<GlGenTexturesFn>(backend, "glGenTextures");
  auto bind_tex = resolveProc<GlBindTextureFn>(backend, "glBindTexture");
  auto tex_param = resolveProc<GlTexParameteriFn>(backend, "glTexParameteri");
  auto tex_image = resolveProc<GlTexImage2DFn>(backend, "glTexImage2D");
  auto fb_tex_2d =
      resolveProc<GlFramebufferTexture2DFn>(backend, "glFramebufferTexture2D");
  auto check_status =
      resolveProc<GlCheckFramebufferStatusFn>(backend,
                                              "glCheckFramebufferStatus");

  if (!gen_fbo || !bind_fbo || !gen_tex || !bind_tex || !tex_param ||
      !tex_image || !fb_tex_2d || !check_status) {
    return false;
  }

  const int width = static_cast<int>(config->size.width);
  const int height = static_cast<int>(config->size.height);
  if (width <= 0 || height <= 0) {
    return false;
  }

  auto* store = new GlBackingStore();
  store->backend = &backend;
  store->view_id = static_cast<ViewId>(config->view_id);
  store->width = width;
  store->height = height;

  gen_tex(1, &store->texture);
  bind_tex(GL_TEXTURE_2D, store->texture);
  tex_param(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
  tex_param(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
  tex_param(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
  tex_param(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
  tex_image(GL_TEXTURE_2D, 0, GL_RGBA8, width, height, 0, GL_RGBA,
            GL_UNSIGNED_BYTE, nullptr);

  gen_fbo(1, &store->fbo);
  bind_fbo(GL_FRAMEBUFFER, store->fbo);
  fb_tex_2d(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, store->texture,
            0);

  const GLenum status = check_status(GL_FRAMEBUFFER);
  bind_fbo(GL_FRAMEBUFFER, 0);
  bind_tex(GL_TEXTURE_2D, 0);

  if (status != GL_FRAMEBUFFER_COMPLETE) {
    destroyBackingStore(store);
    return false;
  }

  backing_store_out->struct_size = sizeof(FlutterBackingStore);
  backing_store_out->user_data = store;
  backing_store_out->type = kFlutterBackingStoreTypeOpenGL;
  backing_store_out->open_gl.type = kFlutterOpenGLTargetTypeFramebuffer;
  backing_store_out->open_gl.framebuffer.target = GL_RGBA8;
  backing_store_out->open_gl.framebuffer.name = store->fbo;
  backing_store_out->open_gl.framebuffer.user_data = store;
  // Ownership is transferred to collect_backing_store_callback; setting
  // destruction_callback too causes a double-free when a render target is
  // destroyed (e.g. on output/resolution change).
  backing_store_out->open_gl.framebuffer.destruction_callback = nullptr;
  return true;
}

bool onCollectBackingStore(const FlutterBackingStore* renderer,
                           void* /*user_data*/) {
  if (renderer == nullptr) {
    return true;
  }
  destroyBackingStore(static_cast<GlBackingStore*>(renderer->user_data));
  return true;
}

bool onPresentView(const FlutterPresentViewInfo* info) {
  auto* host = static_cast<EngineHost*>(info->user_data);
  const ViewId view_id = static_cast<ViewId>(info->view_id);

  // Never swap buffers on a hidden view (0 frames submitted while hidden).
  if (!host->isViewVisible(view_id)) {
    return true;
  }

  SurfaceBackend& backend = host->backend();
  if (!backend.makeCurrent(view_id)) {
    return false;
  }

  auto bind_fbo =
      resolveProc<GlBindFramebufferFn>(backend, "glBindFramebuffer");
  auto blit_fbo =
      resolveProc<GlBlitFramebufferFn>(backend, "glBlitFramebuffer");
  auto clear_color = resolveProc<GlClearColorFn>(backend, "glClearColor");
  auto clear = resolveProc<GlClearFn>(backend, "glClear");
  auto disable = resolveProc<GlDisableFn>(backend, "glDisable");
  auto enable = resolveProc<GlEnableFn>(backend, "glEnable");
  auto is_enabled = resolveProc<GlIsEnabledFn>(backend, "glIsEnabled");

  if (bind_fbo != nullptr) {
    const bool scissor_was_enabled =
        is_enabled != nullptr && is_enabled(GL_SCISSOR_TEST) == GL_TRUE;
    if (scissor_was_enabled && disable != nullptr) {
      disable(GL_SCISSOR_TEST);
    }

    bind_fbo(GL_DRAW_FRAMEBUFFER, 0);
    // Always clear the ARGB32 overlay view (or any empty frame) to
    // transparent so stale pixels never linger on STEAM_OVERLAY.
    if ((view_id == kGuideViewId || info->layers_count == 0) &&
        clear_color != nullptr && clear != nullptr) {
      clear_color(0.0f, 0.0f, 0.0f, 0.0f);
      clear(GL_COLOR_BUFFER_BIT);
    }

    if (blit_fbo != nullptr) {
      for (size_t i = 0; i < info->layers_count; ++i) {
        const FlutterLayer* layer = info->layers[i];
        if (layer == nullptr ||
            layer->type != kFlutterLayerContentTypeBackingStore ||
            layer->backing_store == nullptr) {
          continue;
        }
        auto* store =
            static_cast<GlBackingStore*>(layer->backing_store->user_data);
        if (store == nullptr || store->fbo == 0) {
          continue;
        }
        const GLint dst_x = static_cast<GLint>(layer->offset.x);
        const GLint dst_y = static_cast<GLint>(layer->offset.y);
        const GLint dst_w = static_cast<GLint>(layer->size.width);
        const GLint dst_h = static_cast<GLint>(layer->size.height);

        bind_fbo(GL_READ_FRAMEBUFFER, store->fbo);
        bind_fbo(GL_DRAW_FRAMEBUFFER, 0);
        blit_fbo(0, 0, store->width, store->height, dst_x, dst_y, dst_x + dst_w,
                 dst_y + dst_h, GL_COLOR_BUFFER_BIT, GL_NEAREST);
      }
    }

    if (scissor_was_enabled && enable != nullptr) {
      enable(GL_SCISSOR_TEST);
    }
    bind_fbo(GL_FRAMEBUFFER, 0);
  }

  return host->presentViewIfVisible(view_id);
}

void onAddViewResult(const FlutterAddViewResult* result) {
  if (result != nullptr && !result->added) {
    std::cerr << "[embedder] FlutterEngineAddView failed for view_id="
              << result->user_data << '\n';
  }
}

struct TaskRunnerBridge {
  EventLoop* loop = nullptr;
  FlutterEngine engine = nullptr;
};

bool onRunsTaskOnCurrentThread(void* user_data) {
  auto* bridge = static_cast<TaskRunnerBridge*>(user_data);
  return bridge->loop->isCurrentThread();
}

void onPostTask(FlutterTask task, uint64_t target_time_nanos, void* user_data) {
  auto* bridge = static_cast<TaskRunnerBridge*>(user_data);
  const uint64_t flutter_now = FlutterEngineGetCurrentTime();
  uint64_t loop_target_ns = 0;
  if (target_time_nanos > flutter_now) {
    loop_target_ns =
        EventLoop::monotonicNowNs() + (target_time_nanos - flutter_now);
  }
  bridge->loop->postTask(loop_target_ns, [bridge, task]() {
    if (bridge->engine != nullptr) {
      FlutterEngineRunTask(bridge->engine, &task);
    }
  });
}

// Bridges Flutter platform messages to EngineHost's injectable handler.
PlatformMessageHandler* g_active_message_handler = nullptr;

void onPlatformMessage(const FlutterPlatformMessage* message,
                       void* /*user_data*/) {
  if (message == nullptr || g_active_message_handler == nullptr ||
      !*g_active_message_handler) {
    return;
  }
  PlatformMessage msg;
  msg.channel = message->channel != nullptr ? message->channel : "";
  msg.data = message->message;
  msg.size = message->message_size;
  msg.response_handle = message->response_handle;
  (*g_active_message_handler)(msg);
}

TaskRunnerBridge g_platform_runner_bridge{};

}  // namespace
#endif  // HAVE_FLUTTER_ENGINE

EngineHost::EngineHost(SurfaceBackend& backend, EventLoop& event_loop)
    : backend_(backend), event_loop_(event_loop) {}

EngineHost::~EngineHost() { shutdown(); }

void EngineHost::setPlatformMessageHandler(PlatformMessageHandler handler) {
  message_handler_ = std::move(handler);
#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
  if (running_) {
    g_active_message_handler = &message_handler_;
  }
#endif
}

bool EngineHost::start(const EngineHostConfig& config) {
  if (running_) {
    return true;
  }

  if (!backend_.initialize()) {
    std::cerr << "[embedder] SurfaceBackend::initialize() failed\n";
    return false;
  }

  if (!backend_.createView(kMainViewId, SurfaceRole::kMain)) {
    std::cerr << "[embedder] SurfaceBackend::createView(main) failed\n";
    return false;
  }

  view_modes_[kMainViewId] = SurfaceMode::kInteractive;
  registerBackendFds();

#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
  FlutterRendererConfig renderer_config{};
  renderer_config.type = kOpenGL;
  renderer_config.open_gl.struct_size = sizeof(FlutterOpenGLRendererConfig);
  renderer_config.open_gl.make_current = onMakeCurrent;
  renderer_config.open_gl.clear_current = onClearCurrent;
  renderer_config.open_gl.present = onPresent;
  renderer_config.open_gl.fbo_callback = onFboCallback;
  renderer_config.open_gl.make_resource_current = onMakeResourceCurrent;
  renderer_config.open_gl.gl_proc_resolver = onGlProcResolver;

  FlutterCompositor compositor{};
  compositor.struct_size = sizeof(FlutterCompositor);
  compositor.user_data = this;
  compositor.create_backing_store_callback = onCreateBackingStore;
  compositor.collect_backing_store_callback = onCollectBackingStore;
  compositor.present_view_callback = onPresentView;

  g_platform_runner_bridge.loop = &event_loop_;
  g_platform_runner_bridge.engine = nullptr;

  FlutterTaskRunnerDescription platform_runner{};
  platform_runner.struct_size = sizeof(FlutterTaskRunnerDescription);
  platform_runner.user_data = &g_platform_runner_bridge;
  platform_runner.runs_task_on_current_thread_callback =
      onRunsTaskOnCurrentThread;
  platform_runner.post_task_callback = onPostTask;
  platform_runner.identifier = 1;

  FlutterCustomTaskRunners custom_task_runners{};
  custom_task_runners.struct_size = sizeof(FlutterCustomTaskRunners);
  custom_task_runners.platform_task_runner = &platform_runner;

  FlutterEngineAOTData aot_data = nullptr;
  if (!config.aot_path.empty() && FlutterEngineRunsAOTCompiledDartCode()) {
    FlutterEngineAOTDataSource source{};
    source.type = kFlutterEngineAOTDataSourceTypeElfPath;
    source.elf_path = config.aot_path.c_str();
    const auto aot_result = FlutterEngineCreateAOTData(&source, &aot_data);
    if (aot_result != kSuccess) {
      std::cerr << "[embedder] FlutterEngineCreateAOTData failed (code "
                << static_cast<int>(aot_result) << ")\n";
      g_platform_runner_bridge.loop = nullptr;
      unregisterBackendFds();
      return false;
    }
  }

  std::vector<const char*> argv;
  argv.reserve(config.dart_entrypoint_args.size());
  for (const auto& arg : config.dart_entrypoint_args) {
    argv.push_back(arg.c_str());
  }

  g_active_message_handler = &message_handler_;

  FlutterProjectArgs project_args{};
  project_args.struct_size = sizeof(FlutterProjectArgs);
  project_args.assets_path = config.assets_path.c_str();
  project_args.icu_data_path = config.icu_path.c_str();
  project_args.aot_data = aot_data;
  project_args.command_line_argc = static_cast<int>(argv.size());
  project_args.command_line_argv = argv.empty() ? nullptr : argv.data();
  project_args.platform_message_callback = onPlatformMessage;
  project_args.custom_task_runners = &custom_task_runners;
  project_args.compositor = &compositor;

  FlutterEngine engine = nullptr;
  const auto result = FlutterEngineRun(
      FLUTTER_ENGINE_VERSION, &renderer_config, &project_args, this, &engine);
  if (result != kSuccess || engine == nullptr) {
    std::cerr << "[embedder] FlutterEngineRun failed (code "
              << static_cast<int>(result) << ")\n";
    g_active_message_handler = nullptr;
    g_platform_runner_bridge.loop = nullptr;
    if (aot_data != nullptr) {
      FlutterEngineCollectAOTData(aot_data);
    }
    unregisterBackendFds();
    return false;
  }

  engine_ = engine;
  aot_data_ = aot_data;
  g_platform_runner_bridge.engine = engine;
#else
  (void)config;
#endif

  running_ = true;
  sendWindowMetrics(kMainViewId);
  backend_.setPointerEventHandler(
      [this](const std::vector<NormalizedPointerEvent>& events) {
        sendPointerEvents(events);
      });
  backend_.setResizeHandler(
      [this](ViewId id, SurfaceSize) { sendWindowMetrics(id); });
  return true;
}

void EngineHost::shutdown() {
  if (!running_ && engine_ == nullptr && aot_data_ == nullptr) {
    return;
  }

#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
  if (engine_ != nullptr) {
    FlutterEngineShutdown(asEngine(engine_));
    engine_ = nullptr;
  }
  if (aot_data_ != nullptr) {
    FlutterEngineCollectAOTData(asAotData(aot_data_));
    aot_data_ = nullptr;
  }
  g_platform_runner_bridge.engine = nullptr;
  g_platform_runner_bridge.loop = nullptr;
  g_active_message_handler = nullptr;
#endif

  unregisterBackendFds();
  backend_.clearCurrent();
  view_modes_.clear();
  guide_view_created_ = false;
  running_ = false;
}

bool EngineHost::isViewVisible(ViewId view_id) const noexcept {
  const auto it = view_modes_.find(view_id);
  return it != view_modes_.end() && it->second != SurfaceMode::kHidden;
}

bool EngineHost::createGuideView() {
  if (!running_) {
    return false;
  }
  if (guide_view_created_) {
    return true;
  }

  if (!backend_.createView(kGuideViewId, SurfaceRole::kGuide)) {
    std::cerr << "[embedder] SurfaceBackend::createView(guide) failed\n";
    return false;
  }

  view_modes_[kGuideViewId] = SurfaceMode::kHidden;

#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
  if (engine_ != nullptr) {
    const SurfaceSize sz = backend_.size(kGuideViewId);
    FlutterWindowMetricsEvent metrics{};
    metrics.struct_size = sizeof(FlutterWindowMetricsEvent);
    metrics.view_id = static_cast<FlutterViewId>(kGuideViewId);
    metrics.width = static_cast<size_t>(sz.physicalWidth() > 0
                                            ? sz.physicalWidth()
                                            : 1);
    metrics.height = static_cast<size_t>(sz.physicalHeight() > 0
                                             ? sz.physicalHeight()
                                             : 1);
    metrics.pixel_ratio = sz.pixel_ratio > 0.0 ? sz.pixel_ratio : 1.0;

    FlutterAddViewInfo info{};
    info.struct_size = sizeof(FlutterAddViewInfo);
    info.view_id = static_cast<FlutterViewId>(kGuideViewId);
    info.view_metrics = &metrics;
    info.user_data = reinterpret_cast<void*>(static_cast<intptr_t>(kGuideViewId));
    info.add_view_callback = onAddViewResult;

    const auto result = FlutterEngineAddView(asEngine(engine_), &info);
    if (result != kSuccess) {
      std::cerr << "[embedder] FlutterEngineAddView failed (code "
                << static_cast<int>(result) << ")\n";
      return false;
    }
  }
#endif

  guide_view_created_ = true;
  return true;
}

void EngineHost::setGuideVisible(SurfaceMode mode) {
  if (!running_) {
    return;
  }
  if (!guide_view_created_ && mode != SurfaceMode::kHidden) {
    if (!createGuideView()) {
      return;
    }
  }
  if (!guide_view_created_) {
    return;
  }

  const auto prev_it = view_modes_.find(kGuideViewId);
  const bool was_visible =
      prev_it != view_modes_.end() && prev_it->second != SurfaceMode::kHidden;

  view_modes_[kGuideViewId] = mode;
  backend_.setVisible(kGuideViewId, mode);
  if (mode != SurfaceMode::kHidden) {
    sendWindowMetrics(kGuideViewId);
  } else if (was_visible) {
#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
    if (engine_ != nullptr) {
      // Prompt Skia/Impeller to purge cached glyph/image/FBO resources while
      // the Guide overlay is hidden.
      FlutterEngineNotifyLowMemoryWarning(asEngine(engine_));
    }
#endif
  }
}

bool EngineHost::sendWindowMetrics(ViewId view_id) {
  if (!running_) {
    return false;
  }
  const SurfaceSize sz = backend_.size(view_id);
  if (!sz.isValid()) {
    return false;
  }

#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
  if (engine_ == nullptr) {
    return false;
  }
  FlutterWindowMetricsEvent metrics{};
  metrics.struct_size = sizeof(FlutterWindowMetricsEvent);
  metrics.view_id = static_cast<FlutterViewId>(view_id);
  metrics.width = static_cast<size_t>(sz.physicalWidth());
  metrics.height = static_cast<size_t>(sz.physicalHeight());
  metrics.pixel_ratio = sz.pixel_ratio > 0.0 ? sz.pixel_ratio : 1.0;
  return FlutterEngineSendWindowMetricsEvent(asEngine(engine_), &metrics) ==
         kSuccess;
#else
  return true;
#endif
}

bool EngineHost::sendPointerEvents(
    const std::vector<NormalizedPointerEvent>& events) {
  if (!running_ || events.empty()) {
    return false;
  }
#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
  if (engine_ == nullptr) {
    return false;
  }
  std::vector<FlutterPointerEvent> flutter_events;
  flutter_events.reserve(events.size());
  for (const auto& e : events) {
    FlutterPointerEvent fe{};
    fe.struct_size = sizeof(FlutterPointerEvent);
    switch (e.phase) {
      case PointerPhase::kAdd:
        fe.phase = kAdd;
        break;
      case PointerPhase::kRemove:
        fe.phase = kRemove;
        break;
      case PointerPhase::kDown:
        fe.phase = kDown;
        break;
      case PointerPhase::kMove:
        fe.phase = kMove;
        break;
      case PointerPhase::kUp:
        fe.phase = kUp;
        break;
      case PointerPhase::kHover:
        fe.phase = kHover;
        break;
      case PointerPhase::kCancel:
        fe.phase = kCancel;
        break;
    }
    fe.timestamp = static_cast<size_t>(
        e.timestamp_us > 0 ? e.timestamp_us : 0);
    fe.x = e.x;
    fe.y = e.y;
    fe.device = e.device_id;
    fe.device_kind = e.kind == PointerDeviceKind::kTouch
                         ? kFlutterPointerDeviceKindTouch
                         : kFlutterPointerDeviceKindMouse;
    fe.buttons = e.buttons;
    fe.view_id = static_cast<FlutterViewId>(e.view_id);
    flutter_events.push_back(fe);
  }
  return FlutterEngineSendPointerEvent(asEngine(engine_), flutter_events.data(),
                                       flutter_events.size()) == kSuccess;
#else
  return true;
#endif
}

bool EngineHost::sendPlatformMessageResponse(const void* response_handle,
                                             const uint8_t* data,
                                             size_t size) {
  if (!running_ || response_handle == nullptr) {
    return false;
  }
#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
  if (engine_ == nullptr) {
    return false;
  }
  const auto* handle =
      static_cast<const FlutterPlatformMessageResponseHandle*>(response_handle);
  return FlutterEngineSendPlatformMessageResponse(asEngine(engine_), handle,
                                                  data, size) == kSuccess;
#else
  (void)data;
  (void)size;
  return false;
#endif
}

bool EngineHost::presentViewIfVisible(ViewId view_id) {
  if (!isViewVisible(view_id)) {
    return true;
  }
  return backend_.present(view_id);
}

void EngineHost::registerBackendFds() {
  for (int fd : backend_.pollFds()) {
    if (event_loop_.addFd(fd, EPOLLIN, [this](int, uint32_t) {
          backend_.dispatchEvents();
        })) {
      registered_fds_.push_back(fd);
    }
  }
}

void EngineHost::unregisterBackendFds() {
  for (int fd : registered_fds_) {
    event_loop_.removeFd(fd);
  }
  registered_fds_.clear();
}

}  // namespace switch_launcher::embedder
