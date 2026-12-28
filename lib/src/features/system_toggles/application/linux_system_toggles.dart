// Linux backend of the shared toggles: PipeWire's default source (`wpctl`) for
// the microphone, and root-window properties of gamescope for night mode and
// HDR. Names and formats read in gamescope's `steamcompmgr.cpp` (3.16.14,
// 3.17.0, master). The runner and the X11 session are injected.

import 'dart:typed_data';

import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/gamescope/shared_x11_session.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/system/command_runner.dart';
import 'package:switch_launcher/src/shared/system/pipewire_cli.dart';

class LinuxSystemToggles implements SystemTogglesPort {
  LinuxSystemToggles({
    SharedX11Session? session,
    Future<X11Session> Function()? openSession,
    bool ownsSession = true,
    PipeWireCli? pipewire,
    CommandRunner? runner,
  }) : _session =
           session ??
           (openSession == null ? null : SharedX11Session(openSession)),
       _ownsSession = ownsSession,
       _pipewire = pipewire ?? PipeWireCli(runner: runner);

  static const source = PipeWireCli.defaultSource;
  static const microphoneGetArgv = PipeWireCli.microphoneGetArgv;
  static List<String> microphoneSetArgv({required bool on}) =>
      PipeWireCli.microphoneSetArgv(on: on);

  /// Three CARDINALs holding the bits of floats: amount, hue, saturation, each
  /// 0..1. Gamescope takes anything else as "off".
  static const nightModeAtom = 'GAMESCOPE_COLOR_NIGHT_MODE';
  static const hdrEnabledAtom = 'GAMESCOPE_DISPLAY_HDR_ENABLED';
  static const hdrSupportedAtom = 'GAMESCOPE_DISPLAY_SUPPORTS_HDR';

  /// What gamescope really outputs: tells whether it was started with HDR on
  /// while nobody has written [hdrEnabledAtom].
  static const hdrOutputAtom = 'GAMESCOPE_HDR_OUTPUT_FEEDBACK';

  /// A warm white: hue near 29 degrees, blue lowered the most.
  static const nightAmount = 1.0;
  static const nightHue = .08;
  static const nightSaturation = .4;

  /// Null outside gamescope: only the microphone can be driven.
  final SharedX11Session? _session;
  final bool _ownsSession;
  final PipeWireCli _pipewire;

  static int floatBits(double value) =>
      (ByteData(4)..setFloat32(0, value)).getUint32(0);

  static double floatFromBits(int bits) =>
      (ByteData(4)..setUint32(0, bits & 0xFFFFFFFF)).getFloat32(0);

  Future<void> dispose() async {
    if (!_ownsSession) return;
    final session = _session;
    if (session == null) return;
    try {
      await session.close();
    } on Object catch (e) {
      Log.quickMenu.warning('X11 session close failed', e);
    }
  }

  @override
  Future<SystemToggleState> read(SystemToggle toggle) async {
    try {
      return switch (toggle) {
        SystemToggle.microphone => await _readMicrophone(),
        SystemToggle.nightMode => await _readNightMode(),
        SystemToggle.hdr => await _readHdr(),
      };
    } on Object catch (e) {
      Log.quickMenu.warning('${toggle.name} unreadable', e);
      return const ToggleUnavailable();
    }
  }

  Future<SystemToggleState> _readMicrophone() async {
    final state = await _pipewire.getMicrophoneState();
    return state == null
        ? const ToggleUnavailable()
        : ToggleReady(on: !state.muted);
  }

  Future<SystemToggleState> _readNightMode() async {
    final session = _session;
    if (session == null) return const ToggleUnavailable();
    final x = await session.open();
    final bits = await x.readCardinals(x.rootWindow, nightModeAtom);
    // Never written: gamescope applies no tint.
    if (bits == null || bits.length != 3) return const ToggleReady(on: false);
    return ToggleReady(
      on: floatFromBits(bits[0]) > 0 && floatFromBits(bits[2]) > 0,
    );
  }

  Future<SystemToggleState> _readHdr() async {
    final session = _session;
    if (session == null) return const ToggleUnavailable();
    final x = await session.open();
    final supported = await x.readCardinals(x.rootWindow, hdrSupportedAtom);
    if (supported?.firstOrNull != 1) return const ToggleUnavailable();
    final enabled =
        await x.readCardinals(x.rootWindow, hdrEnabledAtom) ??
        await x.readCardinals(x.rootWindow, hdrOutputAtom);
    return ToggleReady(on: (enabled?.firstOrNull ?? 0) != 0);
  }

  @override
  Future<void> write(SystemToggle toggle, {required bool on}) async {
    try {
      switch (toggle) {
        case SystemToggle.microphone:
          await _pipewire.setMicrophone(on: on);
        case SystemToggle.nightMode:
          await _writeAtom(nightModeAtom, [
            for (final value
                in on
                    ? const [nightAmount, nightHue, nightSaturation]
                    : const [0.0, 0.0, 0.0])
              floatBits(value),
          ]);
        case SystemToggle.hdr:
          if (await _readHdr() is ToggleUnavailable) {
            throw const X11Exception('The display does not support HDR');
          }
          await _writeAtom(hdrEnabledAtom, [if (on) 1 else 0]);
      }
    } on CommandException catch (e) {
      Log.quickMenu.warning('${toggle.name} = $on failed', e);
      throw SystemToggleException(toggle, e.message);
    } on X11Exception catch (e) {
      Log.quickMenu.warning('${toggle.name} = $on failed', e);
      throw SystemToggleException(toggle, e.message);
    }
  }

  Future<void> _writeAtom(String atom, List<int> values) async {
    final session = _session;
    if (session == null) throw const X11Exception('Not a gamescope session');
    final x = await session.open();
    await x.writeCardinals(x.rootWindow, atom, values);
  }
}
