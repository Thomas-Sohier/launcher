#include "protocol.h"

#include <charconv>
#include <cstdio>

namespace switch_launcher::daemon {

namespace {

constexpr int kMaxJsonDepth = 64;
constexpr std::size_t kMaxEchoedBytes = 64;
constexpr std::size_t kHeaderBytes = 4;

bool isValidUtf8(std::string_view input) {
  for (std::size_t i = 0; i < input.size();) {
    const auto lead = static_cast<unsigned char>(input[i]);
    std::size_t length = 1;
    uint32_t cp = lead;
    uint32_t min = 0;
    if (lead >= 0x80) {
      if ((lead & 0xE0) == 0xC0) {
        length = 2, cp = lead & 0x1Fu, min = 0x80;
      } else if ((lead & 0xF0) == 0xE0) {
        length = 3, cp = lead & 0x0Fu, min = 0x800;
      } else if ((lead & 0xF8) == 0xF0) {
        length = 4, cp = lead & 0x07u, min = 0x10000;
      } else {
        return false;
      }
    }
    if (input.size() - i < length) return false;
    for (std::size_t k = 1; k < length; ++k) {
      const auto next = static_cast<unsigned char>(input[i + k]);
      if ((next & 0xC0) != 0x80) return false;
      cp = (cp << 6) | (next & 0x3Fu);
    }
    // Overlong forms, surrogates and values past Unicode.
    if (cp < min || (cp >= 0xD800 && cp <= 0xDFFF) || cp > 0x10FFFF) {
      return false;
    }
    i += length;
  }
  return true;
}

void appendUtf8(std::string& out, uint32_t cp) {
  const auto push = [&out](uint32_t byte) {
    out.push_back(static_cast<char>(byte));
  };
  if (cp < 0x80) {
    push(cp);
  } else if (cp < 0x800) {
    push(0xC0 | (cp >> 6));
    push(0x80 | (cp & 0x3F));
  } else if (cp < 0x10000) {
    push(0xE0 | (cp >> 12));
    push(0x80 | ((cp >> 6) & 0x3F));
    push(0x80 | (cp & 0x3F));
  } else {
    push(0xF0 | (cp >> 18));
    push(0x80 | ((cp >> 12) & 0x3F));
    push(0x80 | ((cp >> 6) & 0x3F));
    push(0x80 | (cp & 0x3F));
  }
}

class JsonParser {
 public:
  explicit JsonParser(std::string_view input) : input_(input) {}

  bool parse(JsonValue& out, std::string& error) {
    if (!isValidUtf8(input_)) {
      error = "Invalid UTF-8 in JSON payload";
      return false;
    }
    bool ok = value(out, 0);
    skipSpaces();
    if (ok && pos_ != input_.size()) ok = fail("Trailing characters after JSON");
    if (!ok) error = error_;
    return ok;
  }

 private:
  bool fail(const char* message) {
    error_ = message;
    return false;
  }

  char peek() const { return pos_ < input_.size() ? input_[pos_] : '\0'; }

  void skipSpaces() {
    while (peek() == ' ' || peek() == '\t' || peek() == '\r' ||
           peek() == '\n') {
      ++pos_;
    }
  }

  bool accept(char c) {
    if (peek() != c) return false;
    ++pos_;
    return true;
  }

  bool accept(std::string_view literal) {
    if (input_.substr(pos_, literal.size()) != literal) return false;
    pos_ += literal.size();
    return true;
  }

  bool digits() {
    const std::size_t start = pos_;
    while (peek() >= '0' && peek() <= '9') ++pos_;
    return pos_ > start;
  }

  bool value(JsonValue& out, int depth) {
    if (depth > kMaxJsonDepth) return fail("JSON nesting too deep");
    skipSpaces();
    if (peek() == '{') return object(out, depth);
    if (peek() == '[') return array(out, depth);
    if (peek() == '"') {
      std::string text;
      if (!string(text)) return false;
      out = JsonValue(std::move(text));
      return true;
    }
    if (accept("true")) {
      out = JsonValue(true);
    } else if (accept("false")) {
      out = JsonValue(false);
    } else if (accept("null")) {
      out = JsonValue();
    } else {
      return number(out);
    }
    return true;
  }

  bool object(JsonValue& out, int depth) {
    ++pos_;  // '{'
    JsonValue::Object members;
    skipSpaces();
    if (!accept('}')) {
      do {
        std::string key;
        skipSpaces();
        if (!string(key)) return false;
        skipSpaces();
        if (!accept(':')) return fail("Expected ':' in JSON object");
        if (!value(members[std::move(key)], depth + 1)) return false;
        skipSpaces();
      } while (accept(','));
      if (!accept('}')) return fail("Expected ',' or '}' in JSON object");
    }
    out = JsonValue(std::move(members));
    return true;
  }

  bool array(JsonValue& out, int depth) {
    ++pos_;  // '['
    skipSpaces();
    if (!accept(']')) {
      do {
        JsonValue element;
        if (!value(element, depth + 1)) return false;
        skipSpaces();
      } while (accept(','));
      if (!accept(']')) return fail("Expected ',' or ']' in JSON array");
    }
    out = JsonValue(JsonIgnored{});
    return true;
  }

  bool number(JsonValue& out) {
    const std::size_t start = pos_;
    accept('-');
    if (!accept('0') && !digits()) return fail("Invalid JSON value");
    bool integer = true;
    if (accept('.')) {
      integer = false;
      if (!digits()) return fail("Invalid fraction in JSON number");
    }
    if (accept('e') || accept('E')) {
      integer = false;
      if (!accept('+')) accept('-');
      if (!digits()) return fail("Invalid exponent in JSON number");
    }
    int64_t parsed = 0;
    // An integer outside int64 is no valid value of any field either.
    if (integer && std::from_chars(input_.data() + start, input_.data() + pos_,
                                   parsed)
                           .ec == std::errc{}) {
      out = JsonValue(parsed);
    } else {
      out = JsonValue(JsonIgnored{});
    }
    return true;
  }

  bool hex4(uint32_t& out) {
    if (input_.size() - pos_ < 4) return false;
    const char* begin = input_.data() + pos_;
    pos_ += 4;
    return std::from_chars(begin, begin + 4, out, 16).ptr == begin + 4;
  }

  bool unicodeEscape(std::string& out) {
    uint32_t cp = 0;
    if (!hex4(cp) || (cp >= 0xDC00 && cp <= 0xDFFF)) return false;
    if (cp >= 0xD800 && cp <= 0xDBFF) {
      uint32_t low = 0;
      if (!accept("\\u") || !hex4(low) || low < 0xDC00 || low > 0xDFFF) {
        return false;
      }
      cp = 0x10000 + (((cp - 0xD800) << 10) | (low - 0xDC00));
    }
    appendUtf8(out, cp);
    return true;
  }

  bool string(std::string& out) {
    static constexpr std::string_view kEscapes = "\"\\/bfnrt";
    static constexpr std::string_view kEscaped = "\"\\/\b\f\n\r\t";
    if (!accept('"')) return fail("Expected a JSON string");
    while (pos_ < input_.size()) {
      const char c = input_[pos_++];
      if (c == '"') return true;
      if (static_cast<unsigned char>(c) < 0x20) {
        return fail("Control character in JSON string");
      }
      if (c != '\\') {
        out.push_back(c);
        continue;
      }
      if (pos_ >= input_.size()) break;
      const char escape = input_[pos_++];
      if (const auto i = kEscapes.find(escape); i != std::string_view::npos) {
        out.push_back(kEscaped[i]);
      } else if (escape != 'u' || !unicodeEscape(out)) {
        return fail("Invalid escape in JSON string");
      }
    }
    return fail("Unterminated JSON string");
  }

  std::string_view input_;
  std::size_t pos_ = 0;
  const char* error_ = "";
};

void writeString(std::string& out, std::string_view text) {
  out.push_back('"');
  for (const char c : text) {
    if (c == '"' || c == '\\') {
      out.push_back('\\');
      out.push_back(c);
    } else if (static_cast<unsigned char>(c) < 0x20) {
      char escape[7];
      std::snprintf(escape, sizeof(escape), "\\u%04x",
                    static_cast<unsigned>(c));
      out.append(escape);
    } else {
      out.push_back(c);
    }
  }
  out.push_back('"');
}

void writeJson(std::string& out, const JsonValue& value) {
  if (const auto* flag = value.as<bool>()) {
    out.append(*flag ? "true" : "false");
  } else if (const auto* number = value.as<int64_t>()) {
    out.append(std::to_string(*number));
  } else if (const auto* text = value.as<std::string>()) {
    writeString(out, *text);
  } else if (const auto* object = value.as<JsonValue::Object>()) {
    char separator = '{';
    for (const auto& [key, member] : *object) {
      out.push_back(separator);
      separator = ',';
      writeString(out, key);
      out.push_back(':');
      writeJson(out, member);
    }
    out.append(object->empty() ? "{}" : "}");
  } else {
    out.append("null");
  }
}

// Optional member of [json]: absent and null leave [out] empty, a value of
// another type is an error.
template <typename T>
bool readOptional(const JsonValue& json,
                  const char* key,
                  std::optional<T>& out) {
  const JsonValue* member = json.find(key);
  if (member == nullptr || member->as<std::nullptr_t>() != nullptr) return true;
  const T* value = member->as<T>();
  if (value == nullptr) return false;
  out = *value;
  return true;
}

}  // namespace

bool parseJson(std::string_view input, JsonValue& out, std::string& error) {
  return JsonParser(input).parse(out, error);
}

std::string serializeJson(const JsonValue& value) {
  std::string out;
  writeJson(out, value);
  return out;
}

std::string describe(std::string_view label, std::string_view value) {
  std::string out(label);
  if (value.size() <= kMaxEchoedBytes) out.append(": ").append(value);
  return out;
}

std::vector<uint8_t> encodeFrame(std::string_view json_payload) {
  if (json_payload.empty() || json_payload.size() > kMaxFrameSize) return {};
  const auto length = static_cast<uint32_t>(json_payload.size());
  std::vector<uint8_t> frame = {
      static_cast<uint8_t>(length >> 24), static_cast<uint8_t>(length >> 16),
      static_cast<uint8_t>(length >> 8), static_cast<uint8_t>(length)};
  frame.insert(frame.end(), json_payload.begin(), json_payload.end());
  return frame;
}

bool FrameDecoder::feed(const uint8_t* data,
                        std::size_t length,
                        std::vector<std::string>& out_frames,
                        std::string& error) {
  buffer_.insert(buffer_.end(), data, data + length);
  std::size_t offset = 0;
  while (buffer_.size() - offset >= kHeaderBytes) {
    const uint32_t size = (static_cast<uint32_t>(buffer_[offset]) << 24) |
                          (static_cast<uint32_t>(buffer_[offset + 1]) << 16) |
                          (static_cast<uint32_t>(buffer_[offset + 2]) << 8) |
                          static_cast<uint32_t>(buffer_[offset + 3]);
    if (size == 0 || size > kMaxFrameSize) {
      error = "Invalid frame length: " + std::to_string(size);
      buffer_.clear();
      return false;
    }
    if (buffer_.size() - offset - kHeaderBytes < size) break;
    offset += kHeaderBytes;
    out_frames.emplace_back(
        reinterpret_cast<const char*>(buffer_.data() + offset), size);
    offset += size;
  }
  buffer_.erase(buffer_.begin(),
                buffer_.begin() + static_cast<std::ptrdiff_t>(offset));
  return true;
}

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

bool OsdRequest::fromJson(const JsonValue& json,
                          OsdRequest& out,
                          std::string& error) {
  const auto fail = [&error](std::string message) {
    error = std::move(message);
    return false;
  };
  const auto* kind = json.find("kind");
  const auto* name = kind ? kind->as<std::string>() : nullptr;
  if (name == nullptr) return fail("OsdRequest requires string 'kind'");
  const auto parsed_kind = parseOsdKind(*name);
  if (!parsed_kind) return fail(describe("Unknown OsdKind", *name));

  OsdRequest parsed;
  parsed.kind = *parsed_kind;
  if (!readOptional(json, "level", parsed.level)) {
    return fail("OsdRequest.level must be an int");
  }
  if (!readOptional(json, "text", parsed.text)) {
    return fail("OsdRequest.text must be a string");
  }
  if (!readOptional(json, "severity", parsed.severity)) {
    return fail("OsdRequest.severity must be a string");
  }
  if (!readOptional(json, "durationMs", parsed.duration_ms) ||
      parsed.duration_ms.value_or(0) < 0) {
    return fail("OsdRequest.durationMs must be a non-negative int");
  }
  out = std::move(parsed);
  return true;
}

bool DaemonCommand::fromJson(const JsonValue& json,
                             DaemonCommand& out,
                             std::string& error) {
  const auto fail = [&error](const char* message) {
    error = message;
    return false;
  };
  const auto* id = json.find("id");
  const auto* id_value = id ? id->as<int64_t>() : nullptr;
  if (id_value == nullptr || *id_value < 1) {
    return fail("Command 'id' must be a positive integer");
  }
  const auto* cmd = json.find("cmd");
  const auto* cmd_value = cmd ? cmd->as<std::string>() : nullptr;
  if (cmd_value == nullptr || cmd_value->empty()) {
    return fail("Command 'cmd' must be a non-empty string");
  }
  DaemonCommand parsed;
  parsed.id = *id_value;
  parsed.cmd = *cmd_value;
  if (const auto* params = json.find("params");
      params && params->as<std::nullptr_t>() == nullptr) {
    if (params->as<JsonValue::Object>() == nullptr) {
      return fail("Command 'params' must be a JSON object");
    }
    parsed.params = *params;
  }
  out = std::move(parsed);
  return true;
}

std::string okReply(int64_t id, JsonValue::Object result) {
  return serializeJson(JsonValue::Object{
      {"id", id}, {"ok", true}, {"result", std::move(result)}});
}

std::string errorReply(int64_t id, const char* code, std::string message) {
  return serializeJson(JsonValue::Object{
      {"id", id},
      {"ok", false},
      {"error", JsonValue::Object{{"code", code},
                                  {"message", std::move(message)}}}});
}

}  // namespace switch_launcher::daemon
