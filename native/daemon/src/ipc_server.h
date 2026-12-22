#pragma once

#include "protocol.h"

#include <cstddef>
#include <cstdint>
#include <functional>
#include <string>
#include <unordered_map>
#include <vector>

namespace switch_launcher::daemon {

/// Resolves the default daemon Unix socket path from
/// SWITCH_LAUNCHER_DAEMON_SOCK or $XDG_RUNTIME_DIR/switch-launcher/daemon.sock.
std::string defaultDaemonSocketPath();

/// Multi-client non-blocking AF_UNIX stream socket server designed to plug
/// directly into an epoll event loop.
class IpcServer {
 public:
  using CommandHandler =
      std::function<void(int client_fd, const DaemonCommand& cmd)>;
  using DisconnectHandler = std::function<void(int client_fd)>;
  using ProtocolErrorHandler =
      std::function<void(int client_fd, const std::string& reason)>;

  static constexpr std::size_t kMaxOutboundBytes = 4u * 1024u * 1024u;

  IpcServer() = default;
  ~IpcServer();

  IpcServer(const IpcServer&) = delete;
  IpcServer& operator=(const IpcServer&) = delete;

  void setCommandHandler(CommandHandler handler) {
    on_command_ = std::move(handler);
  }
  void setDisconnectHandler(DisconnectHandler handler) {
    on_disconnect_ = std::move(handler);
  }
  void setProtocolErrorHandler(ProtocolErrorHandler handler) {
    on_protocol_error_ = std::move(handler);
  }

  /// Creates the parent directory (0700 if missing), binds the Unix domain
  /// socket with mode 0600, and begins listening.
  bool start(const std::string& socket_path, std::string& error);

  /// Closes all client connections and the listening socket, and removes the
  /// bound socket file.
  void stop();

  bool isRunning() const { return listen_fd_ >= 0; }
  int listenFd() const { return listen_fd_; }
  const std::string& socketPath() const { return socket_path_; }

  std::vector<int> clientFds() const;
  std::size_t clientCount() const { return clients_.size(); }

  /// Accepts all pending non-blocking client connections and returns their fds.
  std::vector<int> acceptPending();

  /// Handles epoll events (EPOLLIN/EPOLLOUT/EPOLLERR/EPOLLHUP) for a client fd.
  /// Returns false if the client has been disconnected and closed (caller
  /// should remove it from epoll).
  bool handleClientEvent(int fd, uint32_t epoll_events);

  /// Returns true when buffered outbound bytes are waiting to be flushed.
  bool wantsWrite(int fd) const;

  /// Enqueues a response frame to a single client and attempts immediate flush.
  bool sendResponse(int fd, const DaemonResponse& response);

  /// Enqueues an event frame to a single client and attempts immediate flush.
  bool sendEvent(int fd, const DaemonEvent& event);

  /// Broadcasts an event frame to all currently connected clients.
  void broadcast(const DaemonEvent& event);

  /// Closes and removes a client without affecting any active session or other
  /// connected clients.
  void disconnectClient(int fd);

 private:
  struct ClientState {
    int fd = -1;
    FrameDecoder decoder;
    std::vector<uint8_t> out_buffer;
    std::size_t out_offset = 0;
  };

  bool enqueueFrame(int fd, const std::vector<uint8_t>& frame);
  bool flushClient(ClientState& client);
  bool readClient(int fd);
  void dispatchPayload(int fd, const std::string& payload);

  int listen_fd_ = -1;
  std::string socket_path_;
  bool owns_socket_file_ = false;
  std::unordered_map<int, ClientState> clients_;

  CommandHandler on_command_;
  DisconnectHandler on_disconnect_;
  ProtocolErrorHandler on_protocol_error_;
};

}  // namespace switch_launcher::daemon
