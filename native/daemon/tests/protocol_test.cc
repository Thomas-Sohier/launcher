#include "ipc_server.h"
#include "protocol.h"

#include <sys/epoll.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

#include <cstdint>
#include <cstdio>
#include <cstring>
#include <optional>
#include <string>
#include <vector>

using namespace switch_launcher::daemon;

namespace {

int g_failures = 0;

#define EXPECT_TRUE(cond)                                                     \
  do {                                                                        \
    if (!(cond)) {                                                            \
      std::fprintf(stderr, "FAIL %s:%d: EXPECT_TRUE(%s)\n", __FILE__,         \
                   __LINE__, #cond);                                          \
      ++g_failures;                                                           \
    }                                                                         \
  } while (0)

#define EXPECT_EQ(a, b)                                                       \
  do {                                                                        \
    if (!((a) == (b))) {                                                      \
      std::fprintf(stderr, "FAIL %s:%d: EXPECT_EQ(%s, %s)\n", __FILE__,       \
                   __LINE__, #a, #b);                                         \
      ++g_failures;                                                           \
    }                                                                         \
  } while (0)

// --- Protocol tests ---

void testJsonRoundTrip() {
  JsonValue obj = JsonValue::object();
  obj["nullVal"] = nullptr;
  obj["boolTrue"] = true;
  obj["boolFalse"] = false;
  obj["intPos"] = int64_t{42};
  obj["intNeg"] = int64_t{-9876543210LL};
  obj["dbl"] = 3.25;
  obj["str"] = "héllo \"world\"\n\t\\/\x01";
  JsonValue::Array arr;
  arr.emplace_back(1);
  arr.emplace_back("two");
  arr.emplace_back(nullptr);
  obj["arr"] = JsonValue(std::move(arr));

  const std::string encoded = serializeJson(obj);
  JsonValue decoded;
  std::string err;
  EXPECT_TRUE(parseJson(encoded, decoded, err));
  EXPECT_EQ(decoded, obj);

  // Unicode escape & surrogate pair decoding (😀 = U+1F600 = \uD83D\uDE00).
  JsonValue uni;
  EXPECT_TRUE(parseJson("{\"e\":\"\\uD83D\\uDE00\",\"fr\":\"\\u00e9\"}",
                        uni, err));
  EXPECT_EQ(uni.find("e")->asString(), "\xF0\x9F\x98\x80");
  EXPECT_EQ(uni.find("fr")->asString(), "\xC3\xA9");

  // Invalid inputs rejected.
  JsonValue bad;
  EXPECT_TRUE(!parseJson("", bad, err));
  EXPECT_TRUE(!parseJson("{bad}", bad, err));
  EXPECT_TRUE(!parseJson("{\"a\":1} trailing", bad, err));
  EXPECT_TRUE(!parseJson("{\"a\":01}", bad, err));
  EXPECT_TRUE(!parseJson("{\"a\":\"\\uD800\"}", bad, err));
  EXPECT_TRUE(!parseJson("\"\xFF\xFE\"", bad, err));
}

void testFraming() {
  // Byte-by-byte fragmentation.
  const std::string p1 = "{\"id\":1,\"cmd\":\"hello\",\"params\":{}}";
  const std::string p2 = "{\"id\":2,\"cmd\":\"guide\",\"params\":{}}";
  const auto f1 = encodeFrame(p1);
  const auto f2 = encodeFrame(p2);
  EXPECT_EQ(f1.size(), 4 + p1.size());

  FrameDecoder decoder;
  std::vector<std::string> frames;
  std::string err;
  for (uint8_t b : f1) {
    EXPECT_EQ(decoder.feed(&b, 1, frames, err), FrameDecoder::Status::kOk);
  }
  EXPECT_EQ(frames.size(), std::size_t{1});
  EXPECT_EQ(frames[0], p1);
  EXPECT_EQ(decoder.bufferedBytes(), std::size_t{0});

  // Coalesced frames in a single feed.
  frames.clear();
  std::vector<uint8_t> combined = f1;
  combined.insert(combined.end(), f2.begin(), f2.end());
  EXPECT_EQ(decoder.feed(combined.data(), combined.size(), frames, err),
            FrameDecoder::Status::kOk);
  EXPECT_EQ(frames.size(), std::size_t{2});
  EXPECT_EQ(frames[0], p1);
  EXPECT_EQ(frames[1], p2);

  // Length == 0 rejected.
  decoder.reset();
  const uint8_t zero_hdr[4] = {0, 0, 0, 0};
  EXPECT_EQ(decoder.feed(zero_hdr, 4, frames, err),
            FrameDecoder::Status::kFramingError);

  // Length > 1 MiB rejected.
  decoder.reset();
  const uint32_t too_big = kMaxFrameSize + 1;
  const uint8_t big_hdr[4] = {
      static_cast<uint8_t>((too_big >> 24) & 0xFF),
      static_cast<uint8_t>((too_big >> 16) & 0xFF),
      static_cast<uint8_t>((too_big >> 8) & 0xFF),
      static_cast<uint8_t>(too_big & 0xFF),
  };
  EXPECT_EQ(decoder.feed(big_hdr, 4, frames, err),
            FrameDecoder::Status::kFramingError);

  // encodeFrame rejects empty and oversized payloads.
  EXPECT_TRUE(encodeFrame("").empty());
  std::string huge(kMaxFrameSize + 1, 'a');
  EXPECT_TRUE(encodeFrame(huge).empty());
}

// The exact requests the Dart client writes (pinned on its side by
// test/native_osd_test.dart) and the exact replies: front and binary are
// deployed separately, so neither may drift.
void testWireFormat() {
  JsonValue json;
  DaemonCommand cmd;
  std::string err;

  EXPECT_TRUE(parseJson(
      R"({"id":1,"cmd":"hello","params":{"protocolVersion":1,"clientName":"switch_launcher_osd"}})",
      json, err));
  EXPECT_TRUE(DaemonCommand::fromJson(json, cmd, err));
  EXPECT_EQ(cmd.id, int64_t{1});
  EXPECT_EQ(cmd.kind, CommandKind::kHello);
  EXPECT_EQ(cmd.params.find("protocolVersion")->asInt(), kDaemonProtocolVersion);

  OsdRequest osd;
  EXPECT_TRUE(parseJson(
      R"({"id":2,"cmd":"showOsd","params":{"kind":"volume","level":45,"durationMs":1200}})",
      json, err));
  EXPECT_TRUE(DaemonCommand::fromJson(json, cmd, err));
  EXPECT_EQ(cmd.kind, CommandKind::kShowOsd);
  EXPECT_TRUE(OsdRequest::fromJson(cmd.params, osd, err));
  EXPECT_EQ(osd.kind, OsdKind::kVolume);
  EXPECT_EQ(osd.level, std::optional<int64_t>{45});
  EXPECT_EQ(osd.duration_ms, std::optional<int64_t>{1200});

  EXPECT_TRUE(parseJson(
      R"({"id":3,"cmd":"showOsd","params":{"kind":"battery","level":5,"text":"Low","severity":"critical","durationMs":4000}})",
      json, err));
  EXPECT_TRUE(DaemonCommand::fromJson(json, cmd, err));
  EXPECT_TRUE(OsdRequest::fromJson(cmd.params, osd, err));
  EXPECT_EQ(osd.kind, OsdKind::kBattery);
  EXPECT_EQ(osd.text, std::optional<std::string>{"Low"});
  EXPECT_EQ(osd.severity, std::optional<std::string>{"critical"});

  JsonValue shown = JsonValue::object();
  shown["shown"] = true;
  EXPECT_EQ(serializeJson(DaemonResponse::makeOk(2, shown).toJson()),
            R"({"id":2,"ok":true,"result":{"shown":true}})");
  EXPECT_EQ(serializeJson(DaemonResponse::makeError(
                              4, error_codes::kUnsupportedCommand, "nope")
                              .toJson()),
            R"({"error":{"code":"unsupported_command","message":"nope"},"id":4,"ok":false})");
}

void testRejectedRequests() {
  JsonValue json;
  DaemonCommand cmd;
  OsdRequest osd;
  std::string err;

  EXPECT_TRUE(parseJson(R"({"id":1,"cmd":"launch","params":{}})", json, err));
  EXPECT_TRUE(DaemonCommand::fromJson(json, cmd, err));
  EXPECT_EQ(cmd.kind, CommandKind::kUnknown);

  EXPECT_TRUE(parseJson(R"({"id":0,"cmd":"hello"})", json, err));
  EXPECT_TRUE(!DaemonCommand::fromJson(json, cmd, err));
  EXPECT_TRUE(parseJson(R"({"id":1,"cmd":"hello","params":[]})", json, err));
  EXPECT_TRUE(!DaemonCommand::fromJson(json, cmd, err));

  for (const char* bad :
       {R"({})", R"({"kind":"nope"})", R"({"kind":"volume","level":"45"})",
        R"({"kind":"info","text":1})", R"({"kind":"info","durationMs":-1})"}) {
    EXPECT_TRUE(parseJson(bad, json, err));
    EXPECT_TRUE(!OsdRequest::fromJson(json, osd, err));
  }
}

void testIpcServerRoundTripAndDisconnect() {
  const std::string sock_path =
      "/tmp/switch_launcherd_test_" + std::to_string(getpid()) + ".sock";

  IpcServer server;
  std::vector<std::string> seen_cmds;
  int disconnects = 0;

  server.setCommandHandler([&](int fd, const DaemonCommand& cmd) {
    seen_cmds.push_back(cmd.cmd);
    server.sendResponse(fd, DaemonResponse::makeOk(cmd.id));
  });
  server.setDisconnectHandler([&](int fd) {
    (void)fd;
    ++disconnects;
  });

  std::string err;
  EXPECT_TRUE(server.start(sock_path, err));

  struct stat st {};
  EXPECT_EQ(stat(sock_path.c_str(), &st), 0);
  EXPECT_EQ(st.st_mode & 0777, 0600u);

  const int cfd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
  EXPECT_TRUE(cfd >= 0);
  struct sockaddr_un addr {};
  addr.sun_family = AF_UNIX;
  std::memcpy(addr.sun_path, sock_path.c_str(), sock_path.size() + 1);
  EXPECT_EQ(connect(cfd, reinterpret_cast<struct sockaddr*>(&addr),
                    sizeof(addr)),
            0);

  const auto accepted = server.acceptPending();
  EXPECT_EQ(accepted.size(), std::size_t{1});
  EXPECT_EQ(server.clientCount(), std::size_t{1});

  const std::string req = "{\"id\":1,\"cmd\":\"hello\",\"params\":{\"protocolVersion\":1}}";
  const auto frame = encodeFrame(req);
  // Send in two chunks to exercise partial read handling.
  const std::size_t split = 7;
  EXPECT_EQ(send(cfd, frame.data(), split, 0), static_cast<ssize_t>(split));
  EXPECT_TRUE(server.handleClientEvent(accepted[0], EPOLLIN));
  EXPECT_TRUE(seen_cmds.empty());

  EXPECT_EQ(send(cfd, frame.data() + split, frame.size() - split, 0),
            static_cast<ssize_t>(frame.size() - split));
  EXPECT_TRUE(server.handleClientEvent(accepted[0], EPOLLIN));
  EXPECT_EQ(seen_cmds.size(), std::size_t{1});
  EXPECT_EQ(seen_cmds[0], "hello");

  // Client receives ok response.
  uint8_t resp_buf[1024];
  const ssize_t got = recv(cfd, resp_buf, sizeof(resp_buf), 0);
  EXPECT_TRUE(got > 4);
  FrameDecoder dec;
  std::vector<std::string> resp_frames;
  EXPECT_EQ(dec.feed(resp_buf, static_cast<std::size_t>(got), resp_frames, err),
            FrameDecoder::Status::kOk);
  EXPECT_EQ(resp_frames.size(), std::size_t{1});
  EXPECT_EQ(resp_frames[0], R"({"id":1,"ok":true,"result":{}})");

  // Disconnect cleans up client without error.
  close(cfd);
  EXPECT_TRUE(!server.handleClientEvent(accepted[0], EPOLLIN | EPOLLHUP));
  EXPECT_EQ(server.clientCount(), std::size_t{0});
  EXPECT_EQ(disconnects, 1);

  server.stop();
  EXPECT_TRUE(stat(sock_path.c_str(), &st) != 0);
}

}  // namespace

int main() {
  testJsonRoundTrip();
  testFraming();
  testWireFormat();
  testRejectedRequests();
  testIpcServerRoundTripAndDisconnect();

  if (g_failures > 0) {
    std::fprintf(stderr, "FAILED with %d failure(s)\n", g_failures);
    return 1;
  }
  std::printf("OK: all protocol/IPC tests passed\n");
  return 0;
}
