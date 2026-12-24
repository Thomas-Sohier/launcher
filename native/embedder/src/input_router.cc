#include "input_router.h"

#include <algorithm>

namespace switch_launcher::embedder {
namespace {

}  // namespace

NormalizedPointerEvent InputRouter::touchEvent(const TouchState& touch,
                                               PointerPhase phase,
                                               int64_t timestamp_us,
                                               int64_t buttons) noexcept {
  return NormalizedPointerEvent{
      .view_id = touch.view_id,
      .device_id = touch.device_id,
      .phase = phase,
      .kind = PointerDeviceKind::kTouch,
      .x = touch.x,
      .y = touch.y,
      .timestamp_us = timestamp_us,
      .buttons = buttons,
  };
}

NormalizedPointerEvent InputRouter::mouseEvent(PointerPhase phase,
                                               int64_t timestamp_us,
                                               int64_t buttons) const noexcept {
  return NormalizedPointerEvent{
      .view_id = mouse_->view_id,
      .device_id = kMouseDeviceId,
      .phase = phase,
      .kind = PointerDeviceKind::kMouse,
      .x = mouse_->x,
      .y = mouse_->y,
      .timestamp_us = timestamp_us,
      .buttons = buttons,
  };
}

std::vector<NormalizedPointerEvent> InputRouter::touchDown(
    ViewId view_id,
    int32_t touch_id,
    double x,
    double y,
    int64_t timestamp_us) {
  std::vector<NormalizedPointerEvent> events;
  if (auto it = active_touches_.find(touch_id); it != active_touches_.end()) {
    // Close the stale sequence cleanly before starting a new one.
    events.push_back(
        touchEvent(it->second, PointerPhase::kCancel, timestamp_us));
    events.push_back(
        touchEvent(it->second, PointerPhase::kRemove, timestamp_us));
    active_touches_.erase(it);
  }

  const TouchState touch{
      .view_id = view_id,
      .device_id = touchDeviceId(touch_id),
      .x = x,
      .y = y,
  };
  active_touches_.emplace(touch_id, touch);

  events.push_back(touchEvent(touch, PointerPhase::kAdd, timestamp_us));
  events.push_back(touchEvent(touch, PointerPhase::kDown, timestamp_us,
                              kPointerButtonPrimary));
  return events;
}

std::vector<NormalizedPointerEvent> InputRouter::touchMove(
    int32_t touch_id,
    double x,
    double y,
    int64_t timestamp_us) {
  auto it = active_touches_.find(touch_id);
  if (it == active_touches_.end()) {
    return {};
  }
  it->second.x = x;
  it->second.y = y;
  return {touchEvent(it->second, PointerPhase::kMove, timestamp_us,
                     kPointerButtonPrimary)};
}

std::vector<NormalizedPointerEvent> InputRouter::touchUp(int32_t touch_id,
                                                         int64_t timestamp_us) {
  auto it = active_touches_.find(touch_id);
  if (it == active_touches_.end()) {
    return {};
  }
  const TouchState state = it->second;
  active_touches_.erase(it);
  return {
      touchEvent(state, PointerPhase::kUp, timestamp_us),
      touchEvent(state, PointerPhase::kRemove, timestamp_us),
  };
}

std::vector<NormalizedPointerEvent> InputRouter::touchUp(int32_t touch_id,
                                                         double x,
                                                         double y,
                                                         int64_t timestamp_us) {
  auto it = active_touches_.find(touch_id);
  if (it == active_touches_.end()) {
    return {};
  }
  it->second.x = x;
  it->second.y = y;
  return touchUp(touch_id, timestamp_us);
}

std::vector<NormalizedPointerEvent> InputRouter::touchCancel(
    int32_t touch_id,
    int64_t timestamp_us) {
  auto it = active_touches_.find(touch_id);
  if (it == active_touches_.end()) {
    return {};
  }
  const TouchState state = it->second;
  active_touches_.erase(it);
  return {
      touchEvent(state, PointerPhase::kCancel, timestamp_us),
      touchEvent(state, PointerPhase::kRemove, timestamp_us),
  };
}

std::vector<NormalizedPointerEvent> InputRouter::touchCancelAll(
    int64_t timestamp_us) {
  std::vector<int32_t> ids;
  ids.reserve(active_touches_.size());
  for (const auto& [id, _] : active_touches_) {
    ids.push_back(id);
  }
  std::sort(ids.begin(), ids.end());

  std::vector<NormalizedPointerEvent> events;
  events.reserve(ids.size() * 2);
  for (int32_t id : ids) {
    auto batch = touchCancel(id, timestamp_us);
    events.insert(events.end(), batch.begin(), batch.end());
  }
  return events;
}

void InputRouter::ensureMouseAdded(ViewId view_id,
                                   double x,
                                   double y,
                                   int64_t timestamp_us,
                                   std::vector<NormalizedPointerEvent>& out) {
  if (mouse_) {
    return;
  }
  mouse_ = MouseState{.view_id = view_id, .x = x, .y = y};
  out.push_back(mouseEvent(PointerPhase::kAdd, timestamp_us));
}

std::vector<NormalizedPointerEvent> InputRouter::pointerEnter(
    ViewId view_id,
    double x,
    double y,
    int64_t timestamp_us) {
  return pointerMotion(view_id, x, y, timestamp_us);
}

std::vector<NormalizedPointerEvent> InputRouter::pointerLeave(
    int64_t timestamp_us) {
  if (!mouse_) {
    return {};
  }
  std::vector<NormalizedPointerEvent> events;
  if (mouse_->buttons != 0) {
    events.push_back(mouseEvent(PointerPhase::kCancel, timestamp_us));
  }
  events.push_back(mouseEvent(PointerPhase::kRemove, timestamp_us));
  mouse_.reset();
  return events;
}

std::vector<NormalizedPointerEvent> InputRouter::pointerMotion(
    ViewId view_id,
    double x,
    double y,
    int64_t timestamp_us) {
  std::vector<NormalizedPointerEvent> events;
  // An idle mouse changes view; a drag stays where it started.
  if (mouse_ && mouse_->buttons == 0 && mouse_->view_id != view_id) {
    events.push_back(mouseEvent(PointerPhase::kRemove, timestamp_us));
    mouse_.reset();
  }
  ensureMouseAdded(view_id, x, y, timestamp_us, events);

  mouse_->x = x;
  mouse_->y = y;
  events.push_back(mouseEvent(
      mouse_->buttons == 0 ? PointerPhase::kHover : PointerPhase::kMove,
      timestamp_us, mouse_->buttons));
  return events;
}

std::vector<NormalizedPointerEvent> InputRouter::pointerButton(
    ViewId view_id,
    int64_t button_mask,
    bool pressed,
    double x,
    double y,
    int64_t timestamp_us) {
  std::vector<NormalizedPointerEvent> events;
  if (mouse_ && mouse_->buttons == 0 && mouse_->view_id != view_id) {
    events.push_back(mouseEvent(PointerPhase::kRemove, timestamp_us));
    mouse_.reset();
  }
  ensureMouseAdded(view_id, x, y, timestamp_us, events);

  mouse_->x = x;
  mouse_->y = y;
  const auto rest = pointerButton(button_mask, pressed, timestamp_us);
  events.insert(events.end(), rest.begin(), rest.end());
  return events;
}

std::vector<NormalizedPointerEvent> InputRouter::pointerButton(
    int64_t button_mask,
    bool pressed,
    int64_t timestamp_us) {
  if (!mouse_) {
    return {};
  }
  const int64_t previous = mouse_->buttons;
  mouse_->buttons =
      pressed ? previous | button_mask : previous & ~button_mask;
  if (previous == mouse_->buttons) {
    return {};
  }
  PointerPhase phase = PointerPhase::kMove;
  if (previous == 0) {
    phase = PointerPhase::kDown;
  } else if (mouse_->buttons == 0) {
    phase = PointerPhase::kUp;
  }
  return {mouseEvent(phase, timestamp_us, mouse_->buttons)};
}

std::vector<NormalizedPointerEvent> InputRouter::pointerScroll(
    double scroll_x,
    double scroll_y,
    int64_t timestamp_us) {
  if (!mouse_) {
    return {};
  }
  NormalizedPointerEvent event = mouseEvent(
      mouse_->buttons == 0 ? PointerPhase::kHover : PointerPhase::kMove,
      timestamp_us, mouse_->buttons);
  event.scroll_x = scroll_x;
  event.scroll_y = scroll_y;
  return {event};
}

std::optional<ViewId> InputRouter::touchView(int32_t touch_id) const {
  const auto it = active_touches_.find(touch_id);
  return it == active_touches_.end() ? std::nullopt
                                     : std::optional(it->second.view_id);
}

std::vector<NormalizedPointerEvent> InputRouter::cancelView(
    ViewId view_id,
    int64_t timestamp_us) {
  std::vector<int32_t> ids;
  for (const auto& [id, touch] : active_touches_) {
    if (touch.view_id == view_id) {
      ids.push_back(id);
    }
  }
  std::sort(ids.begin(), ids.end());

  std::vector<NormalizedPointerEvent> events;
  for (const int32_t id : ids) {
    const auto batch = touchCancel(id, timestamp_us);
    events.insert(events.end(), batch.begin(), batch.end());
  }
  if (mouseView() == view_id) {
    const auto batch = pointerLeave(timestamp_us);
    events.insert(events.end(), batch.begin(), batch.end());
  }
  return events;
}

}  // namespace switch_launcher::embedder
