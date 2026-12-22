#pragma once

#include <cstddef>
#include <cstdint>
#include <optional>
#include <span>
#include <string>
#include <string_view>
#include <unordered_set>
#include <vector>

#include "compositor_backend.h"

namespace switch_launcher::daemon {

inline constexpr std::string_view kSwayIpcMagic = "i3-ipc";
inline constexpr size_t kSwayIpcHeaderSize = 14;
inline constexpr uint32_t kSwayEventBit = 0x80000000u;
inline constexpr uint32_t kSwayWindowEventType = 3u;
inline constexpr uint32_t kSwayMaxPayloadSize = 16u * 1024u * 1024u;

namespace SwayMsgType {
inline constexpr uint32_t kRunCommand = 0u;
inline constexpr uint32_t kGetWorkspaces = 1u;
inline constexpr uint32_t kSubscribe = 2u;
inline constexpr uint32_t kGetOutputs = 3u;
inline constexpr uint32_t kGetTree = 4u;
}  // namespace SwayMsgType

struct SwayIpcFrame {
  uint32_t type = 0;
  std::string payload;

  bool isEvent() const noexcept { return (type & kSwayEventBit) != 0; }
  uint32_t eventType() const noexcept { return type & ~kSwayEventBit; }

  bool operator==(const SwayIpcFrame&) const = default;
};

enum class SwayDecodeStatus {
  kOk,
  kIncomplete,
  kInvalidMagic,
  kPayloadTooLarge,
};

// Encodes an i3/Sway IPC binary frame:
// "i3-ipc" (6 bytes) + uint32 LE payload length + uint32 LE type + payload.
std::vector<uint8_t> encodeSwayIpcFrame(uint32_t type,
                                        std::string_view payload);

// Decodes one frame from the front of buffer.
// On success returns the decoded frame and sets consumed to total frame bytes.
// On incomplete/invalid input returns std::nullopt and sets consumed = 0.
std::optional<SwayIpcFrame> decodeSwayIpcFrame(
    std::span<const uint8_t> buffer,
    size_t& consumed,
    SwayDecodeStatus* status = nullptr);

struct SwayLayoutConfig {
  int launcher_workspace = 1;
  int app_workspace = 2;
  std::string launcher_app_id = "fl_launcher";
  // Empty string uses $SWAYSOCK.
  std::string socket_path;
};

// Sway compositor backend using two Unix sockets (command + event subscribe),
// exposing the non-blocking event socket fd for epoll integration.
class SwayCompositorBackend final : public CompositorBackend {
 public:
  explicit SwayCompositorBackend(SwayLayoutConfig config = {});
  ~SwayCompositorBackend() override;

  SwayCompositorBackend(const SwayCompositorBackend&) = delete;
  SwayCompositorBackend& operator=(const SwayCompositorBackend&) = delete;

  bool connect() override;
  void close() override;

  std::optional<CompositorWindow> findWindow(
      const std::unordered_set<int>& pids) override;
  bool presentApplication(int64_t window_id, bool fullscreen) override;
  bool adoptApplicationWindow(int64_t window_id) override;
  bool showApplication(std::optional<int64_t> window_id) override;
  bool showLauncher() override;
  bool wakeDisplay() override;

  std::vector<int> pollFds() const override;
  void dispatchEvents(const WindowEventCallback& on_event) override;

 private:
  static int connectUnixSocket(const std::string& path, bool non_blocking);
  static bool sendAll(int fd, std::span<const uint8_t> data);
  std::optional<SwayIpcFrame> sendCommandRequest(uint32_t type,
                                                 std::string_view payload);
  bool runCommand(std::string_view command);
  std::string resolveSocketPath() const;
  void closeEventSocket();

  SwayLayoutConfig config_;
  int cmd_fd_ = -1;
  int event_fd_ = -1;
  std::vector<uint8_t> event_buffer_;
};

}  // namespace switch_launcher::daemon
