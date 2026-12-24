#include "engine_host.h"

#include <iostream>
#include <optional>
#include <type_traits>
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
  GLuint fbo = 0;
  GLuint texture = 0;
  int width = 0;
  int height = 0;
};

// The GL entry points used by the compositor, looked up on first use: they are
// the same for every context of the process. Any of them may be null.
struct GlProcs {
  explicit GlProcs(const SurfaceBackend& backend) {
    const auto load = [&backend](auto& fn, const char* name) {
      fn = reinterpret_cast<std::remove_reference_t<decltype(fn)>>(
          backend.resolveGlProc(name));
    };
    load(gen_framebuffers, "glGenFramebuffers");
    load(delete_framebuffers, "glDeleteFramebuffers");
    load(bind_framebuffer, "glBindFramebuffer");
    load(gen_textures, "glGenTextures");
    load(delete_textures, "glDeleteTextures");
    load(bind_texture, "glBindTexture");
    load(tex_parameteri, "glTexParameteri");
    load(tex_image_2d, "glTexImage2D");
    load(framebuffer_texture_2d, "glFramebufferTexture2D");
    load(check_framebuffer_status, "glCheckFramebufferStatus");
    load(blit_framebuffer, "glBlitFramebuffer");
    load(clear_color, "glClearColor");
    load(clear, "glClear");
    load(disable, "glDisable");
    load(enable, "glEnable");
    load(is_enabled, "glIsEnabled");
  }

  GlGenFramebuffersFn gen_framebuffers = nullptr;
  GlDeleteFramebuffersFn delete_framebuffers = nullptr;
  GlBindFramebufferFn bind_framebuffer = nullptr;
  GlGenTexturesFn gen_textures = nullptr;
  GlDeleteTexturesFn delete_textures = nullptr;
  GlBindTextureFn bind_texture = nullptr;
  GlTexParameteriFn tex_parameteri = nullptr;
  GlTexImage2DFn tex_image_2d = nullptr;
  GlFramebufferTexture2DFn framebuffer_texture_2d = nullptr;
  GlCheckFramebufferStatusFn check_framebuffer_status = nullptr;
  GlBlitFramebufferFn blit_framebuffer = nullptr;
  GlClearColorFn clear_color = nullptr;
  GlClearFn clear = nullptr;
  GlDisableFn disable = nullptr;
  GlEnableFn enable = nullptr;
  GlIsEnabledFn is_enabled = nullptr;
};

const GlProcs& glProcs(const SurfaceBackend& backend) {
  static const GlProcs procs(backend);
  return procs;
}

FlutterEngine asEngine(void* p) noexcept {
  return reinterpret_cast<FlutterEngine>(p);
}

FlutterEngineAOTData asAotData(void* p) noexcept {
  return reinterpret_cast<FlutterEngineAOTData>(p);
}

bool onMakeCurrent(void* user_data) {
  auto* host = static_cast<EngineHost*>(user_data);
  return host->backend().makeCurrent();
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

void updateLocales(FlutterEngine engine, const std::vector<Locale>& locales) {
  if (locales.empty()) {
    return;
  }
  std::vector<FlutterLocale> flutter_locales;
  flutter_locales.reserve(locales.size());
  for (const Locale& locale : locales) {
    FlutterLocale value{};
    value.struct_size = sizeof(FlutterLocale);
    value.language_code = locale.language.c_str();
    value.country_code =
        locale.country.empty() ? nullptr : locale.country.c_str();
    flutter_locales.push_back(value);
  }
  std::vector<const FlutterLocale*> pointers;
  pointers.reserve(flutter_locales.size());
  for (const FlutterLocale& value : flutter_locales) {
    pointers.push_back(&value);
  }
  if (FlutterEngineUpdateLocales(engine, pointers.data(), pointers.size()) !=
      kSuccess) {
    std::cerr << "[embedder] FlutterEngineUpdateLocales failed\n";
  }
}

void destroyBackingStore(GlBackingStore* store) {
  if (store == nullptr) {
    return;
  }
  if (store->backend != nullptr && (store->fbo != 0 || store->texture != 0)) {
    // GL object deletes silently no-op (leaking ~16 MB per 2560x1600 RGBA8
    // FBO) if no context is current on this thread.
    if (store->backend->makeCurrent()) {
      const GlProcs& gl = glProcs(*store->backend);
      const auto delete_fbo = gl.delete_framebuffers;
      const auto delete_tex = gl.delete_textures;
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

  if (!backend.makeCurrent()) {
    return false;
  }

  const GlProcs& gl = glProcs(backend);
  const auto gen_fbo = gl.gen_framebuffers;
  const auto bind_fbo = gl.bind_framebuffer;
  const auto gen_tex = gl.gen_textures;
  const auto bind_tex = gl.bind_texture;
  const auto tex_param = gl.tex_parameteri;
  const auto tex_image = gl.tex_image_2d;
  const auto fb_tex_2d = gl.framebuffer_texture_2d;
  const auto check_status = gl.check_framebuffer_status;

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

  SurfaceBackend& backend = host->backend();
  // The backend skips hidden views without running the blit.
  // Two captures at most: std::function then does not allocate each frame.
  return backend.presentFrame(view_id, [&backend, info] {
    const GlProcs& gl = glProcs(backend);
    const auto bind_fbo = gl.bind_framebuffer;
    const auto blit_fbo = gl.blit_framebuffer;
    const auto clear_color = gl.clear_color;
    const auto clear = gl.clear;
    const auto disable = gl.disable;
    const auto enable = gl.enable;
    const auto is_enabled = gl.is_enabled;

    if (bind_fbo != nullptr) {
      const bool scissor_was_enabled =
          is_enabled != nullptr && is_enabled(GL_SCISSOR_TEST) == GL_TRUE;
      if (scissor_was_enabled && disable != nullptr) {
        disable(GL_SCISSOR_TEST);
      }

      bind_fbo(GL_DRAW_FRAMEBUFFER, 0);
      // Always clear the ARGB32 overlay view (or any empty frame) to
      // transparent so stale pixels never linger on STEAM_OVERLAY.
      if ((info->view_id == kGuideViewId || info->layers_count == 0) &&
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
  });
}

void onAddViewResult(const FlutterAddViewResult* result) {
  if (result != nullptr && !result->added) {
    std::cerr << "[embedder] FlutterEngineAddView failed for view_id="
              << result->user_data << '\n';
  }
}

bool onRunsTaskOnCurrentThread(void* user_data) {
  auto* host = static_cast<EngineHost*>(user_data);
  return host->eventLoop().isCurrentThread();
}

void onPostTask(FlutterTask task, uint64_t target_time_nanos, void* user_data) {
  auto* host = static_cast<EngineHost*>(user_data);
  const uint64_t flutter_now = FlutterEngineGetCurrentTime();
  uint64_t loop_target_ns = 0;
  if (target_time_nanos > flutter_now) {
    loop_target_ns =
        EventLoop::monotonicNowNs() + (target_time_nanos - flutter_now);
  }
  host->eventLoop().postTask(loop_target_ns, [host, task]() {
    if (host->engine() != nullptr) {
      FlutterEngineRunTask(asEngine(host->engine()), &task);
    }
  });
}

void onVsyncRequest(void* user_data, intptr_t baton) {
  static_cast<EngineHost*>(user_data)->requestVsync(baton);
}

void onPlatformMessage(const FlutterPlatformMessage* message, void* user_data) {
  if (message == nullptr) {
    return;
  }
  PlatformMessage msg;
  msg.channel = message->channel != nullptr ? message->channel : "";
  msg.data = message->message;
  msg.size = message->message_size;
  msg.response_handle = message->response_handle;
  static_cast<EngineHost*>(user_data)->handlePlatformMessage(msg);
}

}  // namespace
#endif  // HAVE_FLUTTER_ENGINE

EngineHost::EngineHost(SurfaceBackend& backend, EventLoop& event_loop)
    : backend_(backend), event_loop_(event_loop) {}

EngineHost::~EngineHost() { shutdown(); }

void EngineHost::setPlatformMessageHandler(PlatformMessageHandler handler) {
  message_handler_ = std::move(handler);
}

void EngineHost::handlePlatformMessage(const PlatformMessage& message) {
  if (message_handler_) {
    message_handler_(message);
  }
}

void EngineHost::setStopHandler(StopHandler handler) {
  stop_handler_ = std::move(handler);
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

  registerBackendFds();
  {
    const std::lock_guard<std::mutex> lock(pacer_mutex_);
    pacer_ = FramePacer{};
  }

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

  FlutterTaskRunnerDescription platform_runner{};
  platform_runner.struct_size = sizeof(FlutterTaskRunnerDescription);
  platform_runner.user_data = this;
  platform_runner.runs_task_on_current_thread_callback =
      onRunsTaskOnCurrentThread;
  platform_runner.post_task_callback = onPostTask;
  platform_runner.identifier = 1;

  FlutterCustomTaskRunners custom_task_runners{};
  custom_task_runners.struct_size = sizeof(FlutterCustomTaskRunners);
  custom_task_runners.platform_task_runner = &platform_runner;

  FlutterEngineAOTData aot_data = nullptr;
  if (FlutterEngineRunsAOTCompiledDartCode()) {
    // FlutterEngineRun segfaults rather than fail without a Dart snapshot.
    if (config.aot_path.empty()) {
      std::cerr << "[embedder] this engine needs an AOT library (--aot)\n";
      unregisterBackendFds();
      return false;
    }
    FlutterEngineAOTDataSource source{};
    source.type = kFlutterEngineAOTDataSourceTypeElfPath;
    source.elf_path = config.aot_path.c_str();
    const auto aot_result = FlutterEngineCreateAOTData(&source, &aot_data);
    if (aot_result != kSuccess) {
      std::cerr << "[embedder] FlutterEngineCreateAOTData failed (code "
                << static_cast<int>(aot_result) << ")\n";
      unregisterBackendFds();
      return false;
    }
  }

  std::vector<const char*> argv;
  argv.reserve(config.dart_entrypoint_args.size());
  for (const auto& arg : config.dart_entrypoint_args) {
    argv.push_back(arg.c_str());
  }

  FlutterProjectArgs project_args{};
  project_args.struct_size = sizeof(FlutterProjectArgs);
  project_args.assets_path = config.assets_path.c_str();
  project_args.icu_data_path = config.icu_path.c_str();
  project_args.aot_data = aot_data;
  project_args.command_line_argc = static_cast<int>(argv.size());
  project_args.command_line_argv = argv.empty() ? nullptr : argv.data();
  project_args.platform_message_callback = onPlatformMessage;
  project_args.vsync_callback = onVsyncRequest;
  project_args.custom_task_runners = &custom_task_runners;
  project_args.compositor = &compositor;

  FlutterEngine engine = nullptr;
  const auto result = FlutterEngineRun(
      FLUTTER_ENGINE_VERSION, &renderer_config, &project_args, this, &engine);
  if (result != kSuccess || engine == nullptr) {
    std::cerr << "[embedder] FlutterEngineRun failed (code "
              << static_cast<int>(result) << ")\n";
    if (aot_data != nullptr) {
      FlutterEngineCollectAOTData(aot_data);
    }
    unregisterBackendFds();
    return false;
  }

  running_ = Running{.engine = engine, .aot_data = aot_data};
  updateLocales(engine, config.locales);
#else
  (void)config;
  running_ = Running{};
#endif

  updateDisplay();
  sendWindowMetrics(kMainViewId);
  backend_.setFrameDoneHandler([this] { onFrameDone(); });
  backend_.setDisplayChangedHandler([this] { updateDisplay(); });
  backend_.setPointerEventHandler(
      [this](const std::vector<NormalizedPointerEvent>& events) {
        sendPointerEvents(events);
      });
  backend_.setKeyboardHandler(
      [this](const KeyboardInput& input) { handleKeyboard(input); });
  backend_.setViewChangedHandler([this](ViewId id) { refreshView(id); });
  backend_.setStopHandler([this](StopReason reason) {
    if (reason == StopReason::kDisplayLost) {
      // A dead fd stays readable. Removed from a task: the backend reports
      // from within the loop's source callbacks.
      event_loop_.postTask(0, [this] { unregisterBackendFds(); });
    }
    if (stop_handler_) {
      stop_handler_(reason);
    }
  });
  return true;
}

void EngineHost::shutdown() {
  if (!running_) {
    return;
  }

  // The engine wants its batons back before it shuts down.
  std::optional<FramePacer::Vsync> vsync;
  {
    const std::lock_guard<std::mutex> lock(pacer_mutex_);
    vsync = pacer_.stop(EventLoop::monotonicNowNs());
  }
  answerVsync(vsync);

#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
  if (running_->engine != nullptr) {
    FlutterEngineShutdown(asEngine(running_->engine));
  }
  if (running_->aot_data != nullptr) {
    FlutterEngineCollectAOTData(asAotData(running_->aot_data));
  }
#endif

  unregisterBackendFds();
  backend_.clearCurrent();
  running_.reset();
}

bool EngineHost::isViewVisible(ViewId view_id) const {
  const auto view = backend_.view(view_id);
  return view && view->isVisible();
}

bool EngineHost::createGuideView() {
  if (!running_) {
    return false;
  }
  if (!backend_.view(kGuideViewId) &&
      !backend_.createView(kGuideViewId, SurfaceRole::kGuide)) {
    std::cerr << "[embedder] SurfaceBackend::createView(guide) failed\n";
    return false;
  }
  if (running_->guide_view_added) {
    return true;
  }

#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
  if (running_->engine != nullptr) {
    const auto view = backend_.view(kGuideViewId);
    const SurfaceSize sz = view ? view->size : SurfaceSize{};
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

    const auto result = FlutterEngineAddView(asEngine(running_->engine), &info);
    if (result != kSuccess) {
      std::cerr << "[embedder] FlutterEngineAddView failed (code "
                << static_cast<int>(result) << ")\n";
      return false;
    }
  }
#endif

  running_->guide_view_added = true;
  return true;
}

void EngineHost::setGuideVisible(SurfaceMode mode) {
  if (!running_) {
    return;
  }
  if (mode != SurfaceMode::kHidden && !createGuideView()) {
    return;
  }
  const auto view = backend_.view(kGuideViewId);
  if (!view) {
    return;
  }

  backend_.setVisible(kGuideViewId, mode);
  if (mode != SurfaceMode::kHidden) {
    refreshView(kGuideViewId);
  } else if (view->isVisible()) {
#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
    if (running_->engine != nullptr) {
      // Prompt Skia/Impeller to purge cached glyph/image/FBO resources while
      // the Guide overlay is hidden.
      FlutterEngineNotifyLowMemoryWarning(asEngine(running_->engine));
    }
#endif
  }
}

bool EngineHost::sendWindowMetrics(ViewId view_id) {
  if (!running_) {
    return false;
  }
  // Before its configure a view only has a made-up size: the backend reports
  // the real one.
  const auto view = backend_.view(view_id);
  if (!view || view->awaitsConfigure() || !view->size.isValid()) {
    return false;
  }

#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
  if (running_->engine == nullptr) {
    return false;
  }
  const SurfaceSize sz = view->size;
  FlutterWindowMetricsEvent metrics{};
  metrics.struct_size = sizeof(FlutterWindowMetricsEvent);
  metrics.view_id = static_cast<FlutterViewId>(view_id);
  metrics.width = static_cast<size_t>(sz.physicalWidth());
  metrics.height = static_cast<size_t>(sz.physicalHeight());
  metrics.pixel_ratio = sz.pixel_ratio > 0.0 ? sz.pixel_ratio : 1.0;
  return FlutterEngineSendWindowMetricsEvent(asEngine(running_->engine), &metrics) ==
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
  if (running_->engine == nullptr) {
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
    if (e.scroll_x != 0.0 || e.scroll_y != 0.0) {
      fe.signal_kind = kFlutterPointerSignalKindScroll;
      fe.scroll_delta_x = e.scroll_x;
      fe.scroll_delta_y = e.scroll_y;
    }
    fe.view_id = static_cast<FlutterViewId>(e.view_id);
    flutter_events.push_back(fe);
  }
  return FlutterEngineSendPointerEvent(asEngine(running_->engine), flutter_events.data(),
                                       flutter_events.size()) == kSuccess;
#else
  return true;
#endif
}

void EngineHost::handleKeyboard(const KeyboardInput& input) {
  if (!running_) {
    return;
  }
  const bool was_focused = running_->keyboard.focusedView().has_value();
  const auto output =
      running_->keyboard.handle(input, EventLoop::monotonicNowNs());
  const bool focused = running_->keyboard.focusedView().has_value();
  if (focused && !was_focused) {
    // Before the keys, which a parked focus would miss.
    updateLifecycle();
  }
  applyKeyboard(output);
  if (!focused && was_focused) {
    // Later: the focus may only be moving from one of our views to the other.
    event_loop_.postTask(0, [this] { updateLifecycle(); });
  }
}

void EngineHost::updateLifecycle() {
  if (!running_) {
    return;
  }
  const auto next = lifecycleChange(
      running_->lifecycle, running_->keyboard.focusedView().has_value());
  if (!next) {
    return;
  }
  running_->lifecycle = next;
  switch (*next) {
    case AppLifecycle::kResumed:
      sendMessage("flutter/lifecycle", "AppLifecycleState.resumed");
      break;
    case AppLifecycle::kInactive:
      sendMessage("flutter/lifecycle", "AppLifecycleState.inactive");
      break;
  }
}

void EngineHost::applyKeyboard(const Keyboard::Output& output) {
  for (const KeyEvent& event : output.events) {
    sendKeyEvent(event);
  }
  if (output.wake_at_ns) {
    // A task for a repetition since cancelled finds nothing due.
    event_loop_.postTask(*output.wake_at_ns, [this] {
      if (running_) {
        applyKeyboard(running_->keyboard.tick(EventLoop::monotonicNowNs()));
      }
    });
  }
}

void EngineHost::sendKeyEvent(const KeyEvent& event) {
#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
  if (!running_ || running_->engine == nullptr) {
    return;
  }
  FlutterKeyEvent fe{};
  fe.struct_size = sizeof(FlutterKeyEvent);
  fe.timestamp = static_cast<double>(FlutterEngineGetCurrentTime() / 1000);
  switch (event.phase) {
    case KeyPhase::kDown:
      fe.type = kFlutterKeyEventTypeDown;
      break;
    case KeyPhase::kUp:
      fe.type = kFlutterKeyEventTypeUp;
      break;
    case KeyPhase::kRepeat:
      fe.type = kFlutterKeyEventTypeRepeat;
      break;
  }
  fe.physical = event.physical_key;
  fe.logical = event.logical_key;
  fe.character = event.character.empty() ? nullptr : event.character.c_str();
  fe.synthesized = event.synthesized;
  fe.device_type = kFlutterKeyEventDeviceTypeKeyboard;
  FlutterEngineSendKeyEvent(asEngine(running_->engine), &fe, nullptr, nullptr);

  // The framework holds the key data until this message.
  sendMessage("flutter/keyevent", keyMessageJson(event));
#else
  (void)event;
#endif
}

void EngineHost::sendMessage(const char* channel, std::string_view data) {
#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
  if (!running_ || running_->engine == nullptr) {
    return;
  }
  FlutterPlatformMessage message{};
  message.struct_size = sizeof(FlutterPlatformMessage);
  message.channel = channel;
  message.message = reinterpret_cast<const uint8_t*>(data.data());
  message.message_size = data.size();
  FlutterEngineSendPlatformMessage(asEngine(running_->engine), &message);
#else
  (void)channel;
  (void)data;
#endif
}

bool EngineHost::sendPlatformMessageResponse(const void* response_handle,
                                             const uint8_t* data,
                                             size_t size) {
  if (!running_ || response_handle == nullptr) {
    return false;
  }
#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
  if (running_->engine == nullptr) {
    return false;
  }
  const auto* handle =
      static_cast<const FlutterPlatformMessageResponseHandle*>(response_handle);
  return FlutterEngineSendPlatformMessageResponse(asEngine(running_->engine), handle,
                                                  data, size) == kSuccess;
#else
  (void)data;
  (void)size;
  return false;
#endif
}

bool EngineHost::presentViewIfVisible(ViewId view_id) {
  return backend_.presentFrame(view_id, {});
}

void EngineHost::requestVsync(intptr_t baton) {
  std::optional<FramePacer::Vsync> at_once;
  {
    const std::lock_guard<std::mutex> lock(pacer_mutex_);
    at_once = pacer_.request(baton, EventLoop::monotonicNowNs());
    armPacerTimer();
  }
  if (at_once) {
    // This may be an engine thread: the answer goes from the platform one.
    event_loop_.postTask(0, [this, at_once] { answerVsync(at_once); });
  }
}

void EngineHost::onFrameDone() {
  std::optional<FramePacer::Vsync> vsync;
  {
    const std::lock_guard<std::mutex> lock(pacer_mutex_);
    vsync = pacer_.frameDone(EventLoop::monotonicNowNs());
  }
  answerVsync(vsync);
}

void EngineHost::onPacerTimer() {
  // Asked first: the backend's lock is held for whole frames.
  const bool done_expected = backend_.frameCallbackPending();
  std::optional<FramePacer::Vsync> vsync;
  {
    const std::lock_guard<std::mutex> lock(pacer_mutex_);
    const std::optional<uint64_t> before = pacer_.deadline();
    vsync = pacer_.timer(EventLoop::monotonicNowNs(), done_expected);
    // Only for a new deadline: re-arming a stale timer would multiply them.
    if (pacer_.deadline() != before) {
      armPacerTimer();
    }
  }
  answerVsync(vsync);
}

void EngineHost::armPacerTimer() {
  if (const auto deadline = pacer_.deadline()) {
    event_loop_.postTask(*deadline, [this] { onPacerTimer(); });
  }
}

void EngineHost::answerVsync(const std::optional<FramePacer::Vsync>& vsync) {
  if (!vsync || !running_) {
    return;
  }
#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
  if (running_->engine != nullptr) {
    FlutterEngineOnVsync(asEngine(running_->engine), vsync->baton,
                         vsync->start_ns, vsync->target_ns);
  }
#endif
}

void EngineHost::updateDisplay() {
  const double rate = sanitizedRefreshRate(backend_.refreshRate());
  {
    const std::lock_guard<std::mutex> lock(pacer_mutex_);
    pacer_.setRefreshRate(rate);
  }
#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
  const auto view = backend_.view(kMainViewId);
  if (running_ && running_->engine != nullptr && view) {
    // One screen: the engine then ignores display_id.
    FlutterEngineDisplay display{};
    display.struct_size = sizeof(FlutterEngineDisplay);
    display.single_display = true;
    display.refresh_rate = rate;
    display.width = static_cast<size_t>(view->size.physicalWidth());
    display.height = static_cast<size_t>(view->size.physicalHeight());
    display.device_pixel_ratio = view->size.pixel_ratio;
    FlutterEngineNotifyDisplayUpdate(asEngine(running_->engine),
                                     kFlutterEngineDisplaysUpdateTypeStartup,
                                     &display, 1);
  }
#endif
}

void EngineHost::refreshView(ViewId view_id) {
  // The display is the main view's screen: its size follows.
  if (view_id == kMainViewId) {
    updateDisplay();
  }
  if (!sendWindowMetrics(view_id) || !isViewVisible(view_id)) {
    return;
  }
#if defined(HAVE_FLUTTER_ENGINE) && HAVE_FLUTTER_ENGINE
  if (running_->engine != nullptr) {
    // The engine takes a skipped frame as shown: without this, a still view
    // would stay empty.
    FlutterEngineScheduleFrame(asEngine(running_->engine));
  }
#endif
}

void EngineHost::registerBackendFds() {
  for (int fd : backend_.pollFds()) {
    if (event_loop_.addSource(
            fd, [this] { backend_.prepareEvents(); },
            [this](bool readable) { backend_.dispatchEvents(readable); })) {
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
