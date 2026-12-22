#pragma once

#include <sys/types.h>

#include <cstdint>
#include <map>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace switch_launcher::daemon {

/// Handle describing a spawned application process group / cgroup scope.
struct ProcessScope {
  pid_t pid = -1;
  pid_t pgid = -1;
  int pidfd = -1;
  std::string cgroup_path;

  bool isValid() const { return pid > 0; }
};

struct ProcessUsage {
  uint64_t cpu_usage_usec = 0;
  bool has_memory = false;
  uint64_t memory_bytes = 0;

  bool operator==(const ProcessUsage&) const = default;
};

struct SpawnRequest {
  std::string executable;
  std::vector<std::string> arguments;
  std::string cwd;
  std::map<std::string, std::string> environment;
  std::vector<std::string> wrapper;
  std::string cgroup_path;
};

struct SpawnResult {
  bool ok = false;
  ProcessScope scope;
  std::string error;
};

struct ProcessExitStatus {
  bool exited = false;
  int exit_code = 0;
  int term_signal = 0;
};

/// Abstract port for process spawning, freezing, termination, liveness and
/// cgroup usage accounting (mockable in unit tests).
class ProcessPort {
 public:
  virtual ~ProcessPort() = default;

  virtual SpawnResult spawn(const SpawnRequest& request) = 0;
  virtual bool pause(const ProcessScope& scope) = 0;
  virtual bool resume(const ProcessScope& scope) = 0;
  virtual bool terminate(const ProcessScope& scope, int timeout_ms) = 0;
  virtual bool isAlive(const ProcessScope& scope) = 0;
  virtual ProcessExitStatus pollExit(ProcessScope& scope) = 0;
  virtual void releaseScope(ProcessScope& scope) = 0;
  virtual std::optional<ProcessUsage> readUsage(
      const std::string& cgroup_path) = 0;
};

/// Pure helper parsing cgroup v2 `cpu.stat`, `memory.current`, and
/// `memory.stat` (`memory.current - inactive_file`, clamped at 0).
std::optional<ProcessUsage> parseCgroupUsage(std::string_view cpu_stat,
                                             std::string_view memory_current,
                                             std::string_view memory_stat);

/// Writes a small control string to an existing sysfs/cgroup file.
/// Never creates missing files.
bool writeExistingControlFile(const std::string& path, std::string_view value);

/// Reads an entire small text file (returns empty string on error).
std::string readSmallTextFile(const std::string& path);

/// Linux ProcessPort implementation using fork + setsid + execve (no shell),
/// pidfd_open (with fallback when SYS_pidfd_open returns ENOSYS), cgroup.freeze
/// / cgroup.kill, and SIGSTOP / SIGCONT / SIGTERM / SIGKILL fallbacks.
class LinuxProcessPort final : public ProcessPort {
 public:
  LinuxProcessPort() = default;
  ~LinuxProcessPort() override = default;

  SpawnResult spawn(const SpawnRequest& request) override;
  bool pause(const ProcessScope& scope) override;
  bool resume(const ProcessScope& scope) override;
  bool terminate(const ProcessScope& scope, int timeout_ms) override;
  bool isAlive(const ProcessScope& scope) override;
  ProcessExitStatus pollExit(ProcessScope& scope) override;
  void releaseScope(ProcessScope& scope) override;
  std::optional<ProcessUsage> readUsage(
      const std::string& cgroup_path) override;
};

}  // namespace switch_launcher::daemon
