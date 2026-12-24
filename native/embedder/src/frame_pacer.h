#pragma once

#include <cstdint>
#include <optional>
#include <variant>

namespace switch_launcher::embedder {

// The refresh rate to work with: the one given, or 60 Hz when it is unknown or
// absurd (0, above 1000 Hz).
double sanitizedRefreshRate(double hz) noexcept;

// The refresh rate of a video timing, as XRandR describes it. 0 if unknown.
double modeRefreshRate(uint64_t dot_clock_hz,
                       unsigned h_total,
                       unsigned v_total,
                       bool interlaced,
                       bool double_scan) noexcept;

// Decides when to answer the engine's vsync baton, and with which times. It
// only decides: the caller says what happened and when, hands the answers to
// the engine and calls timer() at deadline(). Every baton given to request()
// comes back exactly once. Times are CLOCK_MONOTONIC ns. Not thread-safe.
//
// The screen's period paces, one tick after the previous one. A frame callback
// from the compositor, when there is one, is the tick.
class FramePacer {
 public:
  struct Vsync {
    intptr_t baton = 0;
    uint64_t start_ns = 0;
    uint64_t target_ns = 0;

    bool operator==(const Vsync&) const = default;
  };

  void setRefreshRate(double hz) noexcept;

  // The engine wants a frame. Returns what must be answered at once: the
  // previous baton if it was still waiting (none may be lost), or this one if
  // the pacer is stopped.
  std::optional<Vsync> request(intptr_t baton, uint64_t now_ns) noexcept;
  // The compositor sent a frame callback.
  std::optional<Vsync> frameDone(uint64_t now_ns) noexcept;
  // deadline() may have been reached; early and stale calls do nothing.
  // `done_expected`: a surface on screen has a frame callback outstanding.
  std::optional<Vsync> timer(uint64_t now_ns, bool done_expected) noexcept;
  // The engine is stopping: nothing waits any more.
  std::optional<Vsync> stop(uint64_t now_ns) noexcept;

  // When to call timer(). Empty when no baton waits: no wakeup at rest.
  std::optional<uint64_t> deadline() const noexcept;

 private:
  struct Idle {};
  struct AwaitingTimer {
    intptr_t baton;
    uint64_t deadline_ns;
  };
  // The frame callback was due by the tick and is late, or will never come (a
  // surface the compositor does not draw): one more period, no longer.
  struct AwaitingDone {
    intptr_t baton;
    uint64_t deadline_ns;
  };
  struct Stopped {};

  Vsync answer(intptr_t baton, uint64_t tick_ns) noexcept;
  // Answers the waiting baton, if any, and leaves the pacer idle.
  std::optional<Vsync> flush(uint64_t tick_ns) noexcept;

  std::variant<Idle, AwaitingTimer, AwaitingDone, Stopped> state_;
  uint64_t period_ns_ = 1000000000ULL / 60;
  std::optional<uint64_t> last_tick_ns_;
  // Of the last answer a frame callback gave: each visible surface sends its
  // own for one refresh, only the first one counts.
  std::optional<uint64_t> last_done_ns_;
};

}  // namespace switch_launcher::embedder
