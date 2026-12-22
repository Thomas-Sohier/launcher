#pragma once

#include <cstddef>
#include <cstdint>
#include <map>
#include <optional>
#include <string>
#include <string_view>
#include <variant>
#include <vector>

namespace switch_launcher::daemon {

/// Current wire version of the switch-launcherd IPC protocol.
inline constexpr int64_t kDaemonProtocolVersion = 1;

/// Maximum JSON payload length allowed in a single binary frame (1 MiB).
inline constexpr uint32_t kMaxFrameSize = 1024u * 1024u;

/// Environment variable overriding the default Unix socket path.
inline constexpr const char* kDaemonSocketEnvVar = "SWITCH_LAUNCHER_DAEMON_SOCK";

/// Default subdirectory under $XDG_RUNTIME_DIR.
inline constexpr const char* kDefaultDaemonSocketDir = "switch-launcher";

/// Default socket filename under $XDG_RUNTIME_DIR/switch-launcher/.
inline constexpr const char* kDefaultDaemonSocketName = "daemon.sock";

/// Standard IPC error codes shared with docs/daemon-ipc.md §4.
namespace error_codes {
inline constexpr const char* kInvalidRequest = "invalid_request";
inline constexpr const char* kUnsupportedCommand = "unsupported_command";
inline constexpr const char* kIncompatibleVersion = "incompatible_version";
inline constexpr const char* kInvalidState = "invalid_state";
inline constexpr const char* kNotFound = "not_found";
inline constexpr const char* kBusy = "busy";
inline constexpr const char* kTimeout = "timeout";
inline constexpr const char* kIoError = "io_error";
inline constexpr const char* kPermissionDenied = "permission_denied";
inline constexpr const char* kDisconnected = "disconnected";
inline constexpr const char* kFramingError = "framing_error";
inline constexpr const char* kDisposed = "disposed";
inline constexpr const char* kInternalError = "internal_error";
}  // namespace error_codes

/// Minimal dependency-free JSON AST (RFC 8259).
class JsonValue {
 public:
  using Array = std::vector<JsonValue>;
  using Object = std::map<std::string, JsonValue>;
  using Storage = std::variant<std::nullptr_t, bool, int64_t, double, std::string, Array, Object>;

  JsonValue() : data_(nullptr) {}
  JsonValue(std::nullptr_t) : data_(nullptr) {}
  JsonValue(bool value) : data_(value) {}
  JsonValue(int value) : data_(static_cast<int64_t>(value)) {}
  JsonValue(int64_t value) : data_(value) {}
  JsonValue(uint32_t value) : data_(static_cast<int64_t>(value)) {}
  JsonValue(uint64_t value) : data_(static_cast<int64_t>(value)) {}
  JsonValue(double value) : data_(value) {}
  JsonValue(const char* value) : data_(std::string(value ? value : "")) {}
  JsonValue(std::string value) : data_(std::move(value)) {}
  JsonValue(std::string_view value) : data_(std::string(value)) {}
  JsonValue(Array value) : data_(std::move(value)) {}
  JsonValue(Object value) : data_(std::move(value)) {}

  static JsonValue object() { return JsonValue(Object{}); }
  static JsonValue array() { return JsonValue(Array{}); }

  bool isNull() const { return std::holds_alternative<std::nullptr_t>(data_); }
  bool isBool() const { return std::holds_alternative<bool>(data_); }
  bool isInt() const { return std::holds_alternative<int64_t>(data_); }
  bool isDouble() const { return std::holds_alternative<double>(data_); }
  bool isNumber() const { return isInt() || isDouble(); }
  bool isString() const { return std::holds_alternative<std::string>(data_); }
  bool isArray() const { return std::holds_alternative<Array>(data_); }
  bool isObject() const { return std::holds_alternative<Object>(data_); }

  bool asBool(bool fallback = false) const {
    return isBool() ? std::get<bool>(data_) : fallback;
  }
  int64_t asInt(int64_t fallback = 0) const {
    if (isInt()) return std::get<int64_t>(data_);
    return fallback;
  }
  double asDouble(double fallback = 0.0) const {
    if (isDouble()) return std::get<double>(data_);
    if (isInt()) return static_cast<double>(std::get<int64_t>(data_));
    return fallback;
  }
  const std::string& asString() const { return std::get<std::string>(data_); }
  std::string asStringOr(std::string_view fallback) const {
    return isString() ? std::get<std::string>(data_) : std::string(fallback);
  }
  const Array& asArray() const { return std::get<Array>(data_); }
  Array& asArrayMut() { return std::get<Array>(data_); }
  const Object& asObject() const { return std::get<Object>(data_); }
  Object& asObjectMut() { return std::get<Object>(data_); }

  const JsonValue* find(std::string_view key) const {
    if (!isObject()) return nullptr;
    const auto& obj = std::get<Object>(data_);
    auto it = obj.find(std::string(key));
    return it == obj.end() ? nullptr : &it->second;
  }

  JsonValue& operator[](const std::string& key) {
    if (!isObject()) data_ = Object{};
    return std::get<Object>(data_)[key];
  }

  bool operator==(const JsonValue& other) const = default;

 private:
  Storage data_;
};

/// Parses a UTF-8 JSON document strictly. Rejects invalid UTF-8, lone
/// surrogates, trailing data, and excessive nesting.
bool parseJson(std::string_view input, JsonValue& out, std::string& error);

/// Serializes a JsonValue to compact UTF-8 JSON.
std::string serializeJson(const JsonValue& value);

/// Encodes a JSON payload into a length-prefixed frame (uint32 big-endian +
/// payload). Returns an empty vector if payload is empty or exceeds kMaxFrameSize.
std::vector<uint8_t> encodeFrame(std::string_view json_payload);

/// Streaming decoder for length-prefixed frames (handles fragmentation and
/// coalesced frames).
class FrameDecoder {
 public:
  enum class Status {
    kOk,
    kFramingError,
  };

  Status feed(const uint8_t* data,
              std::size_t length,
              std::vector<std::string>& out_frames,
              std::string& error);

  void reset();
  std::size_t bufferedBytes() const { return buffer_.size(); }

 private:
  std::vector<uint8_t> buffer_;
};

/// All 16 v1 commands defined in docs/daemon-ipc.md §6.
enum class CommandKind {
  kHello,
  kLaunch,
  kCancelPendingLaunch,
  kGuide,
  kOpenGuideMenu,
  kRetainAtLauncher,
  kReturnToSession,
  kCloseActive,
  kOpenQuickMenu,
  kCloseQuickMenu,
  kSetVolume,
  kSetBrightness,
  kShowOsd,
  kUpdateOptions,
  kWakeDisplay,
  kPresentLauncher,
  kUnknown,
};

/// All 7 v1 unsolicited events defined in docs/daemon-ipc.md §7.
enum class EventKind {
  kSnapshot,
  kSignal,
  kError,
  kNav,
  kGuidePressed,
  kQuickMenuPressed,
  kActivity,
  kUnknown,
};

enum class LaunchProfile {
  kPausable,
  kRealtime,
  kBackground,
};

enum class GuideAction {
  kPauseMenu,
  kOpenMenu,
  kBackground,
  kDisconnect,
  kClose,
};

enum class LifecycleState {
  kStopped,
  kStarting,
  kRunning,
  kPausing,
  kPaused,
  kResuming,
  kStopping,
  kFailed,
};

enum class GuideState {
  kClosed,
  kAcquiring,
  kOpen,
  kRetained,
  kReturning,
  kError,
};

enum class InputIsolationState {
  kReleased,
  kAcquiring,
  kAcquired,
  kReleasing,
  kFailed,
};

enum class ControllerSignal {
  kHome,
  kGuideMenu,
  kPausedOverlay,
  kLaunching,
  kError,
};

enum class LifecycleErrorKind {
  kLaunchFailed,
  kNoWindow,
  kSteamElsewhere,
  kSteamNotStarted,
  kAlreadyRunning,
  kGuideUnavailable,
  kQuickMenuUnavailable,
  kQuickMenuStuck,
  kRetainFailed,
  kReturnFailed,
  kPauseFailed,
  kCloseFailed,
  kAppStopped,
  kFollowFailed,
  kDisplayFailed,
  kCleanupFailed,
  kInputStuck,
  kHomeUnavailable,
  kPausedSessionLost,
  kPausedSessionResumed,
};

enum class NavKey {
  kUp,
  kDown,
  kLeft,
  kRight,
  kA,
  kB,
  kX,
  kY,
  kL,
  kR,
  kPlus,
  kMinus,
  kQuickMenu,
  kVolumeUp,
  kVolumeDown,
  kPower,
};

enum class OsdKind {
  kVolume,
  kBrightness,
  kBattery,
  kToast,
  kInfo,
  kError,
};

// Enum <-> wire string conversions.
std::string_view toString(CommandKind value);
CommandKind parseCommandKind(std::string_view value);

std::string_view toString(EventKind value);
EventKind parseEventKind(std::string_view value);

std::string_view toString(LaunchProfile value);
std::optional<LaunchProfile> parseLaunchProfile(std::string_view value);

std::string_view toString(GuideAction value);
std::optional<GuideAction> parseGuideAction(std::string_view value);

std::string_view toString(LifecycleState value);
std::optional<LifecycleState> parseLifecycleState(std::string_view value);

std::string_view toString(GuideState value);
std::optional<GuideState> parseGuideState(std::string_view value);

std::string_view toString(InputIsolationState value);
std::optional<InputIsolationState> parseInputIsolationState(std::string_view value);

std::string_view toString(ControllerSignal value);
std::optional<ControllerSignal> parseControllerSignal(std::string_view value);

std::string_view toString(LifecycleErrorKind value);
std::optional<LifecycleErrorKind> parseLifecycleErrorKind(std::string_view value);

std::string_view toString(NavKey value);
std::optional<NavKey> parseNavKey(std::string_view value);

std::string_view toString(OsdKind value);
std::optional<OsdKind> parseOsdKind(std::string_view value);

/// ApplicationLaunchSpec (docs/daemon-ipc.md §6.1).
struct ApplicationLaunchSpec {
  std::string executable;
  std::vector<std::string> arguments;
  std::string cwd;
  bool fullscreen = true;
  LaunchProfile profile = LaunchProfile::kPausable;
  GuideAction guide_action = GuideAction::kPauseMenu;
  std::optional<int64_t> steam_app_id;
  std::map<std::string, std::string> environment;
  bool process_tree = false;
  std::vector<std::string> wrapper;

  bool operator==(const ApplicationLaunchSpec&) const = default;

  JsonValue toJson() const;
  static bool fromJson(const JsonValue& json,
                       ApplicationLaunchSpec& out,
                       std::string& error);
};

/// LifecycleSnapshot (docs/daemon-ipc.md §6.2).
struct LifecycleSnapshot {
  LifecycleState state = LifecycleState::kStopped;
  std::string application_id;
  std::string title;
  GuideState guide_state = GuideState::kClosed;
  InputIsolationState input_isolation_state = InputIsolationState::kReleased;
  int64_t input_isolation_generation = 0;
  bool launching = false;
  bool application_in_front = false;
  bool quick_menu_open = false;

  bool operator==(const LifecycleSnapshot&) const = default;

  JsonValue toJson() const;
  static bool fromJson(const JsonValue& json,
                       LifecycleSnapshot& out,
                       std::string& error);
};

/// OsdRequest for command `showOsd` (docs/daemon-ipc.md §6).
struct OsdRequest {
  OsdKind kind = OsdKind::kInfo;
  std::optional<int64_t> level;
  std::optional<std::string> text;
  std::optional<std::string> severity;
  std::optional<int64_t> duration_ms;

  bool operator==(const OsdRequest&) const = default;

  JsonValue toJson() const;
  static bool fromJson(const JsonValue& json, OsdRequest& out, std::string& error);
};

/// Request envelope (Frontend -> Daemon): {"id", "cmd", "params"}.
struct DaemonCommand {
  int64_t id = 0;
  std::string cmd;
  CommandKind kind = CommandKind::kUnknown;
  JsonValue params = JsonValue::object();

  bool operator==(const DaemonCommand&) const = default;

  JsonValue toJson() const;
  static bool fromJson(const JsonValue& json,
                       DaemonCommand& out,
                       std::string& error);
};

struct DaemonError {
  std::string code;
  std::string message;

  bool operator==(const DaemonError&) const = default;

  JsonValue toJson() const;
  static bool fromJson(const JsonValue& json,
                       DaemonError& out,
                       std::string& error);
};

/// Response envelope (Daemon -> Frontend).
struct DaemonResponse {
  int64_t id = 0;
  bool ok = true;
  JsonValue result = JsonValue::object();
  std::optional<DaemonError> error;

  static DaemonResponse makeOk(int64_t id,
                               JsonValue result = JsonValue::object());
  static DaemonResponse makeError(int64_t id,
                                  std::string code,
                                  std::string message);

  bool operator==(const DaemonResponse&) const = default;

  JsonValue toJson() const;
  static bool fromJson(const JsonValue& json,
                       DaemonResponse& out,
                       std::string& error);
};

/// Unsolicited event envelope (Daemon -> Frontend): {"event", "data"}.
struct DaemonEvent {
  std::string event;
  EventKind kind = EventKind::kUnknown;
  JsonValue data = JsonValue::object();

  static DaemonEvent makeSnapshot(const LifecycleSnapshot& snapshot);
  static DaemonEvent makeSignal(ControllerSignal signal);
  static DaemonEvent makeError(LifecycleErrorKind kind,
                               const std::string& title,
                               const std::string& detail);
  static DaemonEvent makeNav(NavKey key, bool pressed);
  static DaemonEvent makeGuidePressed(bool pressed = true);
  static DaemonEvent makeQuickMenuPressed(bool pressed = true);
  static DaemonEvent makeActivity(const std::string& kind,
                                  std::optional<std::string> source = std::nullopt,
                                  std::optional<int64_t> timestamp_ms = std::nullopt);

  bool operator==(const DaemonEvent&) const = default;

  JsonValue toJson() const;
  static bool fromJson(const JsonValue& json,
                       DaemonEvent& out,
                       std::string& error);
};

}  // namespace switch_launcher::daemon
