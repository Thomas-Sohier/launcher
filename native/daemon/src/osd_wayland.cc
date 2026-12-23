#include "osd_wayland.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

#if defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
#include <cairo.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <sys/mman.h>
#include <sys/timerfd.h>
#include <unistd.h>
#include <wayland-client.h>

#define namespace wl_namespace
#include "wlr-layer-shell-unstable-v1-client-protocol.h"
#undef namespace
#endif

namespace switch_launcher::daemon {

namespace {

constexpr int kLevelOsdWidth = 340;
constexpr int kLevelOsdHeight = 64;
constexpr int kToastOsdWidth = 460;
constexpr int kToastOsdHeight = 64;

int64_t clampDurationMs(int64_t ms) noexcept {
  return std::clamp(ms, OsdTimerState::kMinDurationMs,
                    OsdTimerState::kMaxDurationMs);
}

#if defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)

constexpr double kPi = 3.14159265358979323846;

// Dark launcher-matched surface palette.
constexpr double kBgR = 0x14 / 255.0;
constexpr double kBgG = 0x14 / 255.0;
constexpr double kBgB = 0x18 / 255.0;
constexpr double kBgA = 0.92;

// Cyan accent (#00D2FF).
constexpr double kCyanR = 0x00 / 255.0;
constexpr double kCyanG = 0xD2 / 255.0;
constexpr double kCyanB = 0xFF / 255.0;

// Alert red accent (#E6553F).
constexpr double kRedR = 0xE6 / 255.0;
constexpr double kRedG = 0x55 / 255.0;
constexpr double kRedB = 0x3F / 255.0;

// Text foreground (#F2F4F8).
constexpr double kTextR = 0xF2 / 255.0;
constexpr double kTextG = 0xF4 / 255.0;
constexpr double kTextB = 0xF8 / 255.0;

void addRoundedRectPath(cairo_t* cr,
                        double x,
                        double y,
                        double w,
                        double h,
                        double radius) {
  const double r = std::min({radius, w * 0.5, h * 0.5});
  cairo_new_sub_path(cr);
  cairo_arc(cr, x + w - r, y + r, r, -kPi * 0.5, 0.0);
  cairo_arc(cr, x + w - r, y + h - r, r, 0.0, kPi * 0.5);
  cairo_arc(cr, x + r, y + h - r, r, kPi * 0.5, kPi);
  cairo_arc(cr, x + r, y + r, r, kPi, kPi * 1.5);
  cairo_close_path(cr);
}

bool isErrorSeverity(const OsdRequest& req) {
  if (req.kind == OsdKind::kBattery || req.kind == OsdKind::kError) {
    return true;
  }
  if (req.severity.has_value()) {
    const std::string& s = *req.severity;
    return s == "error" || s == "critical" || s == "alert" || s == "danger";
  }
  return false;
}

void drawVolumeIcon(cairo_t* cr, double cx, double cy, int level) {
  cairo_save(cr);
  cairo_set_source_rgba(cr, kTextR, kTextG, kTextB, 0.96);
  cairo_set_line_width(cr, 2.0);
  cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
  cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND);

  // Speaker cone.
  cairo_move_to(cr, cx - 10.0, cy - 4.0);
  cairo_line_to(cr, cx - 5.0, cy - 4.0);
  cairo_line_to(cr, cx, cy - 8.5);
  cairo_line_to(cr, cx, cy + 8.5);
  cairo_line_to(cr, cx - 5.0, cy + 4.0);
  cairo_line_to(cr, cx - 10.0, cy + 4.0);
  cairo_close_path(cr);
  cairo_fill(cr);

  if (level <= 0) {
    // Mute X.
    cairo_set_source_rgba(cr, kRedR, kRedG, kRedB, 0.95);
    cairo_move_to(cr, cx + 4.0, cy - 4.5);
    cairo_line_to(cr, cx + 11.0, cy + 4.5);
    cairo_move_to(cr, cx + 11.0, cy - 4.5);
    cairo_line_to(cr, cx + 4.0, cy + 4.5);
    cairo_stroke(cr);
  } else {
    cairo_arc(cr, cx + 1.5, cy, 5.0, -kPi * 0.32, kPi * 0.32);
    cairo_stroke(cr);
    if (level >= 50) {
      cairo_arc(cr, cx + 1.5, cy, 9.0, -kPi * 0.32, kPi * 0.32);
      cairo_stroke(cr);
    }
  }
  cairo_restore(cr);
}

void drawBrightnessIcon(cairo_t* cr, double cx, double cy) {
  cairo_save(cr);
  cairo_set_source_rgba(cr, kTextR, kTextG, kTextB, 0.96);
  cairo_set_line_width(cr, 2.0);
  cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);

  cairo_arc(cr, cx, cy, 5.0, 0.0, 2.0 * kPi);
  cairo_fill(cr);

  for (int i = 0; i < 8; ++i) {
    const double angle = (static_cast<double>(i) * kPi) / 4.0;
    const double x1 = cx + std::cos(angle) * 7.8;
    const double y1 = cy + std::sin(angle) * 7.8;
    const double x2 = cx + std::cos(angle) * 11.0;
    const double y2 = cy + std::sin(angle) * 11.0;
    cairo_move_to(cr, x1, y1);
    cairo_line_to(cr, x2, y2);
  }
  cairo_stroke(cr);
  cairo_restore(cr);
}

void drawBatteryIcon(cairo_t* cr, double cx, double cy, int level) {
  cairo_save(cr);
  cairo_set_line_width(cr, 1.8);
  cairo_set_source_rgba(cr, kRedR, kRedG, kRedB, 0.95);

  const double bw = 22.0;
  const double bh = 12.0;
  addRoundedRectPath(cr, cx - bw * 0.5, cy - bh * 0.5, bw, bh, 2.5);
  cairo_stroke(cr);

  // Positive terminal cap.
  addRoundedRectPath(cr, cx + bw * 0.5 + 1.5, cy - 3.0, 2.5, 6.0, 1.0);
  cairo_fill(cr);

  const double frac = std::clamp(level, 5, 100) / 100.0;
  const double inner_w = (bw - 5.0) * frac;
  addRoundedRectPath(cr, cx - bw * 0.5 + 2.5, cy - bh * 0.5 + 2.5, inner_w,
                     bh - 5.0, 1.0);
  cairo_fill(cr);
  cairo_restore(cr);
}

std::string defaultToastText(const OsdRequest& req) {
  if (req.text.has_value() && !req.text->empty()) {
    return *req.text;
  }
  switch (req.kind) {
    case OsdKind::kBattery:
      if (req.level.has_value()) {
        return "Battery low: " +
               std::to_string(std::clamp<int64_t>(*req.level, 0, 100)) + "%";
      }
      return "Battery low";
    case OsdKind::kError:
      return "Error";
    case OsdKind::kToast:
    case OsdKind::kInfo:
      return "Notification";
    case OsdKind::kVolume:
      return "Volume";
    case OsdKind::kBrightness:
      return "Brightness";
  }
  return "Notification";
}

std::string ellipsizeToWidth(cairo_t* cr,
                             const std::string& text,
                             double max_width) {
  cairo_text_extents_t ext{};
  cairo_text_extents(cr, text.c_str(), &ext);
  if (ext.x_advance <= max_width || text.size() <= 4) {
    return text;
  }
  std::string trimmed = text;
  while (trimmed.size() > 3) {
    // Pop back one UTF-8 character safely.
    trimmed.pop_back();
    while (!trimmed.empty() &&
           (static_cast<unsigned char>(trimmed.back()) & 0xC0) == 0x80) {
      trimmed.pop_back();
    }
    const std::string candidate = trimmed + "...";
    cairo_text_extents(cr, candidate.c_str(), &ext);
    if (ext.x_advance <= max_width) {
      return candidate;
    }
  }
  return "...";
}

int createShmFile(size_t size) {
  int fd = -1;
#if defined(__linux__) && defined(MFD_CLOEXEC)
  fd = memfd_create("switch-osd", MFD_CLOEXEC);
#endif
  if (fd < 0) {
    char tmpl[] = "/tmp/switch-osd-XXXXXX";
    fd = mkostemp(tmpl, O_CLOEXEC);
    if (fd >= 0) {
      unlink(tmpl);
    }
  }
  if (fd < 0) {
    return -1;
  }
  if (ftruncate(fd, static_cast<off_t>(size)) != 0) {
    close(fd);
    return -1;
  }
  return fd;
}

void registryHandleGlobal(void* data,
                          wl_registry* registry,
                          uint32_t name,
                          const char* interface,
                          uint32_t version) {
  static_cast<WaylandOsd*>(data)->onRegistryGlobal(registry, name, interface,
                                                   version);
}

void registryHandleGlobalRemove(void*, wl_registry*, uint32_t) {}

const wl_registry_listener kRegistryListener = {
    .global = registryHandleGlobal,
    .global_remove = registryHandleGlobalRemove,
};

void layerSurfaceHandleConfigure(void* data,
                                 zwlr_layer_surface_v1* layer_surface,
                                 uint32_t serial,
                                 uint32_t width,
                                 uint32_t height) {
  static_cast<WaylandOsd*>(data)->onLayerSurfaceConfigure(layer_surface, serial,
                                                          width, height);
}

void layerSurfaceHandleClosed(void* data,
                              zwlr_layer_surface_v1* layer_surface) {
  static_cast<WaylandOsd*>(data)->onLayerSurfaceClosed(layer_surface);
}

const zwlr_layer_surface_v1_listener kLayerSurfaceListener = {
    .configure = layerSurfaceHandleConfigure,
    .closed = layerSurfaceHandleClosed,
};

void outputHandleGeometry(void*, wl_output*, int32_t, int32_t, int32_t,
                          int32_t, int32_t, const char*, const char*, int32_t) {
}

void outputHandleMode(void* data,
                      wl_output*,
                      uint32_t flags,
                      int32_t width,
                      int32_t height,
                      int32_t) {
  static_cast<WaylandOsd*>(data)->onOutputMode(flags, width, height);
}

void outputHandleDone(void*, wl_output*) {}

void outputHandleScale(void*, wl_output*, int32_t) {}

const wl_output_listener kOutputListener = {
    .geometry = outputHandleGeometry,
    .mode = outputHandleMode,
    .done = outputHandleDone,
    .scale = outputHandleScale,
    .name = nullptr,
    .description = nullptr,
};

void bufferHandleRelease(void*, wl_buffer* buffer) {
  wl_buffer_destroy(buffer);
}

const wl_buffer_listener kBufferListener = {
    .release = bufferHandleRelease,
};

#endif  // SWITCH_DAEMON_HAVE_OSD_WAYLAND

}  // namespace

void OsdTimerState::show(const OsdRequest& request, int64_t now_ms) {
  const int64_t raw_duration =
      request.duration_ms.has_value() && *request.duration_ms > 0
          ? *request.duration_ms
          : defaultDurationMs(request.kind);
  active_ = true;
  current_ = request;
  placement_ = placementFor(request.kind);
  started_at_ms_ = now_ms;
  duration_ms_ = clampDurationMs(raw_duration);
  expires_at_ms_ = now_ms + duration_ms_;
}

bool OsdTimerState::tick(int64_t now_ms) noexcept {
  if (!active_) {
    return false;
  }
  if (now_ms >= expires_at_ms_) {
    hide();
    return true;
  }
  return false;
}

void OsdTimerState::hide() noexcept {
  active_ = false;
  current_.reset();
  started_at_ms_ = 0;
  expires_at_ms_ = 0;
  duration_ms_ = 0;
}

int64_t OsdTimerState::remainingMs(int64_t now_ms) const noexcept {
  if (!active_) {
    return 0;
  }
  return std::max<int64_t>(0, expires_at_ms_ - now_ms);
}

OsdDimensions osdDimensionsFor(const OsdRequest& request) noexcept {
  if (request.kind == OsdKind::kVolume ||
      request.kind == OsdKind::kBrightness) {
    return {kLevelOsdWidth, kLevelOsdHeight};
  }
  return {kToastOsdWidth, kToastOsdHeight};
}

bool renderOsdToBuffer(const OsdRequest& request,
                       uint8_t* argb,
                       int width,
                       int height,
                       int stride) {
  if (argb == nullptr || width <= 0 || height <= 0 || stride < width * 4) {
    return false;
  }

#if !defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  (void)request;
  std::memset(argb, 0, static_cast<size_t>(stride) * static_cast<size_t>(height));
  return false;
#else
  cairo_surface_t* surface = cairo_image_surface_create_for_data(
      argb, CAIRO_FORMAT_ARGB32, width, height, stride);
  if (cairo_surface_status(surface) != CAIRO_STATUS_SUCCESS) {
    cairo_surface_destroy(surface);
    return false;
  }

  cairo_t* cr = cairo_create(surface);
  if (cairo_status(cr) != CAIRO_STATUS_SUCCESS) {
    cairo_destroy(cr);
    cairo_surface_destroy(surface);
    return false;
  }

  // Clear entire buffer to fully transparent so rounded corners stay crisp.
  cairo_set_operator(cr, CAIRO_OPERATOR_CLEAR);
  cairo_paint(cr);
  cairo_set_operator(cr, CAIRO_OPERATOR_OVER);

  // Scale logical vector layout cleanly to the target buffer size (e.g. 2x on
  // 2560x1600 Legion Go).
  const OsdDimensions base = osdDimensionsFor(request);
  const double scale_x = static_cast<double>(width) / base.width;
  const double scale_y = static_cast<double>(height) / base.height;
  cairo_scale(cr, scale_x, scale_y);

  const bool is_alert = isErrorSeverity(request);
  const double inset = 2.0;
  const double box_x = inset;
  const double box_y = inset;
  const double box_w = static_cast<double>(base.width) - 2.0 * inset;
  const double box_h = static_cast<double>(base.height) - 2.0 * inset;
  const double radius = 16.0;

  // Rounded dark background (#141418 @ 0.92).
  addRoundedRectPath(cr, box_x, box_y, box_w, box_h, radius);
  cairo_set_source_rgba(cr, kBgR, kBgG, kBgB, kBgA);
  cairo_fill_preserve(cr);

  // Subtle border (or red border for battery/error alerts).
  if (is_alert) {
    cairo_set_source_rgba(cr, kRedR, kRedG, kRedB, 0.90);
    cairo_set_line_width(cr, 2.0);
  } else {
    cairo_set_source_rgba(cr, 1.0, 1.0, 1.0, 0.14);
    cairo_set_line_width(cr, 1.2);
  }
  cairo_stroke(cr);

  const double cy = static_cast<double>(base.height) * 0.5;
  cairo_select_font_face(cr, "sans-serif", CAIRO_FONT_SLANT_NORMAL,
                         CAIRO_FONT_WEIGHT_BOLD);

  if (request.kind == OsdKind::kVolume ||
      request.kind == OsdKind::kBrightness) {
    const int level = static_cast<int>(
        std::clamp<int64_t>(request.level.value_or(0), 0, 100));

    if (request.kind == OsdKind::kVolume) {
      drawVolumeIcon(cr, box_x + 28.0, cy, level);
    } else {
      drawBrightnessIcon(cr, box_x + 28.0, cy);
    }

    // Progress bar.
    const double bar_x = box_x + 56.0;
    const double bar_w = std::max(40.0, box_w - 134.0);
    const double bar_h = 8.0;
    const double bar_y = cy - bar_h * 0.5;

    addRoundedRectPath(cr, bar_x, bar_y, bar_w, bar_h, bar_h * 0.5);
    cairo_set_source_rgba(cr, 1.0, 1.0, 1.0, 0.16);
    cairo_fill(cr);

    if (level > 0) {
      const double fill_w = std::max(bar_h, bar_w * (level / 100.0));
      addRoundedRectPath(cr, bar_x, bar_y, std::min(fill_w, bar_w), bar_h,
                         bar_h * 0.5);
      cairo_set_source_rgba(cr, kCyanR, kCyanG, kCyanB, 1.0);
      cairo_fill(cr);
    }

    // Percentage label.
    const std::string pct = std::to_string(level) + " %";
    cairo_set_font_size(cr, 16.0);
    cairo_text_extents_t ext{};
    cairo_text_extents(cr, pct.c_str(), &ext);
    cairo_set_source_rgba(cr, kTextR, kTextG, kTextB, 0.98);
    cairo_move_to(cr, box_x + box_w - 18.0 - ext.x_advance,
                  cy - (ext.y_bearing + ext.height * 0.5));
    cairo_show_text(cr, pct.c_str());
  } else {
    // Left accent strip.
    addRoundedRectPath(cr, box_x + 12.0, box_y + 14.0, 4.0, box_h - 28.0, 2.0);
    if (is_alert) {
      cairo_set_source_rgba(cr, kRedR, kRedG, kRedB, 1.0);
    } else {
      cairo_set_source_rgba(cr, kCyanR, kCyanG, kCyanB, 1.0);
    }
    cairo_fill(cr);

    double text_x = box_x + 28.0;
    if (request.kind == OsdKind::kBattery) {
      const int level = static_cast<int>(
          std::clamp<int64_t>(request.level.value_or(10), 0, 100));
      drawBatteryIcon(cr, box_x + 42.0, cy, level);
      text_x = box_x + 68.0;
    }

    cairo_set_font_size(cr, 16.0);
    const double max_text_w = std::max(40.0, (box_x + box_w - 20.0) - text_x);
    const std::string label =
        ellipsizeToWidth(cr, defaultToastText(request), max_text_w);
    cairo_text_extents_t ext{};
    cairo_text_extents(cr, label.c_str(), &ext);
    cairo_set_source_rgba(cr, kTextR, kTextG, kTextB, 0.98);
    cairo_move_to(cr, text_x, cy - (ext.y_bearing + ext.height * 0.5));
    cairo_show_text(cr, label.c_str());
  }

  cairo_surface_flush(surface);
  const bool ok = cairo_status(cr) == CAIRO_STATUS_SUCCESS &&
                  cairo_surface_status(surface) == CAIRO_STATUS_SUCCESS;
  cairo_destroy(cr);
  cairo_surface_destroy(surface);
  return ok;
#endif
}

WaylandOsd::~WaylandOsd() {
  disconnect();
}

int64_t WaylandOsd::monotonicNowMs() noexcept {
  using namespace std::chrono;
  return duration_cast<milliseconds>(steady_clock::now().time_since_epoch())
      .count();
}

void WaylandOsd::onRegistryGlobal(wl_registry* registry,
                                  uint32_t name,
                                  const char* interface,
                                  uint32_t version) {
#if defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  if (std::strcmp(interface, wl_compositor_interface.name) == 0) {
    compositor_ = static_cast<wl_compositor*>(wl_registry_bind(
        registry, name, &wl_compositor_interface, std::min(version, 4u)));
  } else if (std::strcmp(interface, wl_shm_interface.name) == 0) {
    shm_ = static_cast<wl_shm*>(wl_registry_bind(
        registry, name, &wl_shm_interface, std::min(version, 1u)));
  } else if (std::strcmp(interface, wl_output_interface.name) == 0 &&
             output_ == nullptr) {
    output_ = static_cast<wl_output*>(
        wl_registry_bind(registry, name, &wl_output_interface,
                         std::min(version, 3u)));
    if (output_ != nullptr) {
      wl_output_add_listener(output_, &kOutputListener, this);
    }
  } else if (std::strcmp(interface, zwlr_layer_shell_v1_interface.name) == 0) {
    layer_shell_ = static_cast<zwlr_layer_shell_v1*>(wl_registry_bind(
        registry, name, &zwlr_layer_shell_v1_interface, std::min(version, 1u)));
  }
#else
  (void)registry;
  (void)name;
  (void)interface;
  (void)version;
#endif
}

void WaylandOsd::onLayerSurfaceConfigure(zwlr_layer_surface_v1* layer_surface,
                                         uint32_t serial,
                                         uint32_t,
                                         uint32_t) {
#if defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  if (layer_surface == nullptr || layer_surface != layer_surface_) {
    return;
  }
  zwlr_layer_surface_v1_ack_configure(layer_surface, serial);
  const bool should_commit = surface_state_.onConfigureAcked();
  if (should_commit && timer_state_.active()) {
    commitPendingBuffer();
  } else if (display_ != nullptr) {
    wl_display_flush(display_);
  }
#else
  (void)layer_surface;
  (void)serial;
#endif
}

void WaylandOsd::onLayerSurfaceClosed(zwlr_layer_surface_v1* layer_surface) {
#if defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  if (layer_surface != nullptr && layer_surface_ != nullptr &&
      layer_surface != layer_surface_) {
    return;
  }
#else
  (void)layer_surface;
#endif
  hide();
}

void WaylandOsd::onOutputMode(uint32_t flags, int32_t width, int32_t height) {
#if defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  if ((flags & WL_OUTPUT_MODE_CURRENT) != 0 && width > 0 && height > 0) {
    output_width_ = width;
    output_height_ = height;
  }
#else
  (void)flags;
  (void)width;
  (void)height;
#endif
}

double WaylandOsd::uiScale() const noexcept {
  if (output_height_ >= 1440) {
    return 2.0;
  }
  if (output_height_ >= 1000) {
    return 1.5;
  }
  return 1.0;
}

bool WaylandOsd::connect() {
#if !defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  return false;
#else
  if (connected_) {
    return true;
  }

  const char* display_name = std::getenv("GAMESCOPE_WAYLAND_DISPLAY");
  if (display_name == nullptr || display_name[0] == '\0') {
    display_name = std::getenv("WAYLAND_DISPLAY");
  }
  if (display_name == nullptr || display_name[0] == '\0') {
    return false;
  }

  display_ = wl_display_connect(display_name);
  if (display_ == nullptr) {
    return false;
  }

  registry_ = wl_display_get_registry(display_);
  if (registry_ == nullptr) {
    disconnect();
    return false;
  }
  wl_registry_add_listener(registry_, &kRegistryListener, this);
  if (wl_display_roundtrip(display_) < 0) {
    disconnect();
    return false;
  }
  // Second roundtrip receives wl_output mode (resolution for HiDPI scaling).
  if (output_ != nullptr && wl_display_roundtrip(display_) < 0) {
    disconnect();
    return false;
  }

  if (compositor_ == nullptr || shm_ == nullptr || layer_shell_ == nullptr) {
    disconnect();
    return false;
  }

  timer_fd_ = timerfd_create(CLOCK_MONOTONIC, TFD_NONBLOCK | TFD_CLOEXEC);
  if (timer_fd_ < 0) {
    disconnect();
    return false;
  }

  connected_ = true;
  return true;
#endif
}

void WaylandOsd::disconnect() {
#if defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  disarmTimer();
  timer_state_.hide();
  destroySurface();
  destroyAllShmSlots();

  if (timer_fd_ >= 0) {
    close(timer_fd_);
    timer_fd_ = -1;
  }
  if (layer_shell_ != nullptr) {
    zwlr_layer_shell_v1_destroy(layer_shell_);
    layer_shell_ = nullptr;
  }
  if (output_ != nullptr) {
    wl_output_destroy(output_);
    output_ = nullptr;
  }
  output_width_ = 0;
  output_height_ = 0;
  if (shm_ != nullptr) {
    wl_shm_destroy(shm_);
    shm_ = nullptr;
  }
  if (compositor_ != nullptr) {
    wl_compositor_destroy(compositor_);
    compositor_ = nullptr;
  }
  if (registry_ != nullptr) {
    wl_registry_destroy(registry_);
    registry_ = nullptr;
  }
  if (display_ != nullptr) {
    wl_display_disconnect(display_);
    display_ = nullptr;
  }
#endif
  connected_ = false;
}

bool WaylandOsd::ensureSurface(OsdPlacement placement, int width, int height) {
#if !defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  (void)placement;
  (void)width;
  (void)height;
  return false;
#else
  if (!connected_ || compositor_ == nullptr || layer_shell_ == nullptr) {
    return false;
  }

  if (surface_ != nullptr && layer_surface_ != nullptr &&
      (surface_placement_ != placement || surface_width_ != width ||
       surface_height_ != height)) {
    destroySurface();
  }

  if (surface_ == nullptr) {
    surface_ = wl_compositor_create_surface(compositor_);
    if (surface_ == nullptr) {
      return false;
    }

    // Empty input region so all clicks, touches, and keys pass through.
    empty_input_region_ = wl_compositor_create_region(compositor_);
    if (empty_input_region_ != nullptr) {
      wl_surface_set_input_region(surface_, empty_input_region_);
    }

    layer_surface_ = zwlr_layer_shell_v1_get_layer_surface(
        layer_shell_, surface_, nullptr, ZWLR_LAYER_SHELL_V1_LAYER_OVERLAY,
        "switch-osd");
    if (layer_surface_ == nullptr) {
      destroySurface();
      return false;
    }

    zwlr_layer_surface_v1_add_listener(layer_surface_, &kLayerSurfaceListener,
                                       this);
    zwlr_layer_surface_v1_set_keyboard_interactivity(
        layer_surface_, ZWLR_LAYER_SURFACE_V1_KEYBOARD_INTERACTIVITY_NONE);
    zwlr_layer_surface_v1_set_exclusive_zone(layer_surface_, 0);

    surface_placement_ = placement;
    surface_width_ = width;
    surface_height_ = height;
    surface_state_.onSurfaceCreated();

    const int margin = static_cast<int>(std::lround(24.0 * uiScale()));
    const int bottom_margin = static_cast<int>(std::lround(32.0 * uiScale()));
    if (placement == OsdPlacement::kTopLeft) {
      zwlr_layer_surface_v1_set_anchor(layer_surface_,
                                       ZWLR_LAYER_SURFACE_V1_ANCHOR_TOP |
                                           ZWLR_LAYER_SURFACE_V1_ANCHOR_LEFT);
      zwlr_layer_surface_v1_set_margin(layer_surface_, margin, 0, 0, margin);
    } else {
      zwlr_layer_surface_v1_set_anchor(layer_surface_,
                                       ZWLR_LAYER_SURFACE_V1_ANCHOR_BOTTOM);
      zwlr_layer_surface_v1_set_margin(layer_surface_, 0, 0, bottom_margin, 0);
    }
    zwlr_layer_surface_v1_set_size(layer_surface_,
                                   static_cast<uint32_t>(width),
                                   static_cast<uint32_t>(height));
    wl_surface_commit(surface_);
    wl_display_flush(display_);
  }

  return true;
#endif
}

void WaylandOsd::destroySurface() {
#if defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  surface_state_.onUnmapped();
  surface_width_ = 0;
  surface_height_ = 0;
  if (layer_surface_ != nullptr) {
    zwlr_layer_surface_v1_destroy(layer_surface_);
    layer_surface_ = nullptr;
  }
  if (empty_input_region_ != nullptr) {
    wl_region_destroy(empty_input_region_);
    empty_input_region_ = nullptr;
  }
  if (surface_ != nullptr) {
    wl_surface_destroy(surface_);
    surface_ = nullptr;
  }
#endif
}

bool WaylandOsd::ensureShmSlot(ShmSlot& slot, int width, int height) {
#if !defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  (void)slot;
  (void)width;
  (void)height;
  return false;
#else
  if (!connected_ || shm_ == nullptr || width <= 0 || height <= 0) {
    return false;
  }
  if (slot.pool == nullptr || slot.data == nullptr || slot.width != width ||
      slot.height != height) {
    destroyShmSlot(slot);

    const int stride = width * 4;
    const size_t size =
        static_cast<size_t>(stride) * static_cast<size_t>(height);
    const int fd = createShmFile(size);
    if (fd < 0) {
      return false;
    }

    void* data = mmap(nullptr, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (data == MAP_FAILED) {
      close(fd);
      return false;
    }

    wl_shm_pool* pool =
        wl_shm_create_pool(shm_, fd, static_cast<int32_t>(size));
    if (pool == nullptr) {
      munmap(data, size);
      close(fd);
      return false;
    }

    slot.fd = fd;
    slot.data = static_cast<uint8_t*>(data);
    slot.size = size;
    slot.width = width;
    slot.height = height;
    slot.stride = stride;
    slot.pool = pool;
  }

  // Always create a fresh wl_buffer ID from the pool: Gamescope caches GPU
  // textures by wl_buffer handle and ignores in-place mutations to an existing
  // buffer. Previous committed buffers self-destroy on wl_buffer::release.
  if (slot.buffer != nullptr) {
    wl_buffer_destroy(slot.buffer);
    slot.buffer = nullptr;
  }
  wl_buffer* buffer = wl_shm_pool_create_buffer(
      slot.pool, 0, slot.width, slot.height, slot.stride,
      WL_SHM_FORMAT_ARGB8888);
  if (buffer == nullptr) {
    return false;
  }
  wl_buffer_add_listener(buffer, &kBufferListener, nullptr);
  slot.buffer = buffer;
  return true;
#endif
}

void WaylandOsd::destroyShmSlot(ShmSlot& slot) {
#if defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  if (slot.buffer != nullptr) {
    wl_buffer_destroy(slot.buffer);
    slot.buffer = nullptr;
  }
  if (slot.pool != nullptr) {
    wl_shm_pool_destroy(slot.pool);
    slot.pool = nullptr;
  }
  if (slot.data != nullptr && slot.size > 0) {
    munmap(slot.data, slot.size);
    slot.data = nullptr;
    slot.size = 0;
  }
  if (slot.fd >= 0) {
    close(slot.fd);
    slot.fd = -1;
  }
  slot.width = 0;
  slot.height = 0;
  slot.stride = 0;
#else
  (void)slot;
#endif
}

void WaylandOsd::destroyAllShmSlots() {
  destroyShmSlot(slots_[0]);
  destroyShmSlot(slots_[1]);
  active_slot_ = 0;
}

void WaylandOsd::commitPendingBuffer() {
#if defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  ShmSlot& slot = slots_[active_slot_];
  if (surface_ == nullptr || layer_surface_ == nullptr ||
      slot.buffer == nullptr || display_ == nullptr ||
      !surface_state_.configured()) {
    return;
  }
  // Transfer ownership of the committed wl_buffer to kBufferListener (it will
  // be destroyed automatically on wl_buffer::release).
  wl_buffer* committed = slot.buffer;
  slot.buffer = nullptr;
  wl_surface_attach(surface_, committed, 0, 0);
  if (compositor_ != nullptr && wl_compositor_get_version(compositor_) >= 4) {
    wl_surface_damage_buffer(surface_, 0, 0, slot.width, slot.height);
  } else {
    wl_surface_damage(surface_, 0, 0, slot.width, slot.height);
  }
  wl_surface_commit(surface_);
  wl_display_flush(display_);
  surface_state_.onBufferCommitted();
#endif
}

bool WaylandOsd::armTimer(int64_t duration_ms) {
#if !defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  (void)duration_ms;
  return false;
#else
  if (timer_fd_ < 0) {
    return false;
  }
  struct itimerspec spec {};
  spec.it_value.tv_sec = static_cast<time_t>(duration_ms / 1000);
  spec.it_value.tv_nsec =
      static_cast<long>((duration_ms % 1000) * 1000000LL);
  return timerfd_settime(timer_fd_, 0, &spec, nullptr) == 0;
#endif
}

void WaylandOsd::disarmTimer() {
#if defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  if (timer_fd_ < 0) {
    return;
  }
  struct itimerspec spec {};
  timerfd_settime(timer_fd_, 0, &spec, nullptr);
#endif
}

bool WaylandOsd::show(const OsdRequest& request) {
#if !defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  (void)request;
  return false;
#else
  if (!connected_) {
    return false;
  }

  const OsdDimensions base = osdDimensionsFor(request);
  const double scale = uiScale();
  const int width = static_cast<int>(std::lround(base.width * scale));
  const int height = static_cast<int>(std::lround(base.height * scale));
  const OsdPlacement placement = OsdTimerState::placementFor(request.kind);

  const int next_slot = 1 - active_slot_;
  if (!ensureShmSlot(slots_[next_slot], width, height)) {
    return false;
  }
  if (!renderOsdToBuffer(request, slots_[next_slot].data, width, height,
                         slots_[next_slot].stride)) {
    return false;
  }
  active_slot_ = next_slot;
  if (!ensureSurface(placement, width, height)) {
    return false;
  }

  timer_state_.show(request, monotonicNowMs());
  if (surface_state_.requestCommit()) {
    commitPendingBuffer();
  }
  return armTimer(timer_state_.durationMs());
#endif
}

void WaylandOsd::hide() {
#if defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  disarmTimer();
  timer_state_.hide();
  // Destroy the layer surface rather than attaching a null buffer so the next
  // show() always runs a fresh initial-commit -> configure -> ack_configure
  // handshake (avoids wlroots/Gamescope "layer_surface has never been
  // configured" protocol errors after unmap).
  const bool had_surface = (surface_ != nullptr || layer_surface_ != nullptr);
  destroySurface();
  if (had_surface && display_ != nullptr) {
    wl_display_flush(display_);
  }
#endif
}

std::vector<int> WaylandOsd::pollFds() const {
  std::vector<int> fds;
#if defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  if (display_ != nullptr) {
    const int wl_fd = wl_display_get_fd(display_);
    if (wl_fd >= 0) {
      fds.push_back(wl_fd);
    }
  }
  if (timer_fd_ >= 0) {
    fds.push_back(timer_fd_);
  }
#endif
  return fds;
}

void WaylandOsd::dispatchEvents() {
#if defined(SWITCH_DAEMON_HAVE_OSD_WAYLAND)
  if (timer_fd_ >= 0) {
    uint64_t expirations = 0;
    while (read(timer_fd_, &expirations, sizeof(expirations)) > 0) {
      if (expirations > 0) {
        hide();
      }
    }
  }

  if (display_ == nullptr) {
    return;
  }

  while (wl_display_prepare_read(display_) != 0) {
    if (wl_display_dispatch_pending(display_) < 0) {
      disconnect();
      return;
    }
  }

  struct pollfd pfd {};
  pfd.fd = wl_display_get_fd(display_);
  pfd.events = POLLIN;
  const int ready = poll(&pfd, 1, 0);
  if (ready > 0 && (pfd.revents & POLLIN) != 0) {
    if (wl_display_read_events(display_) < 0) {
      disconnect();
      return;
    }
    if (wl_display_dispatch_pending(display_) < 0) {
      disconnect();
      return;
    }
  } else {
    wl_display_cancel_read(display_);
    if (ready > 0 && (pfd.revents & (POLLERR | POLLHUP)) != 0) {
      disconnect();
      return;
    }
  }

  if (wl_display_flush(display_) < 0 && errno != EAGAIN) {
    disconnect();
  }
#endif
}

}  // namespace switch_launcher::daemon
