#pragma once

#include <cstddef>
#include <cstdint>
#include <map>
#include <optional>
#include <string>
#include <string_view>
#include <variant>
#include <vector>

// Wire format of docs/daemon-ipc.md. Requests are untrusted input.
namespace switch_launcher::daemon {

inline constexpr int64_t kDaemonProtocolVersion = 1;

/// Largest JSON payload of one frame, same as `kDaemonMaxPayloadBytes` (Dart).
inline constexpr uint32_t kMaxFrameSize = 64u * 1024u;

/// Default socket, `$XDG_RUNTIME_DIR/switch-launcher/daemon.sock`.
inline constexpr const char* kDefaultDaemonSocketDir = "switch-launcher";
inline constexpr const char* kDefaultDaemonSocketName = "daemon.sock";

namespace error_codes {
inline constexpr const char* kInvalidRequest = "invalid_request";
inline constexpr const char* kUnsupportedCommand = "unsupported_command";
inline constexpr const char* kIncompatibleVersion = "incompatible_version";
}  // namespace error_codes

/// An array or a non-integer number: validated, then dropped, as no field of
/// the protocol holds one.
struct JsonIgnored {
  bool operator==(const JsonIgnored&) const = default;
};

class JsonValue {
 public:
  using Object = std::map<std::string, JsonValue>;

  JsonValue() = default;
  JsonValue(bool value) : data_(value) {}
  JsonValue(int value) : data_(static_cast<int64_t>(value)) {}
  JsonValue(int64_t value) : data_(value) {}
  JsonValue(const char* value) : data_(std::string(value)) {}
  JsonValue(std::string value) : data_(std::move(value)) {}
  JsonValue(Object value) : data_(std::move(value)) {}
  JsonValue(JsonIgnored value) : data_(value) {}

  /// The value as a [T], or null when it holds another type.
  template <typename T>
  const T* as() const {
    return std::get_if<T>(&data_);
  }

  /// The member [key], or null when absent or when this is not an object.
  const JsonValue* find(const std::string& key) const {
    const auto* object = as<Object>();
    if (object == nullptr) return nullptr;
    const auto it = object->find(key);
    return it == object->end() ? nullptr : &it->second;
  }

  bool operator==(const JsonValue& other) const = default;

 private:
  std::variant<std::nullptr_t, bool, int64_t, std::string, Object, JsonIgnored>
      data_;
};

/// Parses a whole UTF-8 JSON document strictly, with bounded nesting.
bool parseJson(std::string_view input, JsonValue& out, std::string& error);

std::string serializeJson(const JsonValue& value);

/// "label: value", or the label alone when [value] is too long to be echoed
/// back in a reply.
std::string describe(std::string_view label, std::string_view value);

/// Prefixes [json_payload] with its uint32 big-endian length. Empty if the
/// payload is empty or exceeds kMaxFrameSize.
std::vector<uint8_t> encodeFrame(std::string_view json_payload);

/// Splits a byte stream into frame payloads.
class FrameDecoder {
 public:
  /// Appends the complete payloads to [out_frames]. False on an invalid length.
  bool feed(const uint8_t* data,
            std::size_t length,
            std::vector<std::string>& out_frames,
            std::string& error);

  std::size_t bufferedBytes() const { return buffer_.size(); }

 private:
  std::vector<uint8_t> buffer_;
};

enum class CommandKind { kHello, kShowOsd, kUnknown };

enum class OsdKind { kVolume, kBrightness, kBattery, kToast, kInfo, kError };

CommandKind parseCommandKind(std::string_view value);
std::optional<OsdKind> parseOsdKind(std::string_view value);

/// Parameters of the `showOsd` command.
struct OsdRequest {
  OsdKind kind = OsdKind::kInfo;
  std::optional<int64_t> level;
  std::optional<std::string> text;
  std::optional<std::string> severity;
  std::optional<int64_t> duration_ms;

  static bool fromJson(const JsonValue& json,
                       OsdRequest& out,
                       std::string& error);
};

/// Request envelope: {"id", "cmd", "params"}.
struct DaemonCommand {
  int64_t id = 0;
  std::string cmd;
  JsonValue params = JsonValue::Object{};

  static bool fromJson(const JsonValue& json,
                       DaemonCommand& out,
                       std::string& error);
};

/// Serialized reply envelopes.
std::string okReply(int64_t id, JsonValue::Object result = {});
std::string errorReply(int64_t id, const char* code, std::string message);

}  // namespace switch_launcher::daemon
