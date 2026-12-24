#pragma once

#include <atomic>
#include <cstdint>
#include <functional>
#include <mutex>
#include <queue>
#include <thread>
#include <unordered_map>
#include <vector>

namespace switch_launcher::embedder {

// Single epoll-based event loop multiplexing platform file descriptors,
// CLOCK_MONOTONIC delayed tasks (timerfd), and cross-thread wakeups (eventfd).
//
// When no immediate or delayed tasks are queued, timerfd is disarmed so
// epoll_wait sleeps indefinitely at 0% CPU.
class EventLoop {
 public:
  using FdCallback = std::function<void(int fd, uint32_t events)>;
  using TaskCallback = std::function<void()>;

  EventLoop();
  ~EventLoop();

  EventLoop(const EventLoop&) = delete;
  EventLoop& operator=(const EventLoop&) = delete;
  EventLoop(EventLoop&&) = delete;
  EventLoop& operator=(EventLoop&&) = delete;

  static uint64_t monotonicNowNs() noexcept;

  bool isValid() const noexcept;
  bool isCurrentThread() const noexcept;

  // Registers `fd` for the given epoll event mask (e.g. EPOLLIN).
  // Returns false if the loop is invalid, fd < 0, or fd is already registered.
  bool addFd(int fd, uint32_t events, FdCallback callback);

  // Registers a readable `fd` whose library queues events on its own
  // (libwayland, Xlib). Around every wait, `prepare` runs before and
  // `dispatch` first thing after, readable or not, so that the two always pair.
  // Neither may add or remove sources.
  bool addSource(int fd,
                 TaskCallback prepare,
                 std::function<void(bool readable)> dispatch);

  // Unregisters `fd` from epoll. Returns false if `fd` was not registered.
  bool removeFd(int fd);

  // Schedules `task` to run at `target_time_ns` (CLOCK_MONOTONIC nanoseconds).
  // Safe to call from any thread. Passing 0 or a timestamp <= now runs the task
  // on the next loop iteration.
  void postTask(uint64_t target_time_ns, TaskCallback task);

  // Waits up to `timeout_ms` (-1 = infinite) for I/O or tasks and dispatches
  // ready callbacks. Returns the number of dispatched events/tasks, or -1 on
  // fatal epoll error (EINTR returns 0).
  int runOnce(int timeout_ms = -1);

  // Runs `runOnce(-1)` until `stop()` is called.
  void run();

  // Requests `run()` to exit cleanly. Safe to call from any thread.
  void stop();

 private:
  struct ScheduledTask {
    uint64_t target_time_ns = 0;
    uint64_t sequence = 0;
    TaskCallback callback;

    bool operator>(const ScheduledTask& other) const noexcept {
      if (target_time_ns != other.target_time_ns) {
        return target_time_ns > other.target_time_ns;
      }
      return sequence > other.sequence;
    }
  };

  struct Source {
    TaskCallback prepare;
    std::function<void(bool readable)> dispatch;
  };

  void wakeup() noexcept;
  void drainEventFd() noexcept;
  void drainTimerFd() noexcept;
  void rearmTimerLocked(uint64_t now_ns) noexcept;
  int drainAndRunDueTasks();

  int epoll_fd_ = -1;
  int timer_fd_ = -1;
  int event_fd_ = -1;

  std::atomic<std::thread::id> owner_thread_id_;
  std::atomic<bool> stop_requested_{false};

  std::unordered_map<int, FdCallback> fd_callbacks_;
  std::unordered_map<int, Source> sources_;

  std::mutex tasks_mutex_;
  std::priority_queue<ScheduledTask,
                      std::vector<ScheduledTask>,
                      std::greater<ScheduledTask>>
      tasks_;
  uint64_t next_sequence_ = 0;
  uint64_t armed_deadline_ns_ = 0;
};

}  // namespace switch_launcher::embedder
