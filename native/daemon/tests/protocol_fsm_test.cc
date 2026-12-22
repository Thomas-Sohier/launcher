#include "ipc_server.h"
#include "lifecycle_fsm.h"
#include "process_cgroup.h"
#include "protocol.h"

#include <sys/epoll.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

#include <cassert>
#include <cstdint>
#include <cstdio>
#include <cstring>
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

// --- Mocks for LifecycleFsm ---

struct MockProcessPort final : ProcessPort {
  bool spawn_ok = true;
  bool pause_ok = true;
  bool resume_ok = true;
  bool terminate_ok = true;
  bool alive = false;
  pid_t next_pid = 4242;

  int spawn_calls = 0;
  int pause_calls = 0;
  int resume_calls = 0;
  int terminate_calls = 0;
  int release_calls = 0;
  SpawnRequest last_spawn_req;

  SpawnResult spawn(const SpawnRequest& request) override {
    ++spawn_calls;
    last_spawn_req = request;
    SpawnResult r;
    if (!spawn_ok) {
      r.ok = false;
      r.error = "mock spawn failure";
      return r;
    }
    alive = true;
    r.ok = true;
    r.scope.pid = next_pid++;
    r.scope.pgid = r.scope.pid;
    r.scope.pidfd = -1;
    return r;
  }

  bool pause(const ProcessScope& scope) override {
    (void)scope;
    ++pause_calls;
    return pause_ok;
  }

  bool resume(const ProcessScope& scope) override {
    (void)scope;
    ++resume_calls;
    return resume_ok;
  }

  bool terminate(const ProcessScope& scope, int timeout_ms) override {
    (void)scope;
    (void)timeout_ms;
    ++terminate_calls;
    if (terminate_ok) alive = false;
    return terminate_ok;
  }

  bool isAlive(const ProcessScope& scope) override {
    (void)scope;
    return alive;
  }

  ProcessExitStatus pollExit(ProcessScope& scope) override {
    (void)scope;
    return {};
  }

  void releaseScope(ProcessScope& scope) override {
    ++release_calls;
    scope.pidfd = -1;
  }

  std::optional<ProcessUsage> readUsage(
      const std::string& cgroup_path) override {
    (void)cgroup_path;
    return std::nullopt;
  }
};

struct MockCompositorPort final : FsmCompositorPort {
  bool focus_app_ok = true;
  bool focus_launcher_ok = true;
  bool show_overlay_ok = true;
  bool hide_overlay_ok = true;
  bool show_quick_menu_ok = true;
  bool hide_quick_menu_ok = true;

  int focus_app_calls = 0;
  int focus_launcher_calls = 0;
  int show_overlay_calls = 0;
  int hide_overlay_calls = 0;
  int show_quick_menu_calls = 0;
  int hide_quick_menu_calls = 0;

  bool focusApplication(const std::string& app_id,
                        pid_t pid,
                        bool fullscreen) override {
    (void)app_id;
    (void)pid;
    (void)fullscreen;
    ++focus_app_calls;
    return focus_app_ok;
  }

  bool focusLauncher() override {
    ++focus_launcher_calls;
    return focus_launcher_ok;
  }

  bool showOverlay() override {
    ++show_overlay_calls;
    return show_overlay_ok;
  }

  bool hideOverlay() override {
    ++hide_overlay_calls;
    return hide_overlay_ok;
  }

  bool showQuickMenu() override {
    ++show_quick_menu_calls;
    return show_quick_menu_ok;
  }

  bool hideQuickMenu() override {
    ++hide_quick_menu_calls;
    return hide_quick_menu_ok;
  }
};

struct MockInputPort final : FsmInputPort {
  bool acquire_ok = true;
  bool release_ok = true;
  uint64_t generation = 0;
  int acquire_calls = 0;
  int release_calls = 0;

  bool acquireIsolation(uint64_t& out_generation,
                        std::string& out_error) override {
    ++acquire_calls;
    if (!acquire_ok) {
      out_error = "mock acquire failure";
      return false;
    }
    ++generation;
    out_generation = generation;
    return true;
  }

  bool releaseIsolation(uint64_t expected_generation,
                        uint64_t& out_generation,
                        std::string& out_error) override {
    (void)expected_generation;
    ++release_calls;
    if (!release_ok) {
      out_error = "mock release failure";
      return false;
    }
    ++generation;
    out_generation = generation;
    return true;
  }
};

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

void testAllCommandsAndEventsRoundTrip() {
  const std::vector<CommandKind> cmds = {
      CommandKind::kHello,
      CommandKind::kLaunch,
      CommandKind::kCancelPendingLaunch,
      CommandKind::kGuide,
      CommandKind::kOpenGuideMenu,
      CommandKind::kRetainAtLauncher,
      CommandKind::kReturnToSession,
      CommandKind::kCloseActive,
      CommandKind::kOpenQuickMenu,
      CommandKind::kCloseQuickMenu,
      CommandKind::kSetVolume,
      CommandKind::kSetBrightness,
      CommandKind::kShowOsd,
      CommandKind::kUpdateOptions,
      CommandKind::kWakeDisplay,
      CommandKind::kPresentLauncher,
  };
  EXPECT_EQ(cmds.size(), std::size_t{16});

  std::string err;
  for (std::size_t i = 0; i < cmds.size(); ++i) {
    DaemonCommand c;
    c.id = static_cast<int64_t>(i + 1);
    c.cmd = std::string(toString(cmds[i]));
    c.kind = cmds[i];
    c.params = JsonValue::object();
    c.params["extra"] = "ignored-safe";

    JsonValue parsed_json;
    EXPECT_TRUE(parseJson(serializeJson(c.toJson()), parsed_json, err));
    DaemonCommand out;
    EXPECT_TRUE(DaemonCommand::fromJson(parsed_json, out, err));
    EXPECT_EQ(out.id, c.id);
    EXPECT_EQ(out.kind, cmds[i]);
    EXPECT_EQ(out.cmd, c.cmd);
  }

  // Response ok & error round-trip.
  const auto ok_resp = DaemonResponse::makeOk(7, JsonValue::object());
  JsonValue ok_j;
  EXPECT_TRUE(parseJson(serializeJson(ok_resp.toJson()), ok_j, err));
  DaemonResponse ok_out;
  EXPECT_TRUE(DaemonResponse::fromJson(ok_j, ok_out, err));
  EXPECT_EQ(ok_out, ok_resp);

  const auto err_resp = DaemonResponse::makeError(
      8, error_codes::kInvalidState, "Cannot pause while stopping");
  JsonValue err_j;
  EXPECT_TRUE(parseJson(serializeJson(err_resp.toJson()), err_j, err));
  DaemonResponse err_out;
  EXPECT_TRUE(DaemonResponse::fromJson(err_j, err_out, err));
  EXPECT_EQ(err_out, err_resp);

  // Events round-trip (all 7).
  LifecycleSnapshot snap;
  snap.state = LifecycleState::kPaused;
  snap.application_id = "steam:480430";
  snap.title = "Prey";
  snap.guide_state = GuideState::kOpen;
  snap.input_isolation_state = InputIsolationState::kAcquired;
  snap.input_isolation_generation = 3;
  snap.launching = false;
  snap.application_in_front = true;
  snap.quick_menu_open = false;

  const std::vector<DaemonEvent> events = {
      DaemonEvent::makeSnapshot(snap),
      DaemonEvent::makeSignal(ControllerSignal::kGuideMenu),
      DaemonEvent::makeError(LifecycleErrorKind::kPausedSessionLost, "Prey",
                             "Exited"),
      DaemonEvent::makeNav(NavKey::kQuickMenu, true),
      DaemonEvent::makeGuidePressed(true),
      DaemonEvent::makeQuickMenuPressed(false),
      DaemonEvent::makeActivity("input", "gamepad", 123456),
  };
  EXPECT_EQ(events.size(), std::size_t{7});

  for (const auto& ev : events) {
    JsonValue j;
    EXPECT_TRUE(parseJson(serializeJson(ev.toJson()), j, err));
    DaemonEvent out;
    EXPECT_TRUE(DaemonEvent::fromJson(j, out, err));
    EXPECT_EQ(out, ev);
  }

  // ApplicationLaunchSpec & OsdRequest round-trip.
  ApplicationLaunchSpec spec;
  spec.executable = "/usr/bin/retroarch";
  spec.arguments = {"-f", "/roms/game.bin"};
  spec.cwd = "/home/user";
  spec.fullscreen = true;
  spec.profile = LaunchProfile::kRealtime;
  spec.guide_action = GuideAction::kOpenMenu;
  spec.steam_app_id = 480430;
  spec.environment["MANGOHUD"] = "1";
  spec.process_tree = true;
  spec.wrapper = {"steam"};

  ApplicationLaunchSpec spec_out;
  JsonValue spec_j;
  EXPECT_TRUE(parseJson(serializeJson(spec.toJson()), spec_j, err));
  EXPECT_TRUE(ApplicationLaunchSpec::fromJson(spec_j, spec_out, err));
  EXPECT_EQ(spec_out, spec);

  OsdRequest osd;
  osd.kind = OsdKind::kVolume;
  osd.level = 45;
  osd.text = "Volume";
  osd.severity = "info";
  osd.duration_ms = 1500;
  OsdRequest osd_out;
  JsonValue osd_j;
  EXPECT_TRUE(parseJson(serializeJson(osd.toJson()), osd_j, err));
  EXPECT_TRUE(OsdRequest::fromJson(osd_j, osd_out, err));
  EXPECT_EQ(osd_out, osd);
}

void testCgroupUsageParsing() {
  const std::string cpu_stat = "usage_usec 1234567\nuser_usec 1000000\n";
  const std::string mem_curr = "5000000\n";
  const std::string mem_stat = "anon 1000\ninactive_file 1500000\n";
  const auto usage = parseCgroupUsage(cpu_stat, mem_curr, mem_stat);
  EXPECT_TRUE(usage.has_value());
  EXPECT_EQ(usage->cpu_usage_usec, uint64_t{1234567});
  EXPECT_TRUE(usage->has_memory);
  EXPECT_EQ(usage->memory_bytes, uint64_t{3500000});

  // Clamp to 0 when inactive_file > memory.current.
  const auto clamped = parseCgroupUsage(cpu_stat, "100\n", "inactive_file 500\n");
  EXPECT_TRUE(clamped.has_value());
  EXPECT_EQ(clamped->memory_bytes, uint64_t{0});

  // Missing cpu.stat returns nullopt.
  EXPECT_TRUE(!parseCgroupUsage("", mem_curr, mem_stat).has_value());
}

void testIpcServerRoundTripAndDisconnect() {
  const std::string sock_path =
      "/tmp/switch_launcher_d21_test_" + std::to_string(getpid()) + ".sock";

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
  JsonValue rj;
  EXPECT_TRUE(parseJson(resp_frames[0], rj, err));
  DaemonResponse resp;
  EXPECT_TRUE(DaemonResponse::fromJson(rj, resp, err));
  EXPECT_TRUE(resp.ok);
  EXPECT_EQ(resp.id, int64_t{1});

  // Disconnect cleans up client without error.
  close(cfd);
  EXPECT_TRUE(!server.handleClientEvent(accepted[0], EPOLLIN | EPOLLHUP));
  EXPECT_EQ(server.clientCount(), std::size_t{0});
  EXPECT_EQ(disconnects, 1);

  server.stop();
  EXPECT_TRUE(stat(sock_path.c_str(), &st) != 0);
}

// --- FSM tests ---

void testFsmPausableFullFlow() {
  MockProcessPort proc;
  MockCompositorPort comp;
  MockInputPort input;
  std::vector<LifecycleSnapshot> snapshots;
  std::vector<ControllerSignal> signals;
  std::vector<LifecycleErrorKind> errors;

  LifecycleCallbacks cb;
  cb.on_snapshot = [&](const LifecycleSnapshot& s) { snapshots.push_back(s); };
  cb.on_signal = [&](ControllerSignal sig) { signals.push_back(sig); };
  cb.on_error = [&](LifecycleErrorKind k, const std::string&,
                    const std::string&) { errors.push_back(k); };

  LifecycleFsm fsm(proc, comp, input, cb);
  EXPECT_EQ(fsm.state(), LifecycleState::kStopped);

  ApplicationLaunchSpec spec;
  spec.executable = "/usr/bin/game";
  spec.profile = LaunchProfile::kPausable;
  spec.guide_action = GuideAction::kPauseMenu;

  // launch -> starting
  EXPECT_TRUE(fsm.launch("local:game", "My Game", spec).ok);
  EXPECT_EQ(fsm.state(), LifecycleState::kStarting);
  EXPECT_TRUE(fsm.snapshot().launching);
  EXPECT_EQ(proc.spawn_calls, 1);

  // Duplicate launch ignored while starting.
  EXPECT_TRUE(!fsm.launch("local:other", "Other", spec).ok);
  EXPECT_TRUE(errors.empty());

  // Guide ignored while starting.
  EXPECT_TRUE(fsm.handleGuide().ok);
  EXPECT_EQ(fsm.state(), LifecycleState::kStarting);
  EXPECT_EQ(proc.pause_calls, 0);

  // Window found -> running.
  EXPECT_TRUE(fsm.onWindowFound().ok);
  EXPECT_EQ(fsm.state(), LifecycleState::kRunning);
  EXPECT_TRUE(!fsm.snapshot().launching);
  EXPECT_TRUE(fsm.snapshot().application_in_front);
  EXPECT_EQ(comp.focus_app_calls, 1);

  // Guide -> acquire isolation -> pause -> overlay open.
  EXPECT_TRUE(fsm.handleGuide().ok);
  EXPECT_EQ(fsm.state(), LifecycleState::kPaused);
  EXPECT_EQ(fsm.guideState(), GuideState::kOpen);
  EXPECT_EQ(fsm.overlayMode(), OverlayMode::kGuide);
  EXPECT_EQ(fsm.inputIsolationState(), InputIsolationState::kAcquired);
  EXPECT_EQ(proc.pause_calls, 1);
  EXPECT_EQ(comp.show_overlay_calls, 1);
  EXPECT_EQ(input.acquire_calls, 1);

  // Retain at launcher -> still paused, isolation held, app no longer in front.
  EXPECT_TRUE(fsm.retainAtLauncher().ok);
  EXPECT_EQ(fsm.state(), LifecycleState::kPaused);
  EXPECT_EQ(fsm.guideState(), GuideState::kRetained);
  EXPECT_EQ(fsm.overlayMode(), OverlayMode::kNone);
  EXPECT_EQ(fsm.inputIsolationState(), InputIsolationState::kAcquired);
  EXPECT_TRUE(!fsm.snapshot().application_in_front);
  EXPECT_EQ(comp.focus_launcher_calls, 1);

  // Return to session -> resume -> focus app -> release isolation.
  EXPECT_TRUE(fsm.returnToSession().ok);
  EXPECT_EQ(fsm.state(), LifecycleState::kRunning);
  EXPECT_EQ(fsm.guideState(), GuideState::kClosed);
  EXPECT_EQ(fsm.inputIsolationState(), InputIsolationState::kReleased);
  EXPECT_TRUE(fsm.snapshot().application_in_front);
  EXPECT_EQ(proc.resume_calls, 1);
  EXPECT_EQ(input.release_calls, 1);

  // Close active -> stopping -> stopped.
  EXPECT_TRUE(fsm.closeActive().ok);
  EXPECT_EQ(fsm.state(), LifecycleState::kStopped);
  EXPECT_TRUE(!fsm.activeSession().has_value());
  EXPECT_EQ(proc.terminate_calls, 1);
  EXPECT_TRUE(errors.empty());
  EXPECT_TRUE(!snapshots.empty());
}

void testFsmRealtimeDoesNotPause() {
  MockProcessPort proc;
  MockCompositorPort comp;
  MockInputPort input;
  LifecycleFsm fsm(proc, comp, input);

  ApplicationLaunchSpec spec;
  spec.executable = "/usr/bin/moonlight";
  spec.profile = LaunchProfile::kRealtime;
  spec.guide_action = GuideAction::kOpenMenu;

  EXPECT_TRUE(fsm.launch("moonlight:pc", "Moonlight", spec).ok);
  EXPECT_TRUE(fsm.onWindowFound().ok);
  EXPECT_TRUE(fsm.handleGuide().ok);

  EXPECT_EQ(fsm.state(), LifecycleState::kRunning);
  EXPECT_EQ(fsm.guideState(), GuideState::kOpen);
  EXPECT_EQ(proc.pause_calls, 0);
  EXPECT_EQ(input.acquire_calls, 1);

  // Second Guide press returns to stream without calling resume.
  EXPECT_TRUE(fsm.handleGuide().ok);
  EXPECT_EQ(fsm.state(), LifecycleState::kRunning);
  EXPECT_EQ(fsm.guideState(), GuideState::kClosed);
  EXPECT_EQ(proc.resume_calls, 0);
  EXPECT_EQ(input.release_calls, 1);
}

void testFsmQuickMenuAndGuideTakeover() {
  MockProcessPort proc;
  MockCompositorPort comp;
  MockInputPort input;
  LifecycleFsm fsm(proc, comp, input);

  ApplicationLaunchSpec spec;
  spec.executable = "/usr/bin/game";
  spec.profile = LaunchProfile::kPausable;
  spec.guide_action = GuideAction::kPauseMenu;

  EXPECT_TRUE(fsm.launch("local:game", "Game", spec).ok);
  EXPECT_TRUE(fsm.onWindowFound().ok);

  // QuickMenu does NOT pause the game.
  EXPECT_TRUE(fsm.openQuickMenu().ok);
  EXPECT_EQ(fsm.state(), LifecycleState::kRunning);
  EXPECT_EQ(fsm.overlayMode(), OverlayMode::kQuickMenu);
  EXPECT_TRUE(fsm.quickMenuOpen());
  EXPECT_EQ(proc.pause_calls, 0);
  EXPECT_EQ(input.acquire_calls, 1);

  // Closing QuickMenu restores running and releases isolation.
  EXPECT_TRUE(fsm.closeQuickMenu().ok);
  EXPECT_EQ(fsm.overlayMode(), OverlayMode::kNone);
  EXPECT_TRUE(!fsm.quickMenuOpen());
  EXPECT_EQ(fsm.inputIsolationState(), InputIsolationState::kReleased);
  EXPECT_EQ(input.release_calls, 1);

  // Open QuickMenu again, then press Guide -> Guide takes over and keeps
  // isolation without releasing/reacquiring.
  EXPECT_TRUE(fsm.openQuickMenu().ok);
  EXPECT_EQ(input.acquire_calls, 2);
  EXPECT_TRUE(fsm.handleGuide().ok);

  EXPECT_EQ(fsm.state(), LifecycleState::kPaused);
  EXPECT_EQ(fsm.guideState(), GuideState::kOpen);
  EXPECT_EQ(fsm.overlayMode(), OverlayMode::kGuide);
  EXPECT_TRUE(!fsm.quickMenuOpen());
  EXPECT_EQ(comp.hide_quick_menu_calls, 2);
  EXPECT_EQ(comp.show_overlay_calls, 1);
  EXPECT_EQ(input.acquire_calls, 2);  // kept existing isolation!
  EXPECT_EQ(input.release_calls, 1);

  // Open QuickMenu on top of Guide, close QuickMenu -> back to Guide!
  EXPECT_TRUE(fsm.openQuickMenu().ok);
  EXPECT_EQ(fsm.overlayMode(), OverlayMode::kQuickMenu);
  EXPECT_EQ(fsm.guideState(), GuideState::kOpen);
  EXPECT_TRUE(fsm.closeQuickMenu().ok);
  EXPECT_EQ(fsm.overlayMode(), OverlayMode::kGuide);
  EXPECT_EQ(fsm.guideState(), GuideState::kOpen);
  EXPECT_EQ(fsm.inputIsolationState(), InputIsolationState::kAcquired);
}

void testFsmCancelAndNaturalExit() {
  MockProcessPort proc;
  MockCompositorPort comp;
  MockInputPort input;
  std::vector<LifecycleErrorKind> errors;
  LifecycleCallbacks cb;
  cb.on_error = [&](LifecycleErrorKind k, const std::string&,
                    const std::string&) { errors.push_back(k); };
  LifecycleFsm fsm(proc, comp, input, cb);

  ApplicationLaunchSpec spec;
  spec.executable = "/usr/bin/game";

  // Cancel pending launch -> stopped, NO error.
  EXPECT_TRUE(fsm.launch("local:a", "Game A", spec).ok);
  EXPECT_TRUE(fsm.cancelPendingLaunch().ok);
  EXPECT_EQ(fsm.state(), LifecycleState::kStopped);
  EXPECT_EQ(proc.terminate_calls, 1);
  EXPECT_TRUE(errors.empty());

  // Natural process exit while running -> appStopped.
  EXPECT_TRUE(fsm.launch("local:b", "Game B", spec).ok);
  const pid_t pid_b = fsm.activeSession()->scope.pid;
  EXPECT_TRUE(fsm.onWindowFound().ok);
  fsm.onProcessExited(pid_b, 0, 0);
  EXPECT_EQ(fsm.state(), LifecycleState::kStopped);
  EXPECT_EQ(errors.size(), std::size_t{1});
  EXPECT_EQ(errors[0], LifecycleErrorKind::kAppStopped);

  // Process exit while paused -> pausedSessionLost + isolation released.
  errors.clear();
  EXPECT_TRUE(fsm.launch("local:c", "Game C", spec).ok);
  const pid_t pid_c = fsm.activeSession()->scope.pid;
  EXPECT_TRUE(fsm.onWindowFound().ok);
  EXPECT_TRUE(fsm.openGuideMenu().ok);
  EXPECT_EQ(fsm.state(), LifecycleState::kPaused);
  fsm.onProcessExited(pid_c, 0, 9);
  EXPECT_EQ(fsm.state(), LifecycleState::kStopped);
  EXPECT_EQ(fsm.inputIsolationState(), InputIsolationState::kReleased);
  EXPECT_EQ(errors.size(), std::size_t{1});
  EXPECT_EQ(errors[0], LifecycleErrorKind::kPausedSessionLost);
}

}  // namespace

int main() {
  testJsonRoundTrip();
  testFraming();
  testAllCommandsAndEventsRoundTrip();
  testCgroupUsageParsing();
  testIpcServerRoundTripAndDisconnect();
  testFsmPausableFullFlow();
  testFsmRealtimeDoesNotPause();
  testFsmQuickMenuAndGuideTakeover();
  testFsmCancelAndNaturalExit();

  if (g_failures > 0) {
    std::fprintf(stderr, "FAILED with %d failure(s)\n", g_failures);
    return 1;
  }
  std::printf("OK: all protocol/IPC/FSM tests passed\n");
  return 0;
}
