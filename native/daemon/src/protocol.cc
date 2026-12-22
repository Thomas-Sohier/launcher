#include "protocol.h"

#include <charconv>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <limits>
#include <sstream>

namespace switch_launcher::daemon {

namespace {

constexpr int kMaxJsonDepth = 64;

bool isValidUtf8(std::string_view input) {
  std::size_t i = 0;
  const std::size_t n = input.size();
  while (i < n) {
    const auto c = static_cast<unsigned char>(input[i]);
    if (c < 0x80) {
      ++i;
      continue;
    }
    if ((c & 0xE0) == 0xC0) {
      if (i + 1 >= n) return false;
      const auto c1 = static_cast<unsigned char>(input[i + 1]);
      if ((c1 & 0xC0) != 0x80) return false;
      const uint32_t cp = ((c & 0x1Fu) << 6) | (c1 & 0x3Fu);
      if (cp < 0x80) return false;  // overlong
      i += 2;
      continue;
    }
    if ((c & 0xF0) == 0xE0) {
      if (i + 2 >= n) return false;
      const auto c1 = static_cast<unsigned char>(input[i + 1]);
      const auto c2 = static_cast<unsigned char>(input[i + 2]);
      if ((c1 & 0xC0) != 0x80 || (c2 & 0xC0) != 0x80) return false;
      const uint32_t cp =
          ((c & 0x0Fu) << 12) | ((c1 & 0x3Fu) << 6) | (c2 & 0x3Fu);
      if (cp < 0x800) return false;              // overlong
      if (cp >= 0xD800 && cp <= 0xDFFF) return false;  // surrogate
      i += 3;
      continue;
    }
    if ((c & 0xF8) == 0xF0) {
      if (i + 3 >= n) return false;
      const auto c1 = static_cast<unsigned char>(input[i + 1]);
      const auto c2 = static_cast<unsigned char>(input[i + 2]);
      const auto c3 = static_cast<unsigned char>(input[i + 3]);
      if ((c1 & 0xC0) != 0x80 || (c2 & 0xC0) != 0x80 || (c3 & 0xC0) != 0x80) {
        return false;
      }
      const uint32_t cp = ((c & 0x07u) << 18) | ((c1 & 0x3Fu) << 12) |
                          ((c2 & 0x3Fu) << 6) | (c3 & 0x3Fu);
      if (cp < 0x10000 || cp > 0x10FFFF) return false;
      i += 4;
      continue;
    }
    return false;
  }
  return true;
}

void appendUtf8(std::string& out, uint32_t cp) {
  if (cp <= 0x7Fu) {
    out.push_back(static_cast<char>(cp));
  } else if (cp <= 0x7FFu) {
    out.push_back(static_cast<char>(0xC0u | (cp >> 6)));
    out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
  } else if (cp <= 0xFFFFu) {
    out.push_back(static_cast<char>(0xE0u | (cp >> 12)));
    out.push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
    out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
  } else {
    out.push_back(static_cast<char>(0xF0u | (cp >> 18)));
    out.push_back(static_cast<char>(0x80u | ((cp >> 12) & 0x3Fu)));
    out.push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
    out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
  }
}

class JsonParser {
 public:
  explicit JsonParser(std::string_view input) : input_(input) {}

  bool parse(JsonValue& out, std::string& error) {
    if (!isValidUtf8(input_)) {
      error = "Invalid UTF-8 sequence in JSON payload";
      return false;
    }
    skipWhitespace();
    if (!parseValue(out, 0, error)) return false;
    skipWhitespace();
    if (pos_ != input_.size()) {
      error = "Unexpected trailing characters after JSON value";
      return false;
    }
    return true;
  }

 private:
  void skipWhitespace() {
    while (pos_ < input_.size()) {
      const char c = input_[pos_];
      if (c == ' ' || c == '\t' || c == '\r' || c == '\n') {
        ++pos_;
      } else {
        break;
      }
    }
  }

  bool matchLiteral(std::string_view lit) {
    if (input_.substr(pos_, lit.size()) == lit) {
      pos_ += lit.size();
      return true;
    }
    return false;
  }

  bool parseHex4(uint32_t& out) {
    if (pos_ + 4 > input_.size()) return false;
    uint32_t value = 0;
    for (int i = 0; i < 4; ++i) {
      const char c = input_[pos_++];
      value <<= 4;
      if (c >= '0' && c <= '9') {
        value |= static_cast<uint32_t>(c - '0');
      } else if (c >= 'a' && c <= 'f') {
        value |= static_cast<uint32_t>(c - 'a' + 10);
      } else if (c >= 'A' && c <= 'F') {
        value |= static_cast<uint32_t>(c - 'A' + 10);
      } else {
        return false;
      }
    }
    out = value;
    return true;
  }

  bool parseString(std::string& out, std::string& error) {
    if (pos_ >= input_.size() || input_[pos_] != '"') {
      error = "Expected '\"'";
      return false;
    }
    ++pos_;
    out.clear();
    while (pos_ < input_.size()) {
      const unsigned char c = static_cast<unsigned char>(input_[pos_++]);
      if (c == '"') return true;
      if (c < 0x20) {
        error = "Unescaped control character in JSON string";
        return false;
      }
      if (c != '\\') {
        out.push_back(static_cast<char>(c));
        continue;
      }
      if (pos_ >= input_.size()) {
        error = "Unterminated escape sequence in JSON string";
        return false;
      }
      const char esc = input_[pos_++];
      switch (esc) {
        case '"':
          out.push_back('"');
          break;
        case '\\':
          out.push_back('\\');
          break;
        case '/':
          out.push_back('/');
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
          uint32_t cp = 0;
          if (!parseHex4(cp)) {
            error = "Invalid \\u escape sequence";
            return false;
          }
          if (cp >= 0xD800 && cp <= 0xDBFF) {
            if (pos_ + 2 > input_.size() || input_[pos_] != '\\' ||
                input_[pos_ + 1] != 'u') {
              error = "Lone high surrogate in JSON string";
              return false;
            }
            pos_ += 2;
            uint32_t low = 0;
            if (!parseHex4(low) || low < 0xDC00 || low > 0xDFFF) {
              error = "Invalid low surrogate in JSON string";
              return false;
            }
            cp = 0x10000u + (((cp - 0xD800u) << 10) | (low - 0xDC00u));
          } else if (cp >= 0xDC00 && cp <= 0xDFFF) {
            error = "Lone low surrogate in JSON string";
            return false;
          }
          appendUtf8(out, cp);
          break;
        }
        default:
          error = "Invalid escape character in JSON string";
          return false;
      }
    }
    error = "Unterminated JSON string";
    return false;
  }

  bool parseNumber(JsonValue& out, std::string& error) {
    const std::size_t start = pos_;
    if (pos_ < input_.size() && input_[pos_] == '-') ++pos_;
    if (pos_ >= input_.size()) {
      error = "Invalid JSON number";
      return false;
    }
    if (input_[pos_] == '0') {
      ++pos_;
    } else if (input_[pos_] >= '1' && input_[pos_] <= '9') {
      while (pos_ < input_.size() && input_[pos_] >= '0' &&
             input_[pos_] <= '9') {
        ++pos_;
      }
    } else {
      error = "Invalid JSON number";
      return false;
    }

    bool is_float = false;
    if (pos_ < input_.size() && input_[pos_] == '.') {
      is_float = true;
      ++pos_;
      if (pos_ >= input_.size() || input_[pos_] < '0' || input_[pos_] > '9') {
        error = "Invalid fraction in JSON number";
        return false;
      }
      while (pos_ < input_.size() && input_[pos_] >= '0' &&
             input_[pos_] <= '9') {
        ++pos_;
      }
    }
    if (pos_ < input_.size() && (input_[pos_] == 'e' || input_[pos_] == 'E')) {
      is_float = true;
      ++pos_;
      if (pos_ < input_.size() && (input_[pos_] == '+' || input_[pos_] == '-')) {
        ++pos_;
      }
      if (pos_ >= input_.size() || input_[pos_] < '0' || input_[pos_] > '9') {
        error = "Invalid exponent in JSON number";
        return false;
      }
      while (pos_ < input_.size() && input_[pos_] >= '0' &&
             input_[pos_] <= '9') {
        ++pos_;
      }
    }

    const std::string_view token = input_.substr(start, pos_ - start);
    if (!is_float) {
      int64_t int_val = 0;
      const auto* begin = token.data();
      const auto* end = token.data() + token.size();
      auto res = std::from_chars(begin, end, int_val);
      if (res.ec == std::errc{} && res.ptr == end) {
        out = JsonValue(int_val);
        return true;
      }
      // Fall back to double for integers outside int64_t range.
    }

    std::string copy(token);
    char* end_ptr = nullptr;
    const double dbl_val = std::strtod(copy.c_str(), &end_ptr);
    if (end_ptr != copy.c_str() + copy.size() || !std::isfinite(dbl_val)) {
      error = "JSON number out of range";
      return false;
    }
    out = JsonValue(dbl_val);
    return true;
  }

  bool parseArray(JsonValue& out, int depth, std::string& error) {
    ++pos_;  // skip '['
    JsonValue::Array arr;
    skipWhitespace();
    if (pos_ < input_.size() && input_[pos_] == ']') {
      ++pos_;
      out = JsonValue(std::move(arr));
      return true;
    }
    while (true) {
      skipWhitespace();
      JsonValue elem;
      if (!parseValue(elem, depth + 1, error)) return false;
      arr.push_back(std::move(elem));
      skipWhitespace();
      if (pos_ >= input_.size()) {
        error = "Unterminated JSON array";
        return false;
      }
      if (input_[pos_] == ']') {
        ++pos_;
        out = JsonValue(std::move(arr));
        return true;
      }
      if (input_[pos_] != ',') {
        error = "Expected ',' or ']' in JSON array";
        return false;
      }
      ++pos_;
    }
  }

  bool parseObject(JsonValue& out, int depth, std::string& error) {
    ++pos_;  // skip '{'
    JsonValue::Object obj;
    skipWhitespace();
    if (pos_ < input_.size() && input_[pos_] == '}') {
      ++pos_;
      out = JsonValue(std::move(obj));
      return true;
    }
    while (true) {
      skipWhitespace();
      std::string key;
      if (!parseString(key, error)) return false;
      skipWhitespace();
      if (pos_ >= input_.size() || input_[pos_] != ':') {
        error = "Expected ':' in JSON object";
        return false;
      }
      ++pos_;
      skipWhitespace();
      JsonValue val;
      if (!parseValue(val, depth + 1, error)) return false;
      obj[std::move(key)] = std::move(val);
      skipWhitespace();
      if (pos_ >= input_.size()) {
        error = "Unterminated JSON object";
        return false;
      }
      if (input_[pos_] == '}') {
        ++pos_;
        out = JsonValue(std::move(obj));
        return true;
      }
      if (input_[pos_] != ',') {
        error = "Expected ',' or '}' in JSON object";
        return false;
      }
      ++pos_;
    }
  }

  bool parseValue(JsonValue& out, int depth, std::string& error) {
    if (depth > kMaxJsonDepth) {
      error = "JSON nesting depth limit exceeded";
      return false;
    }
    if (pos_ >= input_.size()) {
      error = "Unexpected end of JSON input";
      return false;
    }
    const char c = input_[pos_];
    if (c == '{') return parseObject(out, depth, error);
    if (c == '[') return parseArray(out, depth, error);
    if (c == '"') {
      std::string s;
      if (!parseString(s, error)) return false;
      out = JsonValue(std::move(s));
      return true;
    }
    if (c == 't') {
      if (matchLiteral("true")) {
        out = JsonValue(true);
        return true;
      }
      error = "Invalid token starting with 't'";
      return false;
    }
    if (c == 'f') {
      if (matchLiteral("false")) {
        out = JsonValue(false);
        return true;
      }
      error = "Invalid token starting with 'f'";
      return false;
    }
    if (c == 'n') {
      if (matchLiteral("null")) {
        out = JsonValue(nullptr);
        return true;
      }
      error = "Invalid token starting with 'n'";
      return false;
    }
    if (c == '-' || (c >= '0' && c <= '9')) {
      return parseNumber(out, error);
    }
    error = "Unexpected character in JSON value";
    return false;
  }

  std::string_view input_;
  std::size_t pos_ = 0;
};

void writeEscapedString(std::string& out, std::string_view s) {
  out.push_back('"');
  for (char ch : s) {
    const unsigned char c = static_cast<unsigned char>(ch);
    switch (c) {
      case '"':
        out.append("\\\"");
        break;
      case '\\':
        out.append("\\\\");
        break;
      case '\b':
        out.append("\\b");
        break;
      case '\f':
        out.append("\\f");
        break;
      case '\n':
        out.append("\\n");
        break;
      case '\r':
        out.append("\\r");
        break;
      case '\t':
        out.append("\\t");
        break;
      default:
        if (c < 0x20) {
          char buf[7];
          std::snprintf(buf, sizeof(buf), "\\u%04x", static_cast<unsigned int>(c));
          out.append(buf);
        } else {
          out.push_back(static_cast<char>(c));
        }
        break;
    }
  }
  out.push_back('"');
}

void writeJson(std::string& out, const JsonValue& value) {
  if (value.isNull()) {
    out.append("null");
  } else if (value.isBool()) {
    out.append(value.asBool() ? "true" : "false");
  } else if (value.isInt()) {
    char buf[32];
    auto res = std::to_chars(buf, buf + sizeof(buf), value.asInt());
    out.append(buf, static_cast<std::size_t>(res.ptr - buf));
  } else if (value.isDouble()) {
    const double d = value.asDouble();
    if (!std::isfinite(d)) {
      out.append("null");
    } else {
      char buf[64];
      std::snprintf(buf, sizeof(buf), "%.17g", d);
      out.append(buf);
    }
  } else if (value.isString()) {
    writeEscapedString(out, value.asString());
  } else if (value.isArray()) {
    out.push_back('[');
    const auto& arr = value.asArray();
    for (std::size_t i = 0; i < arr.size(); ++i) {
      if (i > 0) out.push_back(',');
      writeJson(out, arr[i]);
    }
    out.push_back(']');
  } else if (value.isObject()) {
    out.push_back('{');
    const auto& obj = value.asObject();
    bool first = true;
    for (const auto& [k, v] : obj) {
      if (!first) out.push_back(',');
      first = false;
      writeEscapedString(out, k);
      out.push_back(':');
      writeJson(out, v);
    }
    out.push_back('}');
  }
}

}  // namespace

bool parseJson(std::string_view input, JsonValue& out, std::string& error) {
  JsonParser parser(input);
  return parser.parse(out, error);
}

std::string serializeJson(const JsonValue& value) {
  std::string out;
  out.reserve(128);
  writeJson(out, value);
  return out;
}

std::vector<uint8_t> encodeFrame(std::string_view json_payload) {
  if (json_payload.empty() || json_payload.size() > kMaxFrameSize) {
    return {};
  }
  const uint32_t len = static_cast<uint32_t>(json_payload.size());
  std::vector<uint8_t> frame(4 + json_payload.size());
  frame[0] = static_cast<uint8_t>((len >> 24) & 0xFFu);
  frame[1] = static_cast<uint8_t>((len >> 16) & 0xFFu);
  frame[2] = static_cast<uint8_t>((len >> 8) & 0xFFu);
  frame[3] = static_cast<uint8_t>(len & 0xFFu);
  std::memcpy(frame.data() + 4, json_payload.data(), json_payload.size());
  return frame;
}

FrameDecoder::Status FrameDecoder::feed(const uint8_t* data,
                                        std::size_t length,
                                        std::vector<std::string>& out_frames,
                                        std::string& error) {
  if (length > 0 && data != nullptr) {
    buffer_.insert(buffer_.end(), data, data + length);
  }
  std::size_t offset = 0;
  while (buffer_.size() - offset >= 4) {
    const uint32_t frame_len =
        (static_cast<uint32_t>(buffer_[offset]) << 24) |
        (static_cast<uint32_t>(buffer_[offset + 1]) << 16) |
        (static_cast<uint32_t>(buffer_[offset + 2]) << 8) |
        static_cast<uint32_t>(buffer_[offset + 3]);
    if (frame_len == 0 || frame_len > kMaxFrameSize) {
      error = "Invalid frame length: " + std::to_string(frame_len);
      buffer_.clear();
      return Status::kFramingError;
    }
    if (buffer_.size() - offset - 4 < frame_len) {
      break;
    }
    out_frames.emplace_back(
        reinterpret_cast<const char*>(buffer_.data() + offset + 4), frame_len);
    offset += 4 + frame_len;
  }
  if (offset > 0) {
    buffer_.erase(buffer_.begin(),
                  buffer_.begin() + static_cast<std::ptrdiff_t>(offset));
  }
  return Status::kOk;
}

void FrameDecoder::reset() {
  buffer_.clear();
}

// Enum conversions.

std::string_view toString(CommandKind value) {
  switch (value) {
    case CommandKind::kHello: return "hello";
    case CommandKind::kLaunch: return "launch";
    case CommandKind::kCancelPendingLaunch: return "cancelPendingLaunch";
    case CommandKind::kGuide: return "guide";
    case CommandKind::kOpenGuideMenu: return "openGuideMenu";
    case CommandKind::kRetainAtLauncher: return "retainAtLauncher";
    case CommandKind::kReturnToSession: return "returnToSession";
    case CommandKind::kCloseActive: return "closeActive";
    case CommandKind::kOpenQuickMenu: return "openQuickMenu";
    case CommandKind::kCloseQuickMenu: return "closeQuickMenu";
    case CommandKind::kSetVolume: return "setVolume";
    case CommandKind::kSetBrightness: return "setBrightness";
    case CommandKind::kShowOsd: return "showOsd";
    case CommandKind::kUpdateOptions: return "updateOptions";
    case CommandKind::kWakeDisplay: return "wakeDisplay";
    case CommandKind::kPresentLauncher: return "presentLauncher";
    case CommandKind::kUnknown: return "unknown";
  }
  return "unknown";
}

CommandKind parseCommandKind(std::string_view value) {
  if (value == "hello") return CommandKind::kHello;
  if (value == "launch") return CommandKind::kLaunch;
  if (value == "cancelPendingLaunch") return CommandKind::kCancelPendingLaunch;
  if (value == "guide") return CommandKind::kGuide;
  if (value == "openGuideMenu") return CommandKind::kOpenGuideMenu;
  if (value == "retainAtLauncher") return CommandKind::kRetainAtLauncher;
  if (value == "returnToSession") return CommandKind::kReturnToSession;
  if (value == "closeActive") return CommandKind::kCloseActive;
  if (value == "openQuickMenu") return CommandKind::kOpenQuickMenu;
  if (value == "closeQuickMenu") return CommandKind::kCloseQuickMenu;
  if (value == "setVolume") return CommandKind::kSetVolume;
  if (value == "setBrightness") return CommandKind::kSetBrightness;
  if (value == "showOsd") return CommandKind::kShowOsd;
  if (value == "updateOptions") return CommandKind::kUpdateOptions;
  if (value == "wakeDisplay") return CommandKind::kWakeDisplay;
  if (value == "presentLauncher") return CommandKind::kPresentLauncher;
  return CommandKind::kUnknown;
}

std::string_view toString(EventKind value) {
  switch (value) {
    case EventKind::kSnapshot: return "snapshot";
    case EventKind::kSignal: return "signal";
    case EventKind::kError: return "error";
    case EventKind::kNav: return "nav";
    case EventKind::kGuidePressed: return "guidePressed";
    case EventKind::kQuickMenuPressed: return "quickMenuPressed";
    case EventKind::kActivity: return "activity";
    case EventKind::kUnknown: return "unknown";
  }
  return "unknown";
}

EventKind parseEventKind(std::string_view value) {
  if (value == "snapshot") return EventKind::kSnapshot;
  if (value == "signal") return EventKind::kSignal;
  if (value == "error") return EventKind::kError;
  if (value == "nav") return EventKind::kNav;
  if (value == "guidePressed") return EventKind::kGuidePressed;
  if (value == "quickMenuPressed") return EventKind::kQuickMenuPressed;
  if (value == "activity") return EventKind::kActivity;
  return EventKind::kUnknown;
}

std::string_view toString(LaunchProfile value) {
  switch (value) {
    case LaunchProfile::kPausable: return "pausable";
    case LaunchProfile::kRealtime: return "realtime";
    case LaunchProfile::kBackground: return "background";
  }
  return "pausable";
}

std::optional<LaunchProfile> parseLaunchProfile(std::string_view value) {
  if (value == "pausable") return LaunchProfile::kPausable;
  if (value == "realtime") return LaunchProfile::kRealtime;
  if (value == "background") return LaunchProfile::kBackground;
  return std::nullopt;
}

std::string_view toString(GuideAction value) {
  switch (value) {
    case GuideAction::kPauseMenu: return "pauseMenu";
    case GuideAction::kOpenMenu: return "openMenu";
    case GuideAction::kBackground: return "background";
    case GuideAction::kDisconnect: return "disconnect";
    case GuideAction::kClose: return "close";
  }
  return "pauseMenu";
}

std::optional<GuideAction> parseGuideAction(std::string_view value) {
  if (value == "pauseMenu") return GuideAction::kPauseMenu;
  if (value == "openMenu") return GuideAction::kOpenMenu;
  if (value == "background") return GuideAction::kBackground;
  if (value == "disconnect") return GuideAction::kDisconnect;
  if (value == "close") return GuideAction::kClose;
  return std::nullopt;
}

std::string_view toString(LifecycleState value) {
  switch (value) {
    case LifecycleState::kStopped: return "stopped";
    case LifecycleState::kStarting: return "starting";
    case LifecycleState::kRunning: return "running";
    case LifecycleState::kPausing: return "pausing";
    case LifecycleState::kPaused: return "paused";
    case LifecycleState::kResuming: return "resuming";
    case LifecycleState::kStopping: return "stopping";
    case LifecycleState::kFailed: return "failed";
  }
  return "stopped";
}

std::optional<LifecycleState> parseLifecycleState(std::string_view value) {
  if (value == "stopped") return LifecycleState::kStopped;
  if (value == "starting") return LifecycleState::kStarting;
  if (value == "running") return LifecycleState::kRunning;
  if (value == "pausing") return LifecycleState::kPausing;
  if (value == "paused") return LifecycleState::kPaused;
  if (value == "resuming") return LifecycleState::kResuming;
  if (value == "stopping") return LifecycleState::kStopping;
  if (value == "failed") return LifecycleState::kFailed;
  return std::nullopt;
}

std::string_view toString(GuideState value) {
  switch (value) {
    case GuideState::kClosed: return "closed";
    case GuideState::kAcquiring: return "acquiring";
    case GuideState::kOpen: return "open";
    case GuideState::kRetained: return "retained";
    case GuideState::kReturning: return "returning";
    case GuideState::kError: return "error";
  }
  return "closed";
}

std::optional<GuideState> parseGuideState(std::string_view value) {
  if (value == "closed") return GuideState::kClosed;
  if (value == "acquiring") return GuideState::kAcquiring;
  if (value == "open") return GuideState::kOpen;
  if (value == "retained") return GuideState::kRetained;
  if (value == "returning") return GuideState::kReturning;
  if (value == "error") return GuideState::kError;
  return std::nullopt;
}

std::string_view toString(InputIsolationState value) {
  switch (value) {
    case InputIsolationState::kReleased: return "released";
    case InputIsolationState::kAcquiring: return "acquiring";
    case InputIsolationState::kAcquired: return "acquired";
    case InputIsolationState::kReleasing: return "releasing";
    case InputIsolationState::kFailed: return "failed";
  }
  return "released";
}

std::optional<InputIsolationState> parseInputIsolationState(std::string_view value) {
  if (value == "released") return InputIsolationState::kReleased;
  if (value == "acquiring") return InputIsolationState::kAcquiring;
  if (value == "acquired") return InputIsolationState::kAcquired;
  if (value == "releasing") return InputIsolationState::kReleasing;
  if (value == "failed") return InputIsolationState::kFailed;
  return std::nullopt;
}

std::string_view toString(ControllerSignal value) {
  switch (value) {
    case ControllerSignal::kHome: return "home";
    case ControllerSignal::kGuideMenu: return "guideMenu";
    case ControllerSignal::kPausedOverlay: return "pausedOverlay";
    case ControllerSignal::kLaunching: return "launching";
    case ControllerSignal::kError: return "error";
  }
  return "home";
}

std::optional<ControllerSignal> parseControllerSignal(std::string_view value) {
  if (value == "home") return ControllerSignal::kHome;
  if (value == "guideMenu") return ControllerSignal::kGuideMenu;
  if (value == "pausedOverlay") return ControllerSignal::kPausedOverlay;
  if (value == "launching") return ControllerSignal::kLaunching;
  if (value == "error") return ControllerSignal::kError;
  return std::nullopt;
}

std::string_view toString(LifecycleErrorKind value) {
  switch (value) {
    case LifecycleErrorKind::kLaunchFailed: return "launchFailed";
    case LifecycleErrorKind::kNoWindow: return "noWindow";
    case LifecycleErrorKind::kSteamElsewhere: return "steamElsewhere";
    case LifecycleErrorKind::kSteamNotStarted: return "steamNotStarted";
    case LifecycleErrorKind::kAlreadyRunning: return "alreadyRunning";
    case LifecycleErrorKind::kGuideUnavailable: return "guideUnavailable";
    case LifecycleErrorKind::kQuickMenuUnavailable: return "quickMenuUnavailable";
    case LifecycleErrorKind::kQuickMenuStuck: return "quickMenuStuck";
    case LifecycleErrorKind::kRetainFailed: return "retainFailed";
    case LifecycleErrorKind::kReturnFailed: return "returnFailed";
    case LifecycleErrorKind::kPauseFailed: return "pauseFailed";
    case LifecycleErrorKind::kCloseFailed: return "closeFailed";
    case LifecycleErrorKind::kAppStopped: return "appStopped";
    case LifecycleErrorKind::kFollowFailed: return "followFailed";
    case LifecycleErrorKind::kDisplayFailed: return "displayFailed";
    case LifecycleErrorKind::kCleanupFailed: return "cleanupFailed";
    case LifecycleErrorKind::kInputStuck: return "inputStuck";
    case LifecycleErrorKind::kHomeUnavailable: return "homeUnavailable";
    case LifecycleErrorKind::kPausedSessionLost: return "pausedSessionLost";
    case LifecycleErrorKind::kPausedSessionResumed: return "pausedSessionResumed";
  }
  return "launchFailed";
}

std::optional<LifecycleErrorKind> parseLifecycleErrorKind(std::string_view value) {
  if (value == "launchFailed") return LifecycleErrorKind::kLaunchFailed;
  if (value == "noWindow") return LifecycleErrorKind::kNoWindow;
  if (value == "steamElsewhere") return LifecycleErrorKind::kSteamElsewhere;
  if (value == "steamNotStarted") return LifecycleErrorKind::kSteamNotStarted;
  if (value == "alreadyRunning") return LifecycleErrorKind::kAlreadyRunning;
  if (value == "guideUnavailable") return LifecycleErrorKind::kGuideUnavailable;
  if (value == "quickMenuUnavailable") return LifecycleErrorKind::kQuickMenuUnavailable;
  if (value == "quickMenuStuck") return LifecycleErrorKind::kQuickMenuStuck;
  if (value == "retainFailed") return LifecycleErrorKind::kRetainFailed;
  if (value == "returnFailed") return LifecycleErrorKind::kReturnFailed;
  if (value == "pauseFailed") return LifecycleErrorKind::kPauseFailed;
  if (value == "closeFailed") return LifecycleErrorKind::kCloseFailed;
  if (value == "appStopped") return LifecycleErrorKind::kAppStopped;
  if (value == "followFailed") return LifecycleErrorKind::kFollowFailed;
  if (value == "displayFailed") return LifecycleErrorKind::kDisplayFailed;
  if (value == "cleanupFailed") return LifecycleErrorKind::kCleanupFailed;
  if (value == "inputStuck") return LifecycleErrorKind::kInputStuck;
  if (value == "homeUnavailable") return LifecycleErrorKind::kHomeUnavailable;
  if (value == "pausedSessionLost") return LifecycleErrorKind::kPausedSessionLost;
  if (value == "pausedSessionResumed") return LifecycleErrorKind::kPausedSessionResumed;
  return std::nullopt;
}

std::string_view toString(NavKey value) {
  switch (value) {
    case NavKey::kUp: return "up";
    case NavKey::kDown: return "down";
    case NavKey::kLeft: return "left";
    case NavKey::kRight: return "right";
    case NavKey::kA: return "a";
    case NavKey::kB: return "b";
    case NavKey::kX: return "x";
    case NavKey::kY: return "y";
    case NavKey::kL: return "l";
    case NavKey::kR: return "r";
    case NavKey::kPlus: return "plus";
    case NavKey::kMinus: return "minus";
    case NavKey::kQuickMenu: return "quickMenu";
    case NavKey::kVolumeUp: return "volumeUp";
    case NavKey::kVolumeDown: return "volumeDown";
    case NavKey::kPower: return "power";
  }
  return "up";
}

std::optional<NavKey> parseNavKey(std::string_view value) {
  if (value == "up") return NavKey::kUp;
  if (value == "down") return NavKey::kDown;
  if (value == "left") return NavKey::kLeft;
  if (value == "right") return NavKey::kRight;
  if (value == "a") return NavKey::kA;
  if (value == "b") return NavKey::kB;
  if (value == "x") return NavKey::kX;
  if (value == "y") return NavKey::kY;
  if (value == "l") return NavKey::kL;
  if (value == "r") return NavKey::kR;
  if (value == "plus") return NavKey::kPlus;
  if (value == "minus") return NavKey::kMinus;
  if (value == "quickMenu") return NavKey::kQuickMenu;
  if (value == "volumeUp") return NavKey::kVolumeUp;
  if (value == "volumeDown") return NavKey::kVolumeDown;
  if (value == "power") return NavKey::kPower;
  return std::nullopt;
}

std::string_view toString(OsdKind value) {
  switch (value) {
    case OsdKind::kVolume: return "volume";
    case OsdKind::kBrightness: return "brightness";
    case OsdKind::kBattery: return "battery";
    case OsdKind::kToast: return "toast";
    case OsdKind::kInfo: return "info";
    case OsdKind::kError: return "error";
  }
  return "info";
}

std::optional<OsdKind> parseOsdKind(std::string_view value) {
  if (value == "volume") return OsdKind::kVolume;
  if (value == "brightness") return OsdKind::kBrightness;
  if (value == "battery") return OsdKind::kBattery;
  if (value == "toast") return OsdKind::kToast;
  if (value == "info") return OsdKind::kInfo;
  if (value == "error") return OsdKind::kError;
  return std::nullopt;
}

// ApplicationLaunchSpec

JsonValue ApplicationLaunchSpec::toJson() const {
  JsonValue obj = JsonValue::object();
  obj["executable"] = executable;
  JsonValue::Array args_arr;
  args_arr.reserve(arguments.size());
  for (const auto& a : arguments) args_arr.emplace_back(a);
  obj["arguments"] = JsonValue(std::move(args_arr));
  obj["cwd"] = cwd;
  obj["fullscreen"] = fullscreen;
  obj["profile"] = toString(profile);
  obj["guideAction"] = toString(guide_action);
  if (steam_app_id.has_value()) {
    obj["steamAppId"] = *steam_app_id;
  } else {
    obj["steamAppId"] = nullptr;
  }
  JsonValue env_obj = JsonValue::object();
  for (const auto& [k, v] : environment) {
    env_obj[k] = v;
  }
  obj["environment"] = std::move(env_obj);
  obj["processTree"] = process_tree;
  JsonValue::Array wrap_arr;
  wrap_arr.reserve(wrapper.size());
  for (const auto& w : wrapper) wrap_arr.emplace_back(w);
  obj["wrapper"] = JsonValue(std::move(wrap_arr));
  return obj;
}

bool ApplicationLaunchSpec::fromJson(const JsonValue& json,
                                     ApplicationLaunchSpec& out,
                                     std::string& error) {
  if (!json.isObject()) {
    error = "spec must be a JSON object";
    return false;
  }
  const auto* exec = json.find("executable");
  if (!exec || !exec->isString() || exec->asString().empty()) {
    error = "spec.executable must be a non-empty string";
    return false;
  }
  ApplicationLaunchSpec parsed;
  parsed.executable = exec->asString();

  if (const auto* args = json.find("arguments"); args && !args->isNull()) {
    if (!args->isArray()) {
      error = "spec.arguments must be an array";
      return false;
    }
    for (const auto& item : args->asArray()) {
      if (!item.isString()) {
        error = "spec.arguments elements must be strings";
        return false;
      }
      parsed.arguments.push_back(item.asString());
    }
  }

  if (const auto* cwd = json.find("cwd"); cwd && !cwd->isNull()) {
    if (!cwd->isString()) {
      error = "spec.cwd must be a string";
      return false;
    }
    parsed.cwd = cwd->asString();
  }

  if (const auto* fs = json.find("fullscreen"); fs && !fs->isNull()) {
    if (!fs->isBool()) {
      error = "spec.fullscreen must be a bool";
      return false;
    }
    parsed.fullscreen = fs->asBool();
  }

  if (const auto* prof = json.find("profile"); prof && !prof->isNull()) {
    if (!prof->isString()) {
      error = "spec.profile must be a string";
      return false;
    }
    auto p = parseLaunchProfile(prof->asString());
    if (!p.has_value()) {
      error = "Unknown spec.profile: " + prof->asString();
      return false;
    }
    parsed.profile = *p;
  }

  if (const auto* ga = json.find("guideAction"); ga && !ga->isNull()) {
    if (!ga->isString()) {
      error = "spec.guideAction must be a string";
      return false;
    }
    auto g = parseGuideAction(ga->asString());
    if (!g.has_value()) {
      error = "Unknown spec.guideAction: " + ga->asString();
      return false;
    }
    parsed.guide_action = *g;
  }

  if (const auto* sid = json.find("steamAppId"); sid && !sid->isNull()) {
    if (!sid->isInt()) {
      error = "spec.steamAppId must be an int or null";
      return false;
    }
    parsed.steam_app_id = sid->asInt();
  }

  if (const auto* env = json.find("environment"); env && !env->isNull()) {
    if (!env->isObject()) {
      error = "spec.environment must be an object";
      return false;
    }
    for (const auto& [k, v] : env->asObject()) {
      if (!v.isString()) {
        error = "spec.environment values must be strings";
        return false;
      }
      parsed.environment[k] = v.asString();
    }
  }

  if (const auto* pt = json.find("processTree"); pt && !pt->isNull()) {
    if (!pt->isBool()) {
      error = "spec.processTree must be a bool";
      return false;
    }
    parsed.process_tree = pt->asBool();
  }

  if (const auto* wrap = json.find("wrapper"); wrap && !wrap->isNull()) {
    if (!wrap->isArray()) {
      error = "spec.wrapper must be an array";
      return false;
    }
    for (const auto& item : wrap->asArray()) {
      if (!item.isString()) {
        error = "spec.wrapper elements must be strings";
        return false;
      }
      parsed.wrapper.push_back(item.asString());
    }
  }

  out = std::move(parsed);
  return true;
}

// LifecycleSnapshot

JsonValue LifecycleSnapshot::toJson() const {
  JsonValue obj = JsonValue::object();
  obj["state"] = toString(state);
  obj["applicationId"] = application_id;
  obj["title"] = title;
  obj["guideState"] = toString(guide_state);
  obj["inputIsolationState"] = toString(input_isolation_state);
  obj["inputIsolationGeneration"] = input_isolation_generation;
  obj["launching"] = launching;
  obj["applicationInFront"] = application_in_front;
  obj["quickMenuOpen"] = quick_menu_open;
  return obj;
}

bool LifecycleSnapshot::fromJson(const JsonValue& json,
                                 LifecycleSnapshot& out,
                                 std::string& error) {
  if (!json.isObject()) {
    error = "snapshot must be a JSON object";
    return false;
  }
  const auto* state_v = json.find("state");
  const auto* app_v = json.find("applicationId");
  const auto* title_v = json.find("title");
  if (!state_v || !state_v->isString() || !app_v || !app_v->isString() ||
      !title_v || !title_v->isString()) {
    error = "snapshot requires string state, applicationId, and title";
    return false;
  }
  auto parsed_state = parseLifecycleState(state_v->asString());
  if (!parsed_state.has_value()) {
    error = "Unknown snapshot.state: " + state_v->asString();
    return false;
  }
  LifecycleSnapshot parsed;
  parsed.state = *parsed_state;
  parsed.application_id = app_v->asString();
  parsed.title = title_v->asString();

  if (const auto* gs = json.find("guideState"); gs && !gs->isNull()) {
    if (!gs->isString()) {
      error = "snapshot.guideState must be a string";
      return false;
    }
    auto g = parseGuideState(gs->asString());
    if (!g.has_value()) {
      error = "Unknown snapshot.guideState: " + gs->asString();
      return false;
    }
    parsed.guide_state = *g;
  }
  if (const auto* iso = json.find("inputIsolationState");
      iso && !iso->isNull()) {
    if (!iso->isString()) {
      error = "snapshot.inputIsolationState must be a string";
      return false;
    }
    auto i = parseInputIsolationState(iso->asString());
    if (!i.has_value()) {
      error = "Unknown snapshot.inputIsolationState: " + iso->asString();
      return false;
    }
    parsed.input_isolation_state = *i;
  }
  if (const auto* gen = json.find("inputIsolationGeneration");
      gen && !gen->isNull()) {
    if (!gen->isInt() || gen->asInt() < 0) {
      error = "snapshot.inputIsolationGeneration must be a non-negative int";
      return false;
    }
    parsed.input_isolation_generation = gen->asInt();
  }
  if (const auto* launching = json.find("launching");
      launching && !launching->isNull()) {
    if (!launching->isBool()) {
      error = "snapshot.launching must be a bool";
      return false;
    }
    parsed.launching = launching->asBool();
  }
  if (const auto* front = json.find("applicationInFront");
      front && !front->isNull()) {
    if (!front->isBool()) {
      error = "snapshot.applicationInFront must be a bool";
      return false;
    }
    parsed.application_in_front = front->asBool();
  }
  if (const auto* qm = json.find("quickMenuOpen"); qm && !qm->isNull()) {
    if (!qm->isBool()) {
      error = "snapshot.quickMenuOpen must be a bool";
      return false;
    }
    parsed.quick_menu_open = qm->asBool();
  }

  out = std::move(parsed);
  return true;
}

// OsdRequest

JsonValue OsdRequest::toJson() const {
  JsonValue obj = JsonValue::object();
  obj["kind"] = toString(kind);
  if (level.has_value()) obj["level"] = *level;
  if (text.has_value()) obj["text"] = *text;
  if (severity.has_value()) obj["severity"] = *severity;
  if (duration_ms.has_value()) obj["durationMs"] = *duration_ms;
  return obj;
}

bool OsdRequest::fromJson(const JsonValue& json,
                          OsdRequest& out,
                          std::string& error) {
  if (!json.isObject()) {
    error = "OsdRequest must be a JSON object";
    return false;
  }
  const auto* kind_v = json.find("kind");
  if (!kind_v || !kind_v->isString()) {
    error = "OsdRequest requires string 'kind'";
    return false;
  }
  auto parsed_kind = parseOsdKind(kind_v->asString());
  if (!parsed_kind.has_value()) {
    error = "Unknown OsdKind: " + kind_v->asString();
    return false;
  }
  OsdRequest parsed;
  parsed.kind = *parsed_kind;
  if (const auto* level = json.find("level"); level && !level->isNull()) {
    if (!level->isInt()) {
      error = "OsdRequest.level must be an int";
      return false;
    }
    parsed.level = level->asInt();
  }
  if (const auto* text = json.find("text"); text && !text->isNull()) {
    if (!text->isString()) {
      error = "OsdRequest.text must be a string";
      return false;
    }
    parsed.text = text->asString();
  }
  if (const auto* sev = json.find("severity"); sev && !sev->isNull()) {
    if (!sev->isString()) {
      error = "OsdRequest.severity must be a string";
      return false;
    }
    parsed.severity = sev->asString();
  }
  if (const auto* dur = json.find("durationMs"); dur && !dur->isNull()) {
    if (!dur->isInt() || dur->asInt() < 0) {
      error = "OsdRequest.durationMs must be a non-negative int";
      return false;
    }
    parsed.duration_ms = dur->asInt();
  }
  out = std::move(parsed);
  return true;
}

// DaemonCommand

JsonValue DaemonCommand::toJson() const {
  JsonValue obj = JsonValue::object();
  obj["id"] = id;
  obj["cmd"] = cmd.empty() ? std::string(toString(kind)) : cmd;
  obj["params"] = params;
  return obj;
}

bool DaemonCommand::fromJson(const JsonValue& json,
                             DaemonCommand& out,
                             std::string& error) {
  if (!json.isObject()) {
    error = "Command envelope must be a JSON object";
    return false;
  }
  const auto* id_v = json.find("id");
  const auto* cmd_v = json.find("cmd");
  if (!id_v || !id_v->isInt() || id_v->asInt() < 1) {
    error = "Command 'id' must be a positive integer";
    return false;
  }
  if (!cmd_v || !cmd_v->isString() || cmd_v->asString().empty()) {
    error = "Command 'cmd' must be a non-empty string";
    return false;
  }
  DaemonCommand parsed;
  parsed.id = id_v->asInt();
  parsed.cmd = cmd_v->asString();
  parsed.kind = parseCommandKind(parsed.cmd);

  if (const auto* params_v = json.find("params");
      params_v && !params_v->isNull()) {
    if (!params_v->isObject()) {
      error = "Command 'params' must be a JSON object";
      return false;
    }
    parsed.params = *params_v;
  } else {
    parsed.params = JsonValue::object();
  }

  out = std::move(parsed);
  return true;
}

// DaemonError

JsonValue DaemonError::toJson() const {
  JsonValue obj = JsonValue::object();
  obj["code"] = code;
  obj["message"] = message;
  return obj;
}

bool DaemonError::fromJson(const JsonValue& json,
                           DaemonError& out,
                           std::string& error) {
  if (!json.isObject()) {
    error = "Error object must be a JSON object";
    return false;
  }
  const auto* code_v = json.find("code");
  const auto* msg_v = json.find("message");
  if (!code_v || !code_v->isString() || !msg_v || !msg_v->isString()) {
    error = "Error requires string 'code' and 'message'";
    return false;
  }
  out.code = code_v->asString();
  out.message = msg_v->asString();
  return true;
}

// DaemonResponse

DaemonResponse DaemonResponse::makeOk(int64_t id, JsonValue result) {
  DaemonResponse r;
  r.id = id;
  r.ok = true;
  r.result = result.isObject() ? std::move(result) : JsonValue::object();
  return r;
}

DaemonResponse DaemonResponse::makeError(int64_t id,
                                         std::string code,
                                         std::string message) {
  DaemonResponse r;
  r.id = id;
  r.ok = false;
  r.result = JsonValue::object();
  r.error = DaemonError{std::move(code), std::move(message)};
  return r;
}

JsonValue DaemonResponse::toJson() const {
  JsonValue obj = JsonValue::object();
  obj["id"] = id;
  obj["ok"] = ok;
  if (ok) {
    obj["result"] = result.isObject() ? result : JsonValue::object();
  } else {
    obj["error"] = error.has_value()
                       ? error->toJson()
                       : DaemonError{error_codes::kInternalError, "Unknown error"}
                             .toJson();
  }
  return obj;
}

bool DaemonResponse::fromJson(const JsonValue& json,
                              DaemonResponse& out,
                              std::string& error) {
  if (!json.isObject()) {
    error = "Response envelope must be a JSON object";
    return false;
  }
  const auto* id_v = json.find("id");
  const auto* ok_v = json.find("ok");
  if (!id_v || !id_v->isInt() || !ok_v || !ok_v->isBool()) {
    error = "Response requires int 'id' and bool 'ok'";
    return false;
  }
  DaemonResponse parsed;
  parsed.id = id_v->asInt();
  parsed.ok = ok_v->asBool();
  if (parsed.ok) {
    if (const auto* res_v = json.find("result"); res_v && !res_v->isNull()) {
      if (!res_v->isObject()) {
        error = "Response 'result' must be a JSON object";
        return false;
      }
      parsed.result = *res_v;
    } else {
      parsed.result = JsonValue::object();
    }
  } else {
    const auto* err_v = json.find("error");
    if (!err_v || !err_v->isObject()) {
      error = "Response 'error' must be a JSON object";
      return false;
    }
    DaemonError err;
    if (!DaemonError::fromJson(*err_v, err, error)) return false;
    parsed.error = std::move(err);
  }
  out = std::move(parsed);
  return true;
}

// DaemonEvent

DaemonEvent DaemonEvent::makeSnapshot(const LifecycleSnapshot& snapshot) {
  DaemonEvent e;
  e.event = std::string(toString(EventKind::kSnapshot));
  e.kind = EventKind::kSnapshot;
  e.data = snapshot.toJson();
  return e;
}

DaemonEvent DaemonEvent::makeSignal(ControllerSignal signal) {
  DaemonEvent e;
  e.event = std::string(toString(EventKind::kSignal));
  e.kind = EventKind::kSignal;
  e.data = JsonValue::object();
  e.data["signal"] = toString(signal);
  return e;
}

DaemonEvent DaemonEvent::makeError(LifecycleErrorKind kind,
                                   const std::string& title,
                                   const std::string& detail) {
  DaemonEvent e;
  e.event = std::string(toString(EventKind::kError));
  e.kind = EventKind::kError;
  e.data = JsonValue::object();
  e.data["kind"] = toString(kind);
  e.data["title"] = title;
  e.data["detail"] = detail;
  return e;
}

DaemonEvent DaemonEvent::makeNav(NavKey key, bool pressed) {
  DaemonEvent e;
  e.event = std::string(toString(EventKind::kNav));
  e.kind = EventKind::kNav;
  e.data = JsonValue::object();
  e.data["key"] = toString(key);
  e.data["pressed"] = pressed;
  return e;
}

DaemonEvent DaemonEvent::makeGuidePressed(bool pressed) {
  DaemonEvent e;
  e.event = std::string(toString(EventKind::kGuidePressed));
  e.kind = EventKind::kGuidePressed;
  e.data = JsonValue::object();
  e.data["pressed"] = pressed;
  return e;
}

DaemonEvent DaemonEvent::makeQuickMenuPressed(bool pressed) {
  DaemonEvent e;
  e.event = std::string(toString(EventKind::kQuickMenuPressed));
  e.kind = EventKind::kQuickMenuPressed;
  e.data = JsonValue::object();
  e.data["pressed"] = pressed;
  return e;
}

DaemonEvent DaemonEvent::makeActivity(const std::string& kind,
                                      std::optional<std::string> source,
                                      std::optional<int64_t> timestamp_ms) {
  DaemonEvent e;
  e.event = std::string(toString(EventKind::kActivity));
  e.kind = EventKind::kActivity;
  e.data = JsonValue::object();
  e.data["kind"] = kind;
  if (source.has_value()) e.data["source"] = *source;
  if (timestamp_ms.has_value()) e.data["timestampMs"] = *timestamp_ms;
  return e;
}

JsonValue DaemonEvent::toJson() const {
  JsonValue obj = JsonValue::object();
  obj["event"] = event.empty() ? std::string(toString(kind)) : event;
  obj["data"] = data.isObject() ? data : JsonValue::object();
  return obj;
}

bool DaemonEvent::fromJson(const JsonValue& json,
                           DaemonEvent& out,
                           std::string& error) {
  if (!json.isObject()) {
    error = "Event envelope must be a JSON object";
    return false;
  }
  const auto* ev_v = json.find("event");
  if (!ev_v || !ev_v->isString() || ev_v->asString().empty()) {
    error = "Event requires non-empty string 'event'";
    return false;
  }
  DaemonEvent parsed;
  parsed.event = ev_v->asString();
  parsed.kind = parseEventKind(parsed.event);
  if (const auto* data_v = json.find("data"); data_v && !data_v->isNull()) {
    if (!data_v->isObject()) {
      error = "Event 'data' must be a JSON object";
      return false;
    }
    parsed.data = *data_v;
  } else {
    parsed.data = JsonValue::object();
  }
  out = std::move(parsed);
  return true;
}

}  // namespace switch_launcher::daemon
