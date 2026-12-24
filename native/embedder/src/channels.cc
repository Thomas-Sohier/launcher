#include "channels.h"

#include <cstring>
#include <type_traits>

namespace switch_launcher::embedder {
namespace {

void writeU16Le(uint16_t value, std::vector<uint8_t>& out) {
  out.push_back(static_cast<uint8_t>(value & 0xFFu));
  out.push_back(static_cast<uint8_t>((value >> 8) & 0xFFu));
}

void writeU32Le(uint32_t value, std::vector<uint8_t>& out) {
  out.push_back(static_cast<uint8_t>(value & 0xFFu));
  out.push_back(static_cast<uint8_t>((value >> 8) & 0xFFu));
  out.push_back(static_cast<uint8_t>((value >> 16) & 0xFFu));
  out.push_back(static_cast<uint8_t>((value >> 24) & 0xFFu));
}

void writeU64Le(uint64_t value, std::vector<uint8_t>& out) {
  for (int i = 0; i < 8; ++i) {
    out.push_back(static_cast<uint8_t>((value >> (i * 8)) & 0xFFu));
  }
}

void writeSize(size_t size, std::vector<uint8_t>& out) {
  if (size < 254) {
    out.push_back(static_cast<uint8_t>(size));
  } else if (size <= 0xFFFFu) {
    out.push_back(0xFEu);
    writeU16Le(static_cast<uint16_t>(size), out);
  } else {
    out.push_back(0xFFu);
    writeU32Le(static_cast<uint32_t>(size), out);
  }
}

bool readByte(std::span<const uint8_t> payload, size_t& offset, uint8_t& out) {
  if (offset >= payload.size()) {
    return false;
  }
  out = payload[offset++];
  return true;
}

bool readU16Le(std::span<const uint8_t> payload,
               size_t& offset,
               uint16_t& out) {
  if (payload.size() - offset < 2) {
    return false;
  }
  out = static_cast<uint16_t>(payload[offset]) |
        static_cast<uint16_t>(static_cast<uint16_t>(payload[offset + 1]) << 8);
  offset += 2;
  return true;
}

bool readU32Le(std::span<const uint8_t> payload,
               size_t& offset,
               uint32_t& out) {
  if (payload.size() - offset < 4) {
    return false;
  }
  out = static_cast<uint32_t>(payload[offset]) |
        (static_cast<uint32_t>(payload[offset + 1]) << 8) |
        (static_cast<uint32_t>(payload[offset + 2]) << 16) |
        (static_cast<uint32_t>(payload[offset + 3]) << 24);
  offset += 4;
  return true;
}

bool readU64Le(std::span<const uint8_t> payload,
               size_t& offset,
               uint64_t& out) {
  if (payload.size() - offset < 8) {
    return false;
  }
  out = 0;
  for (int i = 0; i < 8; ++i) {
    out |= static_cast<uint64_t>(payload[offset + i]) << (i * 8);
  }
  offset += 8;
  return true;
}

bool readSize(std::span<const uint8_t> payload, size_t& offset, size_t& out) {
  uint8_t first = 0;
  if (!readByte(payload, offset, first)) {
    return false;
  }
  if (first < 254) {
    out = first;
    return true;
  }
  if (first == 254) {
    uint16_t size16 = 0;
    if (!readU16Le(payload, offset, size16)) {
      return false;
    }
    out = size16;
    return true;
  }
  uint32_t size32 = 0;
  if (!readU32Le(payload, offset, size32)) {
    return false;
  }
  out = size32;
  return true;
}

void writeStringValue(std::string_view value, std::vector<uint8_t>& out) {
  out.push_back(StandardMethodCodec::kTagString);
  writeSize(value.size(), out);
  out.insert(out.end(), value.begin(), value.end());
}

}  // namespace

void StandardMethodCodec::encodeValue(const CodecValue& value,
                                      std::vector<uint8_t>& out) {
  std::visit(
      [&out](const auto& v) {
        using T = std::decay_t<decltype(v)>;
        if constexpr (std::is_same_v<T, std::monostate>) {
          out.push_back(kTagNull);
        } else if constexpr (std::is_same_v<T, bool>) {
          out.push_back(v ? kTagTrue : kTagFalse);
        } else if constexpr (std::is_same_v<T, int32_t>) {
          out.push_back(kTagInt32);
          writeU32Le(static_cast<uint32_t>(v), out);
        } else if constexpr (std::is_same_v<T, int64_t>) {
          out.push_back(kTagInt64);
          writeU64Le(static_cast<uint64_t>(v), out);
        } else if constexpr (std::is_same_v<T, std::string>) {
          writeStringValue(v, out);
        }
      },
      value.data);
}

std::optional<CodecValue> StandardMethodCodec::decodeValue(
    std::span<const uint8_t> payload,
    size_t& offset) {
  uint8_t tag = 0;
  if (!readByte(payload, offset, tag)) {
    return std::nullopt;
  }
  switch (tag) {
    case kTagNull:
      return CodecValue::null();
    case kTagTrue:
      return CodecValue::fromBool(true);
    case kTagFalse:
      return CodecValue::fromBool(false);
    case kTagInt32: {
      uint32_t raw = 0;
      if (!readU32Le(payload, offset, raw)) {
        return std::nullopt;
      }
      int32_t value = 0;
      std::memcpy(&value, &raw, sizeof(value));
      return CodecValue::fromInt32(value);
    }
    case kTagInt64: {
      uint64_t raw = 0;
      if (!readU64Le(payload, offset, raw)) {
        return std::nullopt;
      }
      int64_t value = 0;
      std::memcpy(&value, &raw, sizeof(value));
      return CodecValue::fromInt64(value);
    }
    case kTagString: {
      size_t len = 0;
      if (!readSize(payload, offset, len)) {
        return std::nullopt;
      }
      if (len > payload.size() - offset) {
        return std::nullopt;
      }
      std::string str(
          reinterpret_cast<const char*>(payload.data() + offset), len);
      offset += len;
      return CodecValue::fromString(std::move(str));
    }
    default:
      return std::nullopt;
  }
}

std::vector<uint8_t> StandardMethodCodec::encodeMethodCall(
    const MethodCall& call) {
  std::vector<uint8_t> out;
  out.reserve(call.name.size() + 16);
  writeStringValue(call.name, out);
  encodeValue(call.args, out);
  return out;
}

std::optional<MethodCall> StandardMethodCodec::decodeMethodCall(
    std::span<const uint8_t> payload) {
  size_t offset = 0;
  auto name = decodeValue(payload, offset);
  if (!name.has_value() || !name->isString()) {
    return std::nullopt;
  }
  auto args = decodeValue(payload, offset);
  if (!args.has_value()) {
    return std::nullopt;
  }
  if (offset != payload.size()) {
    return std::nullopt;
  }
  return MethodCall{
      .name = std::move(std::get<std::string>(name->data)),
      .args = std::move(*args),
  };
}

std::vector<uint8_t> StandardMethodCodec::encodeSuccessEnvelope(
    const CodecValue& result) {
  std::vector<uint8_t> out;
  out.push_back(kEnvelopeSuccess);
  encodeValue(result, out);
  return out;
}

std::vector<uint8_t> StandardMethodCodec::encodeErrorEnvelope(
    std::string_view code,
    std::optional<std::string_view> message,
    const CodecValue& details) {
  std::vector<uint8_t> out;
  out.push_back(kEnvelopeError);
  writeStringValue(code, out);
  if (message.has_value()) {
    writeStringValue(*message, out);
  } else {
    out.push_back(kTagNull);
  }
  encodeValue(details, out);
  return out;
}

std::vector<uint8_t> StandardMethodCodec::encodeNotImplemented() {
  return {};
}

std::vector<uint8_t> GuideWindowChannel::handleMessage(
    std::span<const uint8_t> payload) const {
  auto call = StandardMethodCodec::decodeMethodCall(payload);
  if (!call.has_value()) {
    return StandardMethodCodec::encodeErrorEnvelope(
        "invalid-call", "Malformed method call payload");
  }

  const std::string& method = call->name;
  if (method == "create") {
    auto view_id = delegate_.createGuideView();
    if (!view_id.has_value()) {
      return StandardMethodCodec::encodeErrorEnvelope(
          "unsupported",
          "no overlay available: needs wlr-layer-shell (Wayland) or a "
          "gamescope session");
    }
    return StandardMethodCodec::encodeSuccessEnvelope(
        CodecValue::fromInt64(*view_id));
  }

  // Both backends can also draw the Guide above the home itself.
  if (method == "aboveApplicationsOnly") {
    return StandardMethodCodec::encodeSuccessEnvelope(
        CodecValue::fromBool(false));
  }

  if (method == "show") {
    if (!delegate_.showGuide()) {
      return StandardMethodCodec::encodeErrorEnvelope(
          "not-created", "The Guide window has not been created");
    }
    return StandardMethodCodec::encodeSuccessEnvelope(CodecValue::null());
  }

  if (method == "showNotice") {
    if (!delegate_.showGuideNotice()) {
      return StandardMethodCodec::encodeErrorEnvelope(
          "not-created", "The Guide window has not been created");
    }
    return StandardMethodCodec::encodeSuccessEnvelope(CodecValue::null());
  }

  if (method == "hide") {
    delegate_.hideGuide();
    return StandardMethodCodec::encodeSuccessEnvelope(CodecValue::null());
  }

  return StandardMethodCodec::encodeNotImplemented();
}

}  // namespace switch_launcher::embedder
