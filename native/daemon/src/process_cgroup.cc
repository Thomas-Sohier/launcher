#include "process_cgroup.h"

#include <fcntl.h>
#include <signal.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <unistd.h>

#include <algorithm>
#include <charconv>
#include <chrono>
#include <csignal>
#include <cstring>
#include <fstream>
#include <sstream>
#include <thread>

extern char** environ;

#ifndef PIDFD_NONBLOCK
#define PIDFD_NONBLOCK O_NONBLOCK
#endif

namespace switch_launcher::daemon {

namespace {

std::optional<uint64_t> parseUint64Trimmed(std::string_view text) {
  while (!text.empty() &&
         (text.front() == ' ' || text.front() == '\t' || text.front() == '\r' ||
          text.front() == '\n')) {
    text.remove_prefix(1);
  }
  while (!text.empty() &&
         (text.back() == ' ' || text.back() == '\t' || text.back() == '\r' ||
          text.back() == '\n')) {
    text.remove_suffix(1);
  }
  if (text.empty()) return std::nullopt;
  uint64_t value = 0;
  const char* begin = text.data();
  const char* end = text.data() + text.size();
  auto res = std::from_chars(begin, end, value);
  if (res.ec != std::errc{} || res.ptr != end) return std::nullopt;
  return value;
}

std::optional<uint64_t> findStatField(std::string_view content,
                                      std::string_view key) {
  std::size_t pos = 0;
  while (pos < content.size()) {
    std::size_t end = content.find('\n', pos);
    if (end == std::string_view::npos) end = content.size();
    std::string_view line = content.substr(pos, end - pos);
    if (line.size() > key.size() && line.substr(0, key.size()) == key &&
        line[key.size()] == ' ') {
      return parseUint64Trimmed(line.substr(key.size() + 1));
    }
    pos = end + 1;
  }
  return std::nullopt;
}

std::string resolveExecutable(const std::string& program,
                              const std::map<std::string, std::string>& env) {
  if (program.empty()) return {};
  if (program.find('/') != std::string::npos) {
    return program;
  }
  std::string path_env;
  if (auto it = env.find("PATH"); it != env.end()) {
    path_env = it->second;
  } else if (const char* sys_path = std::getenv("PATH"); sys_path != nullptr) {
    path_env = sys_path;
  }
  std::size_t start = 0;
  while (start <= path_env.size()) {
    std::size_t colon = path_env.find(':', start);
    const std::string dir = (colon == std::string::npos)
                                ? path_env.substr(start)
                                : path_env.substr(start, colon - start);
    const std::string candidate =
        dir.empty() ? ("./" + program) : (dir + "/" + program);
    if (access(candidate.c_str(), X_OK) == 0) {
      return candidate;
    }
    if (colon == std::string::npos) break;
    start = colon + 1;
  }
  return program;
}

bool isZombieProcess(pid_t pid) {
  const std::string stat_path = "/proc/" + std::to_string(pid) + "/stat";
  const std::string text = readSmallTextFile(stat_path);
  if (text.empty()) return false;
  const auto rparen = text.rfind(')');
  if (rparen == std::string::npos || rparen + 2 >= text.size()) return false;
  return text[rparen + 2] == 'Z';
}

bool signalScope(const ProcessScope& scope, int sig) {
  if (scope.pgid > 0) {
    if (kill(-scope.pgid, sig) == 0) return true;
    if (errno == ESRCH && scope.pid > 0) {
      return kill(scope.pid, sig) == 0;
    }
    return false;
  }
  if (scope.pid > 0) {
    return kill(scope.pid, sig) == 0;
  }
  return false;
}

int tryPidfdOpen(pid_t pid) {
#ifdef SYS_pidfd_open
  const long fd = syscall(SYS_pidfd_open, pid, PIDFD_NONBLOCK);
  if (fd >= 0) return static_cast<int>(fd);
  // ENOSYS or older kernel: caller gracefully falls back to waitpid/kill(0).
  return -1;
#else
  (void)pid;
  return -1;
#endif
}

std::string joinCgroupFile(const std::string& cgroup_path,
                           const char* filename) {
  if (cgroup_path.empty()) return {};
  if (cgroup_path.back() == '/') return cgroup_path + filename;
  return cgroup_path + "/" + filename;
}

}  // namespace

std::optional<ProcessUsage> parseCgroupUsage(std::string_view cpu_stat,
                                             std::string_view memory_current,
                                             std::string_view memory_stat) {
  const auto cpu = findStatField(cpu_stat, "usage_usec");
  if (!cpu.has_value()) return std::nullopt;

  ProcessUsage usage;
  usage.cpu_usage_usec = *cpu;

  const auto mem_curr = parseUint64Trimmed(memory_current);
  const auto inactive = findStatField(memory_stat, "inactive_file");
  if (mem_curr.has_value() && inactive.has_value()) {
    usage.has_memory = true;
    usage.memory_bytes =
        (*mem_curr > *inactive) ? (*mem_curr - *inactive) : 0;
  }
  return usage;
}

bool writeExistingControlFile(const std::string& path, std::string_view value) {
  if (path.empty()) return false;
  // Intentionally omit O_CREAT: a missing control file means the kernel/cgroup
  // feature is unavailable.
  const int fd = open(path.c_str(), O_WRONLY | O_CLOEXEC);
  if (fd < 0) return false;
  std::size_t written = 0;
  while (written < value.size()) {
    const ssize_t n =
        write(fd, value.data() + written, value.size() - written);
    if (n > 0) {
      written += static_cast<std::size_t>(n);
      continue;
    }
    if (n < 0 && errno == EINTR) continue;
    close(fd);
    return false;
  }
  close(fd);
  return true;
}

std::string readSmallTextFile(const std::string& path) {
  if (path.empty()) return {};
  std::ifstream ifs(path, std::ios::in | std::ios::binary);
  if (!ifs.is_open()) return {};
  std::ostringstream oss;
  oss << ifs.rdbuf();
  return oss.str();
}

SpawnResult LinuxProcessPort::spawn(const SpawnRequest& request) {
  SpawnResult result;
  if (request.executable.empty()) {
    result.error = "Executable must not be empty";
    return result;
  }

  std::vector<std::string> full_argv;
  full_argv.reserve(request.wrapper.size() + 1 + request.arguments.size());
  for (const auto& w : request.wrapper) full_argv.push_back(w);
  full_argv.push_back(request.executable);
  for (const auto& a : request.arguments) full_argv.push_back(a);

  if (full_argv.empty() || full_argv[0].empty()) {
    result.error = "Resolved argv[0] is empty";
    return result;
  }

  // Merge inherited environ with request.environment overrides.
  std::map<std::string, std::string> env_map;
  if (environ != nullptr) {
    for (char** p = environ; *p != nullptr; ++p) {
      std::string_view entry(*p);
      const auto eq = entry.find('=');
      if (eq != std::string_view::npos) {
        env_map[std::string(entry.substr(0, eq))] =
            std::string(entry.substr(eq + 1));
      }
    }
  }
  for (const auto& [k, v] : request.environment) {
    env_map[k] = v;
  }

  // Resolve binary path before fork() so the child performs zero allocations.
  const std::string resolved_bin = resolveExecutable(full_argv[0], env_map);

  std::vector<std::string> env_storage;
  env_storage.reserve(env_map.size());
  for (const auto& [k, v] : env_map) {
    env_storage.push_back(k + "=" + v);
  }

  std::vector<char*> argv_ptrs;
  argv_ptrs.reserve(full_argv.size() + 1);
  argv_ptrs.push_back(const_cast<char*>(resolved_bin.c_str()));
  for (std::size_t i = 1; i < full_argv.size(); ++i) {
    argv_ptrs.push_back(const_cast<char*>(full_argv[i].c_str()));
  }
  argv_ptrs.push_back(nullptr);

  std::vector<char*> envp_ptrs;
  envp_ptrs.reserve(env_storage.size() + 1);
  for (auto& kv : env_storage) {
    envp_ptrs.push_back(kv.data());
  }
  envp_ptrs.push_back(nullptr);

  int err_pipe[2] = {-1, -1};
  if (pipe2(err_pipe, O_CLOEXEC) != 0) {
    result.error = std::string("pipe2 failed: ") + std::strerror(errno);
    return result;
  }

  const pid_t pid = fork();
  if (pid < 0) {
    result.error = std::string("fork failed: ") + std::strerror(errno);
    close(err_pipe[0]);
    close(err_pipe[1]);
    return result;
  }

  if (pid == 0) {
    // Child process: async-signal-safe calls only.
    close(err_pipe[0]);

    if (setsid() < 0) {
      const int err = errno;
      (void)write(err_pipe[1], &err, sizeof(err));
      _exit(127);
    }

    if (!request.cwd.empty()) {
      if (chdir(request.cwd.c_str()) != 0) {
        const int err = errno;
        (void)write(err_pipe[1], &err, sizeof(err));
        _exit(127);
      }
    }

    execve(resolved_bin.c_str(), argv_ptrs.data(), envp_ptrs.data());
    const int err = errno;
    (void)write(err_pipe[1], &err, sizeof(err));
    _exit(127);
  }

  // Parent process.
  close(err_pipe[1]);
  int child_errno = 0;
  ssize_t got = 0;
  do {
    got = read(err_pipe[0], &child_errno, sizeof(child_errno));
  } while (got < 0 && errno == EINTR);
  close(err_pipe[0]);

  if (got == sizeof(child_errno) && child_errno != 0) {
    int status = 0;
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {
    }
    result.error = "execve('" + resolved_bin + "') failed: " +
                   std::strerror(child_errno);
    return result;
  }

  result.ok = true;
  result.scope.pid = pid;
  result.scope.pgid = pid;
  result.scope.pidfd = tryPidfdOpen(pid);
  result.scope.cgroup_path = request.cgroup_path;
  return result;
}

bool LinuxProcessPort::pause(const ProcessScope& scope) {
  if (!scope.isValid()) return false;
  if (!scope.cgroup_path.empty()) {
    if (writeExistingControlFile(joinCgroupFile(scope.cgroup_path, "cgroup.freeze"),
                                 "1")) {
      return true;
    }
  }
  return signalScope(scope, SIGSTOP);
}

bool LinuxProcessPort::resume(const ProcessScope& scope) {
  if (!scope.isValid()) return false;
  bool thawed = false;
  if (!scope.cgroup_path.empty()) {
    thawed = writeExistingControlFile(
        joinCgroupFile(scope.cgroup_path, "cgroup.freeze"), "0");
  }
  const bool signaled = signalScope(scope, SIGCONT);
  return thawed || signaled;
}

bool LinuxProcessPort::terminate(const ProcessScope& scope, int timeout_ms) {
  if (!scope.isValid()) return true;

  // Allow a frozen process to observe SIGTERM cleanly if possible.
  if (!scope.cgroup_path.empty()) {
    (void)writeExistingControlFile(
        joinCgroupFile(scope.cgroup_path, "cgroup.freeze"), "0");
  }
  (void)signalScope(scope, SIGCONT);
  (void)signalScope(scope, SIGTERM);

  const auto deadline =
      std::chrono::steady_clock::now() +
      std::chrono::milliseconds(std::max(0, timeout_ms));

  while (std::chrono::steady_clock::now() < deadline) {
    int status = 0;
    const pid_t reaped = waitpid(scope.pid, &status, WNOHANG);
    if (reaped == scope.pid) {
      // Wait briefly if any sibling remains in the process group.
      if (!isAlive(scope)) return true;
    }
    if (!isAlive(scope)) return true;
    std::this_thread::sleep_for(std::chrono::milliseconds(10));
  }

  // Force kill remaining processes in cgroup and process group.
  if (!scope.cgroup_path.empty()) {
    (void)writeExistingControlFile(
        joinCgroupFile(scope.cgroup_path, "cgroup.kill"), "1");
  }
  (void)signalScope(scope, SIGKILL);

  const auto kill_deadline =
      std::chrono::steady_clock::now() + std::chrono::milliseconds(500);
  while (std::chrono::steady_clock::now() < kill_deadline) {
    int status = 0;
    (void)waitpid(scope.pid, &status, WNOHANG);
    if (!isAlive(scope)) return true;
    std::this_thread::sleep_for(std::chrono::milliseconds(10));
  }
  return !isAlive(scope);
}

bool LinuxProcessPort::isAlive(const ProcessScope& scope) {
  if (!scope.isValid()) return false;

  if (scope.pgid > 0) {
    if (kill(-scope.pgid, 0) == 0) {
      if (scope.pgid == scope.pid && isZombieProcess(scope.pid)) {
        return false;
      }
      return true;
    }
    if (errno == EPERM) return true;
  }

  if (kill(scope.pid, 0) == 0) {
    return !isZombieProcess(scope.pid);
  }
  return errno == EPERM;
}

ProcessExitStatus LinuxProcessPort::pollExit(ProcessScope& scope) {
  ProcessExitStatus out;
  if (!scope.isValid()) return out;

  int status = 0;
  const pid_t res = waitpid(scope.pid, &status, WNOHANG);
  if (res == scope.pid) {
    out.exited = true;
    if (WIFEXITED(status)) {
      out.exit_code = WEXITSTATUS(status);
    } else if (WIFSIGNALED(status)) {
      out.term_signal = WTERMSIG(status);
    }
    releaseScope(scope);
  } else if (res < 0 && errno == ECHILD && !isAlive(scope)) {
    out.exited = true;
    releaseScope(scope);
  }
  return out;
}

void LinuxProcessPort::releaseScope(ProcessScope& scope) {
  if (scope.pidfd >= 0) {
    close(scope.pidfd);
    scope.pidfd = -1;
  }
}

std::optional<ProcessUsage> LinuxProcessPort::readUsage(
    const std::string& cgroup_path) {
  if (cgroup_path.empty()) return std::nullopt;
  const std::string cpu_stat =
      readSmallTextFile(joinCgroupFile(cgroup_path, "cpu.stat"));
  if (cpu_stat.empty()) return std::nullopt;
  const std::string mem_curr =
      readSmallTextFile(joinCgroupFile(cgroup_path, "memory.current"));
  const std::string mem_stat =
      readSmallTextFile(joinCgroupFile(cgroup_path, "memory.stat"));
  return parseCgroupUsage(cpu_stat, mem_curr, mem_stat);
}

}  // namespace switch_launcher::daemon
