#pragma once

#include "surface_backend.h"

#include <cstdint>
#include <unordered_map>
#include <vector>

namespace switch_launcher::embedder {

enum class PointerPhase {
  kAdd,
  kRemove,
  kDown,
  kMove,
  kUp,
  kHover,
  kCancel,
};

enum class PointerDeviceKind {
  kMouse,
  kTouch,
};

// Flutter pointer button bitmask values (matches FlutterPointerMouseButtons).
inline constexpr int64_t kPointerButtonPrimary = 1 << 0;
inline constexpr int64_t kPointerButtonSecondary = 1 << 1;
inline constexpr int64_t kPointerButtonMiddle = 1 << 2;

inline constexpr int32_t kMouseDeviceId = 0;
inline constexpr int32_t kTouchDeviceIdBase = 100;

struct NormalizedPointerEvent {
  ViewId view_id = kMainViewId;
  int32_t device_id = 0;
  PointerPhase phase = PointerPhase::kHover;
  PointerDeviceKind kind = PointerDeviceKind::kMouse;
  double x = 0.0;
  double y = 0.0;
  int64_t timestamp_us = 0;
  int64_t buttons = 0;

  bool operator==(const NormalizedPointerEvent&) const = default;
};

// Translates raw Wayland/X11 touch and pointer events into valid,
// Flutter-compliant event sequences tagged with the target ViewId.
// Independent of flutter_embedder.h so it can be unit-tested standalone.
class InputRouter {
 public:
  // Touch tracking: emits kAdd before first kDown and kRemove after kUp /
  // kCancel, preserving the originating ViewId throughout the gesture.
  std::vector<NormalizedPointerEvent> touchDown(ViewId view_id,
                                                int32_t touch_id,
                                                double x,
                                                double y,
                                                int64_t timestamp_us);
  std::vector<NormalizedPointerEvent> touchMove(int32_t touch_id,
                                                double x,
                                                double y,
                                                int64_t timestamp_us);
  std::vector<NormalizedPointerEvent> touchUp(int32_t touch_id,
                                              int64_t timestamp_us);
  std::vector<NormalizedPointerEvent> touchUp(int32_t touch_id,
                                              double x,
                                              double y,
                                              int64_t timestamp_us);
  std::vector<NormalizedPointerEvent> touchCancel(int32_t touch_id,
                                                  int64_t timestamp_us);
  std::vector<NormalizedPointerEvent> touchCancelAll(int64_t timestamp_us);

  // Mouse pointer tracking: emits kAdd before hover/button events and maps
  // button mask transitions to kDown / kMove / kUp.
  std::vector<NormalizedPointerEvent> pointerEnter(ViewId view_id,
                                                   double x,
                                                   double y,
                                                   int64_t timestamp_us);
  std::vector<NormalizedPointerEvent> pointerLeave(int64_t timestamp_us);
  std::vector<NormalizedPointerEvent> pointerMotion(ViewId view_id,
                                                    double x,
                                                    double y,
                                                    int64_t timestamp_us);
  std::vector<NormalizedPointerEvent> pointerButton(ViewId view_id,
                                                    int64_t button_mask,
                                                    bool pressed,
                                                    double x,
                                                    double y,
                                                    int64_t timestamp_us);

  size_t activeTouchCount() const noexcept { return active_touches_.size(); }
  bool isMouseAdded() const noexcept { return mouse_.added; }
  int64_t mouseButtons() const noexcept { return mouse_.buttons; }

 private:
  struct TouchState {
    ViewId view_id = kMainViewId;
    int32_t device_id = 0;
    double x = 0.0;
    double y = 0.0;
  };

  struct MouseState {
    bool added = false;
    ViewId view_id = kMainViewId;
    double x = 0.0;
    double y = 0.0;
    int64_t buttons = 0;
  };

  static int32_t touchDeviceId(int32_t touch_id) noexcept {
    return kTouchDeviceIdBase + touch_id;
  }

  static NormalizedPointerEvent touchEvent(const TouchState& touch,
                                           PointerPhase phase,
                                           int64_t timestamp_us,
                                           int64_t buttons = 0) noexcept;
  // An event of the mouse where it currently is (mouse_).
  NormalizedPointerEvent mouseEvent(PointerPhase phase,
                                    int64_t timestamp_us,
                                    int64_t buttons = 0) const noexcept;

  void ensureMouseAdded(ViewId view_id,
                        double x,
                        double y,
                        int64_t timestamp_us,
                        std::vector<NormalizedPointerEvent>& out);

  std::unordered_map<int32_t, TouchState> active_touches_;
  MouseState mouse_;
};

}  // namespace switch_launcher::embedder
