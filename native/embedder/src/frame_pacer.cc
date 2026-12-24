#include "frame_pacer.h"

#include <algorithm>

namespace switch_launcher::embedder {
namespace {

template <typename... Ts>
struct Overloaded : Ts... {
  using Ts::operator()...;
};
template <typename... Ts>
Overloaded(Ts...) -> Overloaded<Ts...>;

}  // namespace

double sanitizedRefreshRate(double hz) noexcept {
  // Written so that NaN falls back too.
  return hz >= 1.0 && hz <= 1000.0 ? hz : 60.0;
}

double modeRefreshRate(uint64_t dot_clock_hz,
                       unsigned h_total,
                       unsigned v_total,
                       bool interlaced,
                       bool double_scan) noexcept {
  double lines = v_total;
  if (double_scan) {
    lines *= 2;
  }
  if (interlaced) {
    lines /= 2;
  }
  const double pixels = static_cast<double>(h_total) * lines;
  return pixels > 0 ? static_cast<double>(dot_clock_hz) / pixels : 0.0;
}

void FramePacer::setRefreshRate(double hz) noexcept {
  period_ns_ = static_cast<uint64_t>(1e9 / sanitizedRefreshRate(hz));
}

std::optional<FramePacer::Vsync> FramePacer::request(intptr_t baton,
                                                     uint64_t now_ns) noexcept {
  if (std::holds_alternative<Stopped>(state_)) {
    return Vsync{baton, now_ns, now_ns + period_ns_};
  }
  const std::optional<Vsync> displaced = flush(now_ns);
  const uint64_t next =
      last_tick_ns_ ? std::max(now_ns, *last_tick_ns_ + period_ns_) : now_ns;
  state_ = AwaitingTimer{baton, next};
  return displaced;
}

std::optional<FramePacer::Vsync> FramePacer::frameDone(
    uint64_t now_ns) noexcept {
  // A quarter of a period: still shorter than a real refresh when the rate is
  // unknown and the screen faster than assumed.
  if (last_done_ns_ && now_ns < *last_done_ns_ + period_ns_ / 4) {
    return std::nullopt;
  }
  const std::optional<Vsync> vsync = flush(now_ns);
  if (vsync) {
    last_done_ns_ = now_ns;
  }
  return vsync;
}

std::optional<FramePacer::Vsync> FramePacer::timer(
    uint64_t now_ns,
    bool done_expected) noexcept {
  const std::optional<uint64_t> due = deadline();
  if (!due || now_ns < *due) {
    return std::nullopt;
  }
  if (const auto* waiting = std::get_if<AwaitingTimer>(&state_)) {
    if (done_expected) {
      state_ = AwaitingDone{waiting->baton, now_ns + period_ns_};
      return std::nullopt;
    }
    // A timer a little late keeps the tick it was for, so that the lateness
    // does not add up frame after frame.
    return flush(now_ns - *due < period_ns_ ? *due : now_ns);
  }
  return flush(now_ns);
}

std::optional<FramePacer::Vsync> FramePacer::stop(uint64_t now_ns) noexcept {
  const std::optional<Vsync> vsync = flush(now_ns);
  state_ = Stopped{};
  return vsync;
}

std::optional<uint64_t> FramePacer::deadline() const noexcept {
  return std::visit(
      Overloaded{
          [](const Idle&) -> std::optional<uint64_t> { return std::nullopt; },
          [](const AwaitingTimer& s) -> std::optional<uint64_t> {
            return s.deadline_ns;
          },
          [](const AwaitingDone& s) -> std::optional<uint64_t> {
            return s.deadline_ns;
          },
          [](const Stopped&) -> std::optional<uint64_t> {
            return std::nullopt;
          },
      },
      state_);
}

FramePacer::Vsync FramePacer::answer(intptr_t baton,
                                     uint64_t tick_ns) noexcept {
  state_ = Idle{};
  last_tick_ns_ = tick_ns;
  return {baton, tick_ns, tick_ns + period_ns_};
}

std::optional<FramePacer::Vsync> FramePacer::flush(uint64_t tick_ns) noexcept {
  return std::visit(
      Overloaded{
          [](const Idle&) -> std::optional<Vsync> { return std::nullopt; },
          [&](const AwaitingTimer& s) -> std::optional<Vsync> {
            return answer(s.baton, tick_ns);
          },
          [&](const AwaitingDone& s) -> std::optional<Vsync> {
            return answer(s.baton, tick_ns);
          },
          [](const Stopped&) -> std::optional<Vsync> { return std::nullopt; },
      },
      state_);
}

}  // namespace switch_launcher::embedder
