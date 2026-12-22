#include "ipc_server.h"

#include <sys/epoll.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

#include <algorithm>
#include <cerrno>
#include <cstdlib>
#include <cstring>

namespace switch_launcher::daemon {

namespace {

bool ensureParentDir(const std::string& path, std::string& error) {
  const auto slash = path.find_last_of('/');
  if (slash == std::string::npos || slash == 0) {
    return true;
  }
  const std::string dir = path.substr(0, slash);
  struct stat st {};
  if (stat(dir.c_str(), &st) == 0) {
    if (!S_ISDIR(st.st_mode)) {
      error = "Socket parent path is not a directory: " + dir;
      return false;
    }
    return true;
  }

  // Recursively ensure parent exists.
  if (!ensureParentDir(dir, error)) return false;

  if (mkdir(dir.c_str(), 0700) != 0 && errno != EEXIST) {
    error = "Failed to create socket directory '" + dir + "': " +
            std::strerror(errno);
    return false;
  }
  // Ensure strict permissions on the created directory.
  chmod(dir.c_str(), 0700);
  return true;
}

}  // namespace

std::string defaultDaemonSocketPath() {
  if (const char* override_path = std::getenv(kDaemonSocketEnvVar);
      override_path != nullptr && override_path[0] != '\0') {
    return std::string(override_path);
  }
  const char* runtime_dir = std::getenv("XDG_RUNTIME_DIR");
  if (runtime_dir != nullptr && runtime_dir[0] != '\0') {
    std::string base(runtime_dir);
    while (base.size() > 1 && base.back() == '/') {
      base.pop_back();
    }
    return base + "/" + kDefaultDaemonSocketDir + "/" + kDefaultDaemonSocketName;
  }
  return std::string("/tmp/") + kDefaultDaemonSocketDir + "-" +
         std::to_string(static_cast<unsigned long>(getuid())) + "/" +
         kDefaultDaemonSocketName;
}

IpcServer::~IpcServer() {
  stop();
}

bool IpcServer::start(const std::string& socket_path, std::string& error) {
  stop();

  if (socket_path.empty()) {
    error = "Socket path must not be empty";
    return false;
  }

  struct sockaddr_un addr {};
  if (socket_path.size() >= sizeof(addr.sun_path)) {
    error = "Socket path exceeds sun_path capacity: " + socket_path;
    return false;
  }

  if (!ensureParentDir(socket_path, error)) {
    return false;
  }

  // Remove stale socket file if present.
  struct stat st {};
  if (lstat(socket_path.c_str(), &st) == 0) {
    if (!S_ISSOCK(st.st_mode)) {
      error = "Existing path is not a Unix socket: " + socket_path;
      return false;
    }
    if (unlink(socket_path.c_str()) != 0) {
      error = "Failed to remove stale socket '" + socket_path + "': " +
              std::strerror(errno);
      return false;
    }
  }

  const int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
  if (fd < 0) {
    error = std::string("socket(AF_UNIX) failed: ") + std::strerror(errno);
    return false;
  }

  addr.sun_family = AF_UNIX;
  std::memcpy(addr.sun_path, socket_path.c_str(), socket_path.size() + 1);

  if (bind(fd, reinterpret_cast<struct sockaddr*>(&addr), sizeof(addr)) != 0) {
    error = "bind('" + socket_path + "') failed: " + std::strerror(errno);
    close(fd);
    return false;
  }

  if (chmod(socket_path.c_str(), 0600) != 0) {
    error = "chmod(0600, '" + socket_path + "') failed: " + std::strerror(errno);
    close(fd);
    unlink(socket_path.c_str());
    return false;
  }

  if (listen(fd, 16) != 0) {
    error = "listen('" + socket_path + "') failed: " + std::strerror(errno);
    close(fd);
    unlink(socket_path.c_str());
    return false;
  }

  listen_fd_ = fd;
  socket_path_ = socket_path;
  owns_socket_file_ = true;
  return true;
}

void IpcServer::stop() {
  for (auto& [fd, client] : clients_) {
    (void)client;
    close(fd);
  }
  clients_.clear();

  if (listen_fd_ >= 0) {
    close(listen_fd_);
    listen_fd_ = -1;
  }
  if (owns_socket_file_ && !socket_path_.empty()) {
    unlink(socket_path_.c_str());
    owns_socket_file_ = false;
  }
  socket_path_.clear();
}

std::vector<int> IpcServer::clientFds() const {
  std::vector<int> fds;
  fds.reserve(clients_.size());
  for (const auto& [fd, client] : clients_) {
    (void)client;
    fds.push_back(fd);
  }
  std::sort(fds.begin(), fds.end());
  return fds;
}

std::vector<int> IpcServer::acceptPending() {
  std::vector<int> accepted;
  if (listen_fd_ < 0) return accepted;

  while (true) {
    const int client_fd =
        accept4(listen_fd_, nullptr, nullptr, SOCK_NONBLOCK | SOCK_CLOEXEC);
    if (client_fd < 0) {
      if (errno == EINTR) continue;
      if (errno == EAGAIN || errno == EWOULDBLOCK) break;
      break;
    }
    ClientState state;
    state.fd = client_fd;
    clients_.emplace(client_fd, std::move(state));
    accepted.push_back(client_fd);
  }
  return accepted;
}

bool IpcServer::handleClientEvent(int fd, uint32_t epoll_events) {
  auto it = clients_.find(fd);
  if (it == clients_.end()) return false;

  if ((epoll_events & EPOLLERR) != 0) {
    disconnectClient(fd);
    return false;
  }

  if ((epoll_events & EPOLLOUT) != 0) {
    if (!flushClient(it->second)) {
      disconnectClient(fd);
      return false;
    }
  }

  if ((epoll_events & (EPOLLIN | EPOLLHUP | EPOLLRDHUP)) != 0) {
    if (!readClient(fd)) {
      disconnectClient(fd);
      return false;
    }
  }

  // Re-check existence in case a command handler disconnected this client.
  it = clients_.find(fd);
  if (it == clients_.end()) return false;

  if ((epoll_events & EPOLLHUP) != 0) {
    disconnectClient(fd);
    return false;
  }

  return true;
}

bool IpcServer::wantsWrite(int fd) const {
  auto it = clients_.find(fd);
  if (it == clients_.end()) return false;
  return it->second.out_offset < it->second.out_buffer.size();
}

bool IpcServer::sendResponse(int fd, const DaemonResponse& response) {
  const std::string payload = serializeJson(response.toJson());
  const auto frame = encodeFrame(payload);
  if (frame.empty()) return false;
  return enqueueFrame(fd, frame);
}

bool IpcServer::sendEvent(int fd, const DaemonEvent& event) {
  const std::string payload = serializeJson(event.toJson());
  const auto frame = encodeFrame(payload);
  if (frame.empty()) return false;
  return enqueueFrame(fd, frame);
}

void IpcServer::broadcast(const DaemonEvent& event) {
  const std::string payload = serializeJson(event.toJson());
  const auto frame = encodeFrame(payload);
  if (frame.empty()) return;

  const auto fds = clientFds();
  for (int fd : fds) {
    enqueueFrame(fd, frame);
  }
}

void IpcServer::disconnectClient(int fd) {
  auto it = clients_.find(fd);
  if (it == clients_.end()) return;
  close(it->second.fd);
  clients_.erase(it);
  if (on_disconnect_) {
    on_disconnect_(fd);
  }
}

bool IpcServer::enqueueFrame(int fd, const std::vector<uint8_t>& frame) {
  auto it = clients_.find(fd);
  if (it == clients_.end()) return false;

  ClientState& client = it->second;
  const std::size_t pending = client.out_buffer.size() - client.out_offset;
  if (pending + frame.size() > kMaxOutboundBytes) {
    disconnectClient(fd);
    return false;
  }

  if (client.out_offset > 0 && client.out_offset == client.out_buffer.size()) {
    client.out_buffer.clear();
    client.out_offset = 0;
  } else if (client.out_offset > 65536 &&
             client.out_offset * 2 >= client.out_buffer.size()) {
    client.out_buffer.erase(
        client.out_buffer.begin(),
        client.out_buffer.begin() + static_cast<std::ptrdiff_t>(client.out_offset));
    client.out_offset = 0;
  }

  client.out_buffer.insert(client.out_buffer.end(), frame.begin(), frame.end());
  if (!flushClient(client)) {
    disconnectClient(fd);
    return false;
  }
  return true;
}

bool IpcServer::flushClient(ClientState& client) {
  while (client.out_offset < client.out_buffer.size()) {
    const std::size_t remaining = client.out_buffer.size() - client.out_offset;
    const ssize_t sent =
        send(client.fd, client.out_buffer.data() + client.out_offset, remaining,
             MSG_NOSIGNAL | MSG_DONTWAIT);
    if (sent > 0) {
      client.out_offset += static_cast<std::size_t>(sent);
      continue;
    }
    if (sent < 0 && errno == EINTR) continue;
    if (sent < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
      return true;
    }
    return false;
  }
  client.out_buffer.clear();
  client.out_offset = 0;
  return true;
}

bool IpcServer::readClient(int fd) {
  uint8_t buf[16384];
  while (true) {
    const ssize_t n = recv(fd, buf, sizeof(buf), MSG_DONTWAIT);
    if (n > 0) {
      std::vector<std::string> frames;
      std::string error;
      auto it = clients_.find(fd);
      if (it == clients_.end()) return false;
      if (it->second.decoder.feed(buf, static_cast<std::size_t>(n), frames,
                                  error) != FrameDecoder::Status::kOk) {
        if (on_protocol_error_) {
          on_protocol_error_(fd, error);
        }
        return false;
      }
      for (const auto& payload : frames) {
        dispatchPayload(fd, payload);
        if (clients_.find(fd) == clients_.end()) {
          // Disconnected inside command handler.
          return false;
        }
      }
      continue;
    }
    if (n == 0) {
      return false;  // orderly peer shutdown
    }
    if (errno == EINTR) continue;
    if (errno == EAGAIN || errno == EWOULDBLOCK) return true;
    return false;
  }
}

void IpcServer::dispatchPayload(int fd, const std::string& payload) {
  JsonValue doc;
  std::string error;
  if (!parseJson(payload, doc, error) || !doc.isObject()) {
    if (on_protocol_error_) {
      on_protocol_error_(fd, error.empty() ? "JSON payload is not an object" : error);
    }
    disconnectClient(fd);
    return;
  }

  DaemonCommand cmd;
  if (!DaemonCommand::fromJson(doc, cmd, error)) {
    const auto* id_v = doc.find("id");
    if (id_v && id_v->isInt() && id_v->asInt() >= 1) {
      sendResponse(fd, DaemonResponse::makeError(id_v->asInt(),
                                                 error_codes::kInvalidRequest,
                                                 error));
    } else {
      if (on_protocol_error_) {
        on_protocol_error_(fd, error);
      }
      disconnectClient(fd);
    }
    return;
  }

  if (on_command_) {
    on_command_(fd, cmd);
  } else {
    sendResponse(fd, DaemonResponse::makeError(
                         cmd.id, error_codes::kUnsupportedCommand,
                         "No command handler registered"));
  }
}

}  // namespace switch_launcher::daemon
