#pragma once

#include <cstdint>
#include <optional>
#include <span>
#include <string>
#include <string_view>
#include <variant>
#include <vector>

namespace switch_launcher::embedder {

inline constexpr std::string_view kGuideWindowChannelName =
    "switch_launcher/guide_window";

// Subset of Flutter StandardMessageCodec values used by launcher channels.
struct CodecValue {
  using Storage =
      std::variant<std::monostate, bool, int32_t, int64_t, std::string>;

  Storage data{};

  static CodecValue null() noexcept { return CodecValue{std::monostate{}}; }
  static CodecValue fromBool(bool v) noexcept { return CodecValue{v}; }
  static CodecValue fromInt32(int32_t v) noexcept { return CodecValue{v}; }
  static CodecValue fromInt64(int64_t v) noexcept { return CodecValue{v}; }
  static CodecValue fromString(std::string v) {
    return CodecValue{std::move(v)};
  }

  bool isNull() const noexcept {
    return std::holds_alternative<std::monostate>(data);
  }
  bool isBool() const noexcept { return std::holds_alternative<bool>(data); }
  bool isInt32() const noexcept {
    return std::holds_alternative<int32_t>(data);
  }
  bool isInt64() const noexcept {
    return std::holds_alternative<int64_t>(data);
  }
  bool isString() const noexcept {
    return std::holds_alternative<std::string>(data);
  }

  bool asBool() const { return std::get<bool>(data); }
  int32_t asInt32() const { return std::get<int32_t>(data); }
  int64_t asInt64() const { return std::get<int64_t>(data); }
  const std::string& asString() const { return std::get<std::string>(data); }

  bool operator==(const CodecValue&) const = default;
};

struct MethodCall {
  std::string name;
  CodecValue args = CodecValue::null();

  bool operator==(const MethodCall&) const = default;
};

// Pure C++20 implementation of Flutter's StandardMethodCodec binary format
// for the subset of types required by switch_launcher/guide_window:
// null (0), true (1), false (2), int32 (3), int64 (4), string (7).
class StandardMethodCodec {
 public:
  static constexpr uint8_t kTagNull = 0;
  static constexpr uint8_t kTagTrue = 1;
  static constexpr uint8_t kTagFalse = 2;
  static constexpr uint8_t kTagInt32 = 3;
  static constexpr uint8_t kTagInt64 = 4;
  static constexpr uint8_t kTagString = 7;

  static constexpr uint8_t kEnvelopeSuccess = 0x00;
  static constexpr uint8_t kEnvelopeError = 0x01;

  static void encodeValue(const CodecValue& value, std::vector<uint8_t>& out);
  static std::optional<CodecValue> decodeValue(
      std::span<const uint8_t> payload,
      size_t& offset);

  static std::vector<uint8_t> encodeMethodCall(const MethodCall& call);
  static std::optional<MethodCall> decodeMethodCall(
      std::span<const uint8_t> payload);

  static std::vector<uint8_t> encodeSuccessEnvelope(const CodecValue& result);
  static std::vector<uint8_t> encodeErrorEnvelope(
      std::string_view code,
      std::optional<std::string_view> message = std::nullopt,
      const CodecValue& details = CodecValue::null());
  static std::vector<uint8_t> encodeNotImplemented();
};

// Platform adapter invoked by GuideWindowChannel.
class GuideWindowDelegate {
 public:
  virtual ~GuideWindowDelegate() = default;

  virtual std::optional<int64_t> createGuideView() = 0;
  virtual bool aboveApplicationsOnly() = 0;
  virtual bool showGuide() = 0;
  virtual bool showGuideNotice() = 0;
  virtual void hideGuide() = 0;
};

// Handles binary payloads on `switch_launcher/guide_window` using
// StandardMethodCodec, matching lib/src/app/guide_window.dart and
// linux/runner/my_application.cc.
class GuideWindowChannel {
 public:
  explicit GuideWindowChannel(GuideWindowDelegate& delegate) noexcept
      : delegate_(delegate) {}

  std::vector<uint8_t> handleMessage(std::span<const uint8_t> payload) const;

 private:
  GuideWindowDelegate& delegate_;
};

}  // namespace switch_launcher::embedder
