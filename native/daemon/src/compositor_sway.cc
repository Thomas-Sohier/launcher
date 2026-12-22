#include "compositor_sway.h"

#include <fcntl.h>
#include <poll.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#include <cctype>
#include <cerrno>
#include <cstdlib>
#include <cstring>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace switch_launcher::daemon {

namespace {

constexpr int kCommandTimeoutMs = 5000;

uint32_t readU32Le(std::span<const uint8_t> bytes, size_t offset) {
  return static_cast<uint32_t>(bytes[offset]) |
         (static_cast<uint32_t>(bytes[offset + 1]) << 8) |
         (static_cast<uint32_t>(bytes[offset + 2]) << 16) |
         (static_cast<uint32_t>(bytes[offset + 3]) << 24);
}

std::string escapeSwayQuoted(std::string_view input) {
  std::string out;
  out.reserve(input.size());
  for (char ch : input) {
    if (ch == '\\' || ch == '"') {
      out.push_back('\\');
    }
    out.push_back(ch);
  }
  return out;
}

// Minimal recursive-descent JSON parser tailored for Sway IPC replies
// (RUN_COMMAND, GET_TREE, window events) with zero external dependencies.
class MiniJsonParser {
 public:
  explicit MiniJsonParser(std::string_view input) : input_(input) {}

  void skipWs() {
    while (pos_ < input_.size() &&
           std::isspace(static_cast<unsigned char>(input_[pos_]))) {
      ++pos_;
    }
  }

  bool eof() const noexcept { return pos_ >= input_.size(); }
  char peek() const noexcept { return eof() ? '\0' : input_[pos_]; }
  char consume() noexcept { return eof() ? '\0' : input_[pos_++]; }

  bool match(char expected) {
    skipWs();
    if (peek() == expected) {
      ++pos_;
      return true;
    }
    return false;
  }

  std::optional<std::string> parseString() {
    skipWs();
    if (peek() != '"') {
      return std::nullopt;
    }
    ++pos_;
    std::string out;
    while (!eof()) {
      const char ch = consume();
      if (ch == '"') {
        return out;
      }
      if (ch == '\\') {
        if (eof()) {
          return std::nullopt;
        }
        const char esc = consume();
        switch (esc) {
          case '"':
          case '\\':
          case '/':
            out.push_back(esc);
            break;
          case 'b':
            out.push_back('\b');
            break;
          case 'f':
            out.push_back('\f');
            break;
          case 'n':
            out.push_back('\n');
            break;
          case 'r':
            out.push_back('\r');
            break;
          case 't':
            out.push_back('\t');
            break;
          case 'u': {
            if (pos_ + 4 > input_.size()) {
              return std::nullopt;
            }
            uint32_t cp = 0;
            for (int i = 0; i < 4; ++i) {
              const char h = input_[pos_++];
              cp <<= 4;
              if (h >= '0' && h <= '9') {
                cp |= static_cast<uint32_t>(h - '0');
              } else if (h >= 'a' && h <= 'f') {
                cp |= static_cast<uint32_t>(10 + (h - 'a'));
              } else if (h >= 'A' && h <= 'F') {
                cp |= static_cast<uint32_t>(10 + (h - 'A'));
              } else {
                return std::nullopt;
              }
            }
            if (cp < 0x80u) {
              out.push_back(static_cast<char>(cp));
            } else if (cp < 0x800u) {
              out.push_back(static_cast<char>(0xC0u | (cp >> 6)));
              out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
            } else {
              out.push_back(static_cast<char>(0xE0u | (cp >> 12)));
              out.push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
              out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
            }
            break;
          }
          default:
            return std::nullopt;
        }
      } else {
        out.push_back(ch);
      }
    }
    return std::nullopt;
  }

  std::optional<int64_t> parseInt() {
    skipWs();
    if (eof()) {
      return std::nullopt;
    }
    const size_t start = pos_;
    bool negative = false;
    if (peek() == '-') {
      negative = true;
      ++pos_;
    }
    if (eof() || !std::isdigit(static_cast<unsigned char>(peek()))) {
      pos_ = start;
      return std::nullopt;
    }
    uint64_t value = 0;
    while (!eof() && std::isdigit(static_cast<unsigned char>(peek()))) {
      value = value * 10 + static_cast<uint64_t>(consume() - '0');
    }
    if (!eof() && (peek() == '.' || peek() == 'e' || peek() == 'E')) {
      pos_ = start;
      return std::nullopt;
    }
    return negative ? -static_cast<int64_t>(value) : static_cast<int64_t>(value);
  }

  std::optional<bool> parseBool() {
    skipWs();
    if (input_.substr(pos_, 4) == "true") {
      pos_ += 4;
      return true;
    }
    if (input_.substr(pos_, 5) == "false") {
      pos_ += 5;
      return false;
    }
    return std::nullopt;
  }

  bool skipValue() {
    skipWs();
    if (eof()) {
      return false;
    }
    const char ch = peek();
    if (ch == '"') {
      return parseString().has_value();
    }
    if (ch == '{') {
      ++pos_;
      skipWs();
      if (peek() == '}') {
        ++pos_;
        return true;
      }
      while (!eof()) {
        if (!parseString().has_value() || !match(':') || !skipValue()) {
          return false;
        }
        skipWs();
        if (peek() == ',') {
          ++pos_;
          continue;
        }
        if (peek() == '}') {
          ++pos_;
          return true;
        }
        return false;
      }
      return false;
    }
    if (ch == '[') {
      ++pos_;
      skipWs();
      if (peek() == ']') {
        ++pos_;
        return true;
      }
      while (!eof()) {
        if (!skipValue()) {
          return false;
        }
        skipWs();
        if (peek() == ',') {
          ++pos_;
          continue;
        }
        if (peek() == ']') {
          ++pos_;
          return true;
        }
        return false;
      }
      return false;
    }
    if (input_.substr(pos_, 4) == "true") {
      pos_ += 4;
      return true;
    }
    if (input_.substr(pos_, 5) == "false") {
      pos_ += 5;
      return true;
    }
    if (input_.substr(pos_, 4) == "null") {
      pos_ += 4;
      return true;
    }
    // Number
    const size_t start = pos_;
    if (peek() == '-') {
      ++pos_;
    }
    while (!eof() && std::isdigit(static_cast<unsigned char>(peek()))) {
      ++pos_;
    }
    if (!eof() && peek() == '.') {
      ++pos_;
      while (!eof() && std::isdigit(static_cast<unsigned char>(peek()))) {
        ++pos_;
      }
    }
    if (!eof() && (peek() == 'e' || peek() == 'E')) {
      ++pos_;
      if (!eof() && (peek() == '+' || peek() == '-')) {
        ++pos_;
      }
      while (!eof() && std::isdigit(static_cast<unsigned char>(peek()))) {
        ++pos_;
      }
    }
    return pos_ > start;
  }

  // Parses a Sway container object and optionally searches child nodes.
  bool parseContainer(CompositorWindow& out,
                      const std::unordered_set<int>* search_pids,
                      std::optional<CompositorWindow>* found) {
    if (!match('{')) {
      return false;
    }
    skipWs();
    if (peek() == '}') {
      ++pos_;
      return true;
    }
    CompositorWindow local;
    while (!eof()) {
      auto key = parseString();
      if (!key.has_value() || !match(':')) {
        return false;
      }
      if (*key == "id") {
        if (auto id = parseInt(); id.has_value()) {
          local.id = *id;
        } else if (!skipValue()) {
          return false;
        }
      } else if (*key == "pid") {
        if (auto pid = parseInt(); pid.has_value()) {
          local.pid = static_cast<int>(*pid);
        } else if (!skipValue()) {
          return false;
        }
      } else if (*key == "app_id") {
        if (auto app_id = parseString(); app_id.has_value()) {
          local.app_id = std::move(*app_id);
        } else if (!skipValue()) {
          return false;
        }
      } else if (*key == "window_properties") {
        skipWs();
        if (peek() == '{') {
          if (!parseWindowProperties(local.wm_class)) {
            return false;
          }
        } else if (!skipValue()) {
          return false;
        }
      } else if (search_pids != nullptr && found != nullptr &&
                 (*key == "nodes" || *key == "floating_nodes")) {
        skipWs();
        if (peek() == '[') {
          ++pos_;
          skipWs();
          if (peek() == ']') {
            ++pos_;
          } else {
            while (!eof()) {
              CompositorWindow child;
              if (!parseContainer(child, search_pids, found)) {
                return false;
              }
              skipWs();
              if (peek() == ',') {
                ++pos_;
                continue;
              }
              if (peek() == ']') {
                ++pos_;
                break;
              }
              return false;
            }
          }
        } else if (!skipValue()) {
          return false;
        }
      } else {
        if (!skipValue()) {
          return false;
        }
      }
      skipWs();
      if (peek() == ',') {
        ++pos_;
        continue;
      }
      if (peek() == '}') {
        ++pos_;
        break;
      }
      return false;
    }

    if (search_pids != nullptr && found != nullptr && !found->has_value() &&
        local.pid.has_value() && search_pids->contains(*local.pid)) {
      *found = local;
    }
    out = std::move(local);
    return true;
  }

 private:
  bool parseWindowProperties(std::string& wm_class) {
    if (!match('{')) {
      return false;
    }
    skipWs();
    if (peek() == '}') {
      ++pos_;
      return true;
    }
    while (!eof()) {
      auto key = parseString();
      if (!key.has_value() || !match(':')) {
        return false;
      }
      if (*key == "class") {
        if (auto cls = parseString(); cls.has_value()) {
          wm_class = std::move(*cls);
        } else if (!skipValue()) {
          return false;
        }
      } else if (!skipValue()) {
        return false;
      }
      skipWs();
      if (peek() == ',') {
        ++pos_;
        continue;
      }
      if (peek() == '}') {
        ++pos_;
        return true;
      }
      return false;
    }
    return false;
  }

  std::string_view input_;
  size_t pos_ = 0;
};

bool parseCommandReplySuccess(std::string_view json) {
  MiniJsonParser p(json);
  if (!p.match('[')) {
    return false;
  }
  p.skipWs();
  if (p.peek() == ']') {
    return false;
  }
  bool all_ok = true;
  while (!p.eof()) {
    if (!p.match('{')) {
      return false;
    }
    bool saw_success = false;
    bool ok = false;
    p.skipWs();
    if (p.peek() != '}') {
      while (!p.eof()) {
        auto key = p.parseString();
        if (!key.has_value() || !p.match(':')) {
          return false;
        }
        if (*key == "success") {
          auto b = p.parseBool();
          if (!b.has_value()) {
            return false;
          }
          saw_success = true;
          ok = *b;
        } else if (!p.skipValue()) {
          return false;
        }
        p.skipWs();
        if (p.peek() == ',') {
          p.consume();
          continue;
        }
        if (p.peek() == '}') {
          p.consume();
          break;
        }
        return false;
      }
    } else {
      p.consume();
    }
    if (!saw_success || !ok) {
      all_ok = false;
    }
    p.skipWs();
    if (p.peek() == ',') {
      p.consume();
      continue;
    }
    if (p.peek() == ']') {
      p.consume();
      return all_ok;
    }
    return false;
  }
  return false;
}

bool parseSubscribeReplySuccess(std::string_view json) {
  MiniJsonParser p(json);
  if (!p.match('{')) {
    return false;
  }
  p.skipWs();
  if (p.peek() == '}') {
    return false;
  }
  while (!p.eof()) {
    auto key = p.parseString();
    if (!key.has_value() || !p.match(':')) {
      return false;
    }
    if (*key == "success") {
      auto b = p.parseBool();
      return b.has_value() && *b;
    }
    if (!p.skipValue()) {
      return false;
    }
    p.skipWs();
    if (p.peek() == ',') {
      p.consume();
      continue;
    }
    if (p.peek() == '}') {
      return false;
    }
  }
  return false;
}

std::optional<CompositorWindow> findWindowInTreeJson(
    std::string_view json,
    const std::unordered_set<int>& pids) {
  MiniJsonParser p(json);
  CompositorWindow unused;
  std::optional<CompositorWindow> found;
  if (!p.parseContainer(unused, &pids, &found)) {
    return std::nullopt;
  }
  return found;
}

std::optional<CompositorWindowEvent> parseWindowEventJson(
    std::string_view json) {
  MiniJsonParser p(json);
  if (!p.match('{')) {
    return std::nullopt;
  }
  p.skipWs();
  if (p.peek() == '}') {
    return std::nullopt;
  }
  std::string change;
  std::optional<CompositorWindow> container;
  while (!p.eof()) {
    auto key = p.parseString();
    if (!key.has_value() || !p.match(':')) {
      return std::nullopt;
    }
    if (*key == "change") {
      if (auto c = p.parseString(); c.has_value()) {
        change = std::move(*c);
      } else if (!p.skipValue()) {
        return std::nullopt;
      }
    } else if (*key == "container") {
      CompositorWindow win;
      if (p.parseContainer(win, nullptr, nullptr)) {
        container = std::move(win);
      } else {
        return std::nullopt;
      }
    } else if (!p.skipValue()) {
      return std::nullopt;
    }
    p.skipWs();
    if (p.peek() == ',') {
      p.consume();
      continue;
    }
    if (p.peek() == '}') {
      p.consume();
      break;
    }
    return std::nullopt;
  }
  if (!container.has_value() || container->id == 0) {
    return std::nullopt;
  }
  WindowChange wc;
  if (change == "new") {
    wc = WindowChange::kOpened;
  } else if (change == "close") {
    wc = WindowChange::kClosed;
  } else if (change == "focus") {
    wc = WindowChange::kFocused;
  } else {
    return std::nullopt;
  }
  return CompositorWindowEvent{.change = wc, .window = std::move(*container)};
}

bool readExactWithTimeout(int fd, uint8_t* dst, size_t count, int timeout_ms) {
  size_t done = 0;
  while (done < count) {
    pollfd pfd{};
    pfd.fd = fd;
    pfd.events = POLLIN;
    const int pr = ::poll(&pfd, 1, timeout_ms);
    if (pr <= 0) {
      if (pr < 0 && errno == EINTR) {
        continue;
      }
      return false;
    }
    const ssize_t n = ::recv(fd, dst + done, count - done, 0);
    if (n <= 0) {
      if (n < 0 && errno == EINTR) {
        continue;
      }
      return false;
    }
    done += static_cast<size_t>(n);
  }
  return true;
}

}  // namespace

std::vector<uint8_t> encodeSwayIpcFrame(uint32_t type,
                                        std::string_view payload) {
  const size_t total = kSwayIpcHeaderSize + payload.size();
  std::vector<uint8_t> out(total);
  std::memcpy(out.data(), kSwayIpcMagic.data(), kSwayIpcMagic.size());
  const uint32_t len = static_cast<uint32_t>(payload.size());
  out[6] = static_cast<uint8_t>(len & 0xFFu);
  out[7] = static_cast<uint8_t>((len >> 8) & 0xFFu);
  out[8] = static_cast<uint8_t>((len >> 16) & 0xFFu);
  out[9] = static_cast<uint8_t>((len >> 24) & 0xFFu);
  out[10] = static_cast<uint8_t>(type & 0xFFu);
  out[11] = static_cast<uint8_t>((type >> 8) & 0xFFu);
  out[12] = static_cast<uint8_t>((type >> 16) & 0xFFu);
  out[13] = static_cast<uint8_t>((type >> 24) & 0xFFu);
  if (!payload.empty()) {
    std::memcpy(out.data() + kSwayIpcHeaderSize, payload.data(),
                payload.size());
  }
  return out;
}

std::optional<SwayIpcFrame> decodeSwayIpcFrame(std::span<const uint8_t> buffer,
                                               size_t& consumed,
                                               SwayDecodeStatus* status) {
  consumed = 0;
  if (buffer.size() < kSwayIpcHeaderSize) {
    if (status != nullptr) {
      *status = SwayDecodeStatus::kIncomplete;
    }
    return std::nullopt;
  }
  if (std::memcmp(buffer.data(), kSwayIpcMagic.data(), kSwayIpcMagic.size()) !=
      0) {
    if (status != nullptr) {
      *status = SwayDecodeStatus::kInvalidMagic;
    }
    return std::nullopt;
  }
  const uint32_t length = readU32Le(buffer, 6);
  if (length > kSwayMaxPayloadSize) {
    if (status != nullptr) {
      *status = SwayDecodeStatus::kPayloadTooLarge;
    }
    return std::nullopt;
  }
  const size_t total = kSwayIpcHeaderSize + static_cast<size_t>(length);
  if (buffer.size() < total) {
    if (status != nullptr) {
      *status = SwayDecodeStatus::kIncomplete;
    }
    return std::nullopt;
  }
  const uint32_t type = readU32Le(buffer, 10);
  SwayIpcFrame frame;
  frame.type = type;
  frame.payload.assign(reinterpret_cast<const char*>(buffer.data() +
                                                     kSwayIpcHeaderSize),
                       length);
  consumed = total;
  if (status != nullptr) {
    *status = SwayDecodeStatus::kOk;
  }
  return frame;
}

SwayCompositorBackend::SwayCompositorBackend(SwayLayoutConfig config)
    : config_(std::move(config)) {}

SwayCompositorBackend::~SwayCompositorBackend() {
  close();
}

std::string SwayCompositorBackend::resolveSocketPath() const {
  if (!config_.socket_path.empty()) {
    return config_.socket_path;
  }
  const char* env = std::getenv("SWAYSOCK");
  return env != nullptr ? std::string(env) : std::string();
}

int SwayCompositorBackend::connectUnixSocket(const std::string& path,
                                             bool non_blocking) {
  if (path.empty() || path.size() >= sizeof(sockaddr_un::sun_path)) {
    return -1;
  }
  const int fd =
      ::socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
  if (fd < 0) {
    return -1;
  }
  sockaddr_un addr{};
  addr.sun_family = AF_UNIX;
  std::memcpy(addr.sun_path, path.c_str(), path.size() + 1);
  if (::connect(fd, reinterpret_cast<const sockaddr*>(&addr), sizeof(addr)) !=
      0) {
    ::close(fd);
    return -1;
  }
  if (non_blocking) {
    const int flags = ::fcntl(fd, F_GETFL, 0);
    if (flags >= 0) {
      ::fcntl(fd, F_SETFL, flags | O_NONBLOCK);
    }
  }
  return fd;
}

bool SwayCompositorBackend::sendAll(int fd, std::span<const uint8_t> data) {
  size_t sent = 0;
  while (sent < data.size()) {
    const ssize_t n =
        ::send(fd, data.data() + sent, data.size() - sent, MSG_NOSIGNAL);
    if (n <= 0) {
      if (n < 0 && errno == EINTR) {
        continue;
      }
      return false;
    }
    sent += static_cast<size_t>(n);
  }
  return true;
}

std::optional<SwayIpcFrame> SwayCompositorBackend::sendCommandRequest(
    uint32_t type,
    std::string_view payload) {
  if (cmd_fd_ < 0) {
    return std::nullopt;
  }
  const auto frame = encodeSwayIpcFrame(type, payload);
  if (!sendAll(cmd_fd_, frame)) {
    ::close(cmd_fd_);
    cmd_fd_ = -1;
    return std::nullopt;
  }
  uint8_t header[kSwayIpcHeaderSize];
  if (!readExactWithTimeout(cmd_fd_, header, sizeof(header),
                            kCommandTimeoutMs)) {
    ::close(cmd_fd_);
    cmd_fd_ = -1;
    return std::nullopt;
  }
  if (std::memcmp(header, kSwayIpcMagic.data(), kSwayIpcMagic.size()) != 0) {
    ::close(cmd_fd_);
    cmd_fd_ = -1;
    return std::nullopt;
  }
  const uint32_t length = readU32Le(header, 6);
  const uint32_t reply_type = readU32Le(header, 10);
  if (length > kSwayMaxPayloadSize) {
    ::close(cmd_fd_);
    cmd_fd_ = -1;
    return std::nullopt;
  }
  std::string body(length, '\0');
  if (length > 0 &&
      !readExactWithTimeout(cmd_fd_, reinterpret_cast<uint8_t*>(body.data()),
                            length, kCommandTimeoutMs)) {
    ::close(cmd_fd_);
    cmd_fd_ = -1;
    return std::nullopt;
  }
  return SwayIpcFrame{.type = reply_type, .payload = std::move(body)};
}

bool SwayCompositorBackend::connect() {
  if (cmd_fd_ >= 0 && event_fd_ >= 0) {
    return true;
  }
  close();

  const std::string path = resolveSocketPath();
  if (path.empty()) {
    return false;
  }

  cmd_fd_ = connectUnixSocket(path, /*non_blocking=*/false);
  if (cmd_fd_ < 0) {
    return false;
  }

  // Subscribe on a dedicated blocking socket first to confirm ack, then switch
  // to non-blocking for epoll integration.
  event_fd_ = connectUnixSocket(path, /*non_blocking=*/false);
  if (event_fd_ < 0) {
    close();
    return false;
  }
  const auto sub_frame =
      encodeSwayIpcFrame(SwayMsgType::kSubscribe, R"(["window"])");
  if (!sendAll(event_fd_, sub_frame)) {
    close();
    return false;
  }
  uint8_t header[kSwayIpcHeaderSize];
  if (!readExactWithTimeout(event_fd_, header, sizeof(header),
                            kCommandTimeoutMs) ||
      std::memcmp(header, kSwayIpcMagic.data(), kSwayIpcMagic.size()) != 0) {
    close();
    return false;
  }
  const uint32_t length = readU32Le(header, 6);
  if (length > kSwayMaxPayloadSize) {
    close();
    return false;
  }
  std::string ack(length, '\0');
  if (length > 0 &&
      !readExactWithTimeout(event_fd_, reinterpret_cast<uint8_t*>(ack.data()),
                            length, kCommandTimeoutMs)) {
    close();
    return false;
  }
  if (!parseSubscribeReplySuccess(ack)) {
    close();
    return false;
  }
  const int flags = ::fcntl(event_fd_, F_GETFL, 0);
  if (flags >= 0) {
    ::fcntl(event_fd_, F_SETFL, flags | O_NONBLOCK);
  }
  return true;
}

void SwayCompositorBackend::closeEventSocket() {
  if (event_fd_ >= 0) {
    ::close(event_fd_);
    event_fd_ = -1;
  }
  event_buffer_.clear();
}

void SwayCompositorBackend::close() {
  if (cmd_fd_ >= 0) {
    ::close(cmd_fd_);
    cmd_fd_ = -1;
  }
  closeEventSocket();
}

bool SwayCompositorBackend::runCommand(std::string_view command) {
  auto reply = sendCommandRequest(SwayMsgType::kRunCommand, command);
  if (!reply.has_value()) {
    return false;
  }
  return parseCommandReplySuccess(reply->payload);
}

std::optional<CompositorWindow> SwayCompositorBackend::findWindow(
    const std::unordered_set<int>& pids) {
  if (pids.empty()) {
    return std::nullopt;
  }
  auto reply = sendCommandRequest(SwayMsgType::kGetTree, "");
  if (!reply.has_value()) {
    return std::nullopt;
  }
  return findWindowInTreeJson(reply->payload, pids);
}

bool SwayCompositorBackend::presentApplication(int64_t window_id,
                                               bool fullscreen) {
  const std::string ws = std::to_string(config_.app_workspace);
  const std::string id = std::to_string(window_id);
  std::string cmd = "[con_id=" + id + "] move to workspace number " + ws;
  if (fullscreen) {
    cmd += "; [con_id=" + id + "] fullscreen enable";
  }
  cmd += "; workspace number " + ws + "; [con_id=" + id + "] focus";
  return runCommand(cmd);
}

bool SwayCompositorBackend::adoptApplicationWindow(int64_t window_id) {
  const std::string cmd = "[con_id=" + std::to_string(window_id) +
                          "] move to workspace number " +
                          std::to_string(config_.app_workspace);
  return runCommand(cmd);
}

bool SwayCompositorBackend::showApplication(std::optional<int64_t> window_id) {
  std::string cmd = "workspace number " + std::to_string(config_.app_workspace);
  if (window_id.has_value()) {
    cmd += "; [con_id=" + std::to_string(*window_id) + "] focus";
  }
  return runCommand(cmd);
}

bool SwayCompositorBackend::showLauncher() {
  const std::string escaped = escapeSwayQuoted(config_.launcher_app_id);
  const std::string cmd = "workspace number " +
                          std::to_string(config_.launcher_workspace) +
                          "; [app_id=\"" + escaped + "\"] focus";
  return runCommand(cmd);
}

bool SwayCompositorBackend::wakeDisplay() {
  if (runCommand("output * dpms on")) {
    return true;
  }
  return runCommand("output * power on");
}

std::vector<int> SwayCompositorBackend::pollFds() const {
  if (event_fd_ < 0) {
    return {};
  }
  return {event_fd_};
}

void SwayCompositorBackend::dispatchEvents(
    const WindowEventCallback& on_event) {
  if (event_fd_ < 0) {
    return;
  }

  uint8_t chunk[4096];
  while (true) {
    const ssize_t n = ::recv(event_fd_, chunk, sizeof(chunk), 0);
    if (n > 0) {
      event_buffer_.insert(event_buffer_.end(), chunk, chunk + n);
      continue;
    }
    if (n == 0) {
      closeEventSocket();
      return;
    }
    if (errno == EAGAIN || errno == EWOULDBLOCK) {
      break;
    }
    if (errno == EINTR) {
      continue;
    }
    closeEventSocket();
    return;
  }

  size_t offset = 0;
  while (offset < event_buffer_.size()) {
    size_t consumed = 0;
    SwayDecodeStatus status = SwayDecodeStatus::kOk;
    auto frame = decodeSwayIpcFrame(
        std::span<const uint8_t>(event_buffer_.data() + offset,
                                 event_buffer_.size() - offset),
        consumed, &status);
    if (!frame.has_value()) {
      if (status == SwayDecodeStatus::kIncomplete) {
        break;
      }
      // Corrupted stream: drop event socket cleanly.
      closeEventSocket();
      return;
    }
    offset += consumed;
    if (frame->isEvent() && frame->eventType() == kSwayWindowEventType &&
        on_event) {
      if (auto ev = parseWindowEventJson(frame->payload); ev.has_value()) {
        on_event(*ev);
      }
    }
  }

  if (offset > 0) {
    event_buffer_.erase(event_buffer_.begin(),
                        event_buffer_.begin() + static_cast<ptrdiff_t>(offset));
  }
}

}  // namespace switch_launcher::daemon
