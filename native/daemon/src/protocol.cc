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

CommandKind parseCommandKind(std::string_view value) {
  if (value == "hello") return CommandKind::kHello;
  if (value == "showOsd") return CommandKind::kShowOsd;
  return CommandKind::kUnknown;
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

// OsdRequest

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

}  // namespace switch_launcher::daemon
