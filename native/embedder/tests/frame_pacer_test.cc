#include "frame_pacer.h"

#include <cstdlib>
#include <iostream>
#include <limits>
#include <optional>

namespace {

using switch_launcher::embedder::FramePacer;
using switch_launcher::embedder::modeRefreshRate;
using switch_launcher::embedder::sanitizedRefreshRate;

int g_failures = 0;

void check(bool condition, const char* expr, int line) {
  if (!condition) {
    std::cerr << "FAIL line " << line << ": " << expr << '\n';
    ++g_failures;
  }
}

#define CHECK(expr) check((expr), #expr, __LINE__)

// A 100 Hz screen and a clock the test moves by hand, in milliseconds.
constexpr uint64_t ms(uint64_t n) {
  return n * 1000000ULL;
}

FramePacer pacer100() {
  FramePacer pacer;
  pacer.setRefreshRate(100.0);
  return pacer;
}

FramePacer::Vsync vsync(intptr_t baton, uint64_t start) {
  return {baton, start, start + ms(10)};
}

void testRefreshRateFallback() {
  CHECK(sanitizedRefreshRate(144.0) == 144.0);
  CHECK(sanitizedRefreshRate(59.94) == 59.94);
  CHECK(sanitizedRefreshRate(0.0) == 60.0);
  CHECK(sanitizedRefreshRate(-1.0) == 60.0);
  CHECK(sanitizedRefreshRate(1000.5) == 60.0);
  CHECK(sanitizedRefreshRate(std::numeric_limits<double>::quiet_NaN()) == 60.0);

  FramePacer pacer;
  pacer.setRefreshRate(0.0);
  CHECK(!pacer.request(1, ms(100)));
  const auto first = pacer.timer(ms(100), false);
  CHECK(first && first->target_ns - first->start_ns == 1000000000ULL / 60);
}

void testModeRefreshRate() {
  // 1920x1080 at 60 Hz (CTA-861), then its interlaced and double-scan forms.
  CHECK(modeRefreshRate(148500000, 2200, 1125, false, false) == 60.0);
  CHECK(modeRefreshRate(74250000, 2200, 1125, true, false) == 60.0);
  CHECK(modeRefreshRate(148500000, 2200, 1125, false, true) == 30.0);
  CHECK(modeRefreshRate(0, 2200, 1125, false, false) == 0.0);
  CHECK(modeRefreshRate(148500000, 0, 1125, false, false) == 0.0);
}

void testNoDeadlineAtRest() {
  FramePacer pacer = pacer100();
  CHECK(!pacer.deadline());
  CHECK(!pacer.timer(ms(100), false));
  CHECK(!pacer.frameDone(ms(100)));
  CHECK(!pacer.deadline());
}

void testTimerPacesWhatIsNotOnScreen() {
  FramePacer pacer = pacer100();
  // The first frame goes at once.
  CHECK(!pacer.request(1, ms(100)));
  CHECK(pacer.deadline() == ms(100));
  CHECK(pacer.timer(ms(100), false) == vsync(1, ms(100)));
  CHECK(!pacer.deadline());

  // The next one waits for the period.
  CHECK(!pacer.request(2, ms(102)));
  CHECK(pacer.deadline() == ms(110));
  CHECK(!pacer.timer(ms(109), false));
  // A late timer keeps its tick: no drift.
  CHECK(pacer.timer(ms(111), false) == vsync(2, ms(110)));
  CHECK(!pacer.request(3, ms(112)));
  CHECK(pacer.deadline() == ms(120));
  // Very late, the tick is now.
  CHECK(pacer.timer(ms(150), false) == vsync(3, ms(150)));

  // After a rest, at once again.
  CHECK(!pacer.request(4, ms(500)));
  CHECK(pacer.deadline() == ms(500));
}

void testFrameCallbackPaces() {
  FramePacer pacer = pacer100();
  CHECK(!pacer.request(1, ms(100)));
  // Before the tick.
  CHECK(pacer.frameDone(ms(107)) == vsync(1, ms(107)));
  CHECK(!pacer.deadline());
  // The timer armed for that baton is stale.
  CHECK(!pacer.timer(ms(120), false));

  // Still expected at the tick: the timer waits for it.
  CHECK(!pacer.request(2, ms(108)));
  CHECK(!pacer.timer(ms(117), true));
  CHECK(pacer.deadline() == ms(127));
  CHECK(pacer.frameDone(ms(118)) == vsync(2, ms(118)));
}

void testCallbackThatNeverComes() {
  FramePacer pacer = pacer100();
  CHECK(!pacer.request(1, ms(100)));
  CHECK(!pacer.timer(ms(100), true));
  CHECK(!pacer.timer(ms(109), true));
  CHECK(pacer.timer(ms(110), true) == vsync(1, ms(110)));
  CHECK(!pacer.deadline());
}

void testTwoViewsGiveOneVsyncPerRefresh() {
  FramePacer pacer = pacer100();
  CHECK(!pacer.request(1, ms(100)));
  // Main view's callback, then the Guide's for the same refresh, after the
  // engine already asked for the next frame.
  CHECK(pacer.frameDone(ms(110)) == vsync(1, ms(110)));
  CHECK(!pacer.request(2, ms(110)));
  CHECK(!pacer.frameDone(ms(110) + 200000));
  CHECK(pacer.deadline() == ms(120));
  CHECK(pacer.frameDone(ms(120)) == vsync(2, ms(120)));

  // A callback close to a timer answer is not such a twin.
  CHECK(!pacer.request(3, ms(128)));
  CHECK(pacer.timer(ms(130), false) == vsync(3, ms(130)));
  CHECK(!pacer.request(4, ms(131)));
  CHECK(pacer.frameDone(ms(131)) == vsync(4, ms(131)));
}

void testEveryBatonComesBackOnce() {
  FramePacer pacer = pacer100();
  CHECK(!pacer.request(1, ms(100)));
  CHECK(pacer.request(2, ms(101)) == vsync(1, ms(101)));
  CHECK(pacer.stop(ms(102)) == vsync(2, ms(102)));
  CHECK(!pacer.stop(ms(102)));
  CHECK(!pacer.frameDone(ms(120)));
  CHECK(!pacer.timer(ms(200), false));
  // Asked while stopping: answered on the spot.
  CHECK(pacer.request(3, ms(300)) == vsync(3, ms(300)));
  CHECK(!pacer.deadline());
}

}  // namespace

int main() {
  testRefreshRateFallback();
  testModeRefreshRate();
  testNoDeadlineAtRest();
  testTimerPacesWhatIsNotOnScreen();
  testFrameCallbackPaces();
  testCallbackThatNeverComes();
  testTwoViewsGiveOneVsyncPerRefresh();
  testEveryBatonComesBackOnce();

  if (g_failures != 0) {
    std::cerr << g_failures << " check(s) failed\n";
    return EXIT_FAILURE;
  }
  std::cout << "All frame_pacer_test checks passed.\n";
  return EXIT_SUCCESS;
}
