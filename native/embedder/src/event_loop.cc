#include "event_loop.h"

#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/timerfd.h>
#include <unistd.h>

#include <cerrno>
#include <ctime>
#include <utility>

namespace switch_launcher::embedder {
namespace {

constexpr int kMaxEpollEvents = 32;
constexpr uint64_t kNsPerSec = 1000000000ULL;

timespec nsToTimespec(uint64_t ns) noexcept {
  timespec ts{};
  ts.tv_sec = static_cast<time_t>(ns / kNsPerSec);
  ts.tv_nsec = static_cast<long>(ns % kNsPerSec);
  return ts;
}

}  // namespace

EventLoop::EventLoop() : owner_thread_id_(std::this_thread::get_id()) {
  epoll_fd_ = ::epoll_create1(EPOLL_CLOEXEC);
  timer_fd_ = ::timerfd_create(CLOCK_MONOTONIC, TFD_NONBLOCK | TFD_CLOEXEC);
  event_fd_ = ::eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);

  if (!isValid()) {
    if (event_fd_ >= 0) {
      ::close(event_fd_);
      event_fd_ = -1;
    }
    if (timer_fd_ >= 0) {
      ::close(timer_fd_);
      timer_fd_ = -1;
    }
    if (epoll_fd_ >= 0) {
      ::close(epoll_fd_);
      epoll_fd_ = -1;
    }
    return;
  }

  epoll_event timer_ev{};
  timer_ev.events = EPOLLIN;
  timer_ev.data.fd = timer_fd_;
  ::epoll_ctl(epoll_fd_, EPOLL_CTL_ADD, timer_fd_, &timer_ev);

  epoll_event event_ev{};
  event_ev.events = EPOLLIN;
  event_ev.data.fd = event_fd_;
  ::epoll_ctl(epoll_fd_, EPOLL_CTL_ADD, event_fd_, &event_ev);
}

EventLoop::~EventLoop() {
  if (event_fd_ >= 0) {
    ::close(event_fd_);
  }
  if (timer_fd_ >= 0) {
    ::close(timer_fd_);
  }
  if (epoll_fd_ >= 0) {
    ::close(epoll_fd_);
  }
}

uint64_t EventLoop::monotonicNowNs() noexcept {
  timespec ts{};
  if (::clock_gettime(CLOCK_MONOTONIC, &ts) != 0) {
    return 0;
  }
  return static_cast<uint64_t>(ts.tv_sec) * kNsPerSec +
         static_cast<uint64_t>(ts.tv_nsec);
}

bool EventLoop::isValid() const noexcept {
  return epoll_fd_ >= 0 && timer_fd_ >= 0 && event_fd_ >= 0;
}

bool EventLoop::isCurrentThread() const noexcept {
  return std::this_thread::get_id() ==
         owner_thread_id_.load(std::memory_order_acquire);
}

bool EventLoop::addFd(int fd, uint32_t events, FdCallback callback) {
  if (!isValid() || fd < 0 || !callback) {
    return false;
  }
  if (fd == timer_fd_ || fd == event_fd_ || fd == epoll_fd_) {
    return false;
  }
  if (fd_callbacks_.contains(fd)) {
    return false;
  }

  epoll_event ev{};
  ev.events = events;
  ev.data.fd = fd;
  if (::epoll_ctl(epoll_fd_, EPOLL_CTL_ADD, fd, &ev) != 0) {
    return false;
  }

  fd_callbacks_.emplace(fd, std::move(callback));
  return true;
}

bool EventLoop::addSource(int fd,
                          TaskCallback prepare,
                          std::function<void(bool readable)> dispatch) {
  if (!prepare || !dispatch) {
    return false;
  }
  if (!addFd(fd, EPOLLIN, [](int, uint32_t) {})) {
    return false;
  }
  sources_.emplace(fd, Source{std::move(prepare), std::move(dispatch)});
  return true;
}

bool EventLoop::removeFd(int fd) {
  if (!isValid() || fd < 0) {
    return false;
  }
  if (fd == timer_fd_ || fd == event_fd_ || fd == epoll_fd_) {
    return false;
  }
  const auto it = fd_callbacks_.find(fd);
  if (it == fd_callbacks_.end()) {
    return false;
  }

  ::epoll_ctl(epoll_fd_, EPOLL_CTL_DEL, fd, nullptr);
  fd_callbacks_.erase(it);
  sources_.erase(fd);
  return true;
}

void EventLoop::postTask(uint64_t target_time_ns, TaskCallback task) {
  if (!isValid() || !task) {
    return;
  }

  const uint64_t now_ns = monotonicNowNs();
  bool need_wakeup = false;

  {
    std::lock_guard<std::mutex> lock(tasks_mutex_);
    const bool was_empty = tasks_.empty();
    const uint64_t prev_top = was_empty ? 0 : tasks_.top().target_time_ns;

    tasks_.push(ScheduledTask{
        .target_time_ns = target_time_ns,
        .sequence = next_sequence_++,
        .callback = std::move(task),
    });

    const uint64_t new_top = tasks_.top().target_time_ns;
    if (new_top <= now_ns) {
      // Never pass {0, 0} to timerfd_settime (it disarms the timer).
      // Signal eventfd so epoll_wait returns immediately.
      need_wakeup = true;
    } else if (was_empty || new_top < prev_top) {
      rearmTimerLocked(now_ns);
    }
  }

  if (need_wakeup) {
    wakeup();
  }
}

int EventLoop::runOnce(int timeout_ms) {
  if (!isValid()) {
    return -1;
  }

  for (auto& [fd, source] : sources_) {
    source.prepare();
  }

  epoll_event events[kMaxEpollEvents];
  int count = 0;
  do {
    count = ::epoll_wait(epoll_fd_, events, kMaxEpollEvents, timeout_ms);
  } while (count < 0 && errno == EINTR && !stop_requested_.load(std::memory_order_acquire));
  const int wait_error = count < 0 ? errno : 0;

  // Sources first: until then other threads cannot read their connection.
  for (auto& [fd, source] : sources_) {
    bool readable = false;
    for (int i = 0; i < count; ++i) {
      readable = readable || events[i].data.fd == fd;
    }
    source.dispatch(readable);
  }

  if (count < 0) {
    if (wait_error == EINTR) {
      return 0;
    }
    return -1;
  }

  if (count == 0) {
    return 0;
  }

  int dispatched = 0;
  bool should_drain_tasks = false;

  for (int i = 0; i < count; ++i) {
    const int fd = events[i].data.fd;
    if (fd == event_fd_) {
      drainEventFd();
      should_drain_tasks = true;
      continue;
    }
    if (fd == timer_fd_) {
      drainTimerFd();
      should_drain_tasks = true;
      continue;
    }

    if (sources_.contains(fd)) {
      ++dispatched;
      continue;
    }

    // Re-lookup in case an earlier callback in this batch removed `fd`.
    const auto it = fd_callbacks_.find(fd);
    if (it == fd_callbacks_.end()) {
      continue;
    }
    // Copy callback locally so it survives self-removal during invocation.
    FdCallback cb = it->second;
    cb(fd, events[i].events);
    ++dispatched;
  }

  if (should_drain_tasks) {
    dispatched += drainAndRunDueTasks();
  }

  return dispatched;
}

void EventLoop::run() {
  owner_thread_id_.store(std::this_thread::get_id(), std::memory_order_release);
  while (!stop_requested_.load(std::memory_order_acquire)) {
    const int rc = runOnce(-1);
    if (rc < 0) {
      break;
    }
  }
}

void EventLoop::stop() {
  stop_requested_.store(true, std::memory_order_release);
  wakeup();
}

void EventLoop::wakeup() noexcept {
  if (event_fd_ < 0) {
    return;
  }
  const uint64_t one = 1;
  ssize_t n = 0;
  do {
    n = ::write(event_fd_, &one, sizeof(one));
  } while (n < 0 && errno == EINTR);
}

void EventLoop::drainEventFd() noexcept {
  if (event_fd_ < 0) {
    return;
  }
  uint64_t value = 0;
  while (true) {
    const ssize_t n = ::read(event_fd_, &value, sizeof(value));
    if (n >= 0) {
      continue;
    }
    if (errno == EINTR) {
      continue;
    }
    break;
  }
}

void EventLoop::drainTimerFd() noexcept {
  if (timer_fd_ < 0) {
    return;
  }
  uint64_t expirations = 0;
  while (true) {
    const ssize_t n = ::read(timer_fd_, &expirations, sizeof(expirations));
    if (n >= 0) {
      continue;
    }
    if (errno == EINTR) {
      continue;
    }
    break;
  }
}

void EventLoop::rearmTimerLocked(uint64_t now_ns) noexcept {
  if (timer_fd_ < 0) {
    return;
  }

  itimerspec spec{};
  if (tasks_.empty()) {
    if (armed_deadline_ns_ == 0) {
      return;
    }
    // Disarm timerfd so epoll_wait sleeps with zero wakeups.
    ::timerfd_settime(timer_fd_, TFD_TIMER_ABSTIME, &spec, nullptr);
    armed_deadline_ns_ = 0;
    return;
  }

  const uint64_t next_ns = tasks_.top().target_time_ns;
  if (next_ns <= now_ns) {
    if (armed_deadline_ns_ != 0) {
      ::timerfd_settime(timer_fd_, TFD_TIMER_ABSTIME, &spec, nullptr);
      armed_deadline_ns_ = 0;
    }
    return;
  }

  if (armed_deadline_ns_ == next_ns) {
    return;
  }

  spec.it_value = nsToTimespec(next_ns);
  ::timerfd_settime(timer_fd_, TFD_TIMER_ABSTIME, &spec, nullptr);
  armed_deadline_ns_ = next_ns;
}

int EventLoop::drainAndRunDueTasks() {
  std::vector<TaskCallback> ready;
  const uint64_t now_ns = monotonicNowNs();

  {
    std::lock_guard<std::mutex> lock(tasks_mutex_);
    // The timerfd we just read has already fired for armed_deadline_ns_.
    armed_deadline_ns_ = 0;
    while (!tasks_.empty() && tasks_.top().target_time_ns <= now_ns) {
      // top() is const; moving the callback leaves the heap order intact.
      ready.push_back(
          std::move(const_cast<ScheduledTask&>(tasks_.top()).callback));
      tasks_.pop();
    }
    rearmTimerLocked(now_ns);
  }

  for (auto& cb : ready) {
    cb();
  }
  return static_cast<int>(ready.size());
}

}  // namespace switch_launcher::embedder
