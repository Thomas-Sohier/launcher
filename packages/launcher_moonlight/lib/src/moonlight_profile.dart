import 'package:meta/meta.dart';

enum MoonlightCodec { auto, h264, h265, av1 }

enum MoonlightRemote { auto, yes, no }

enum MoonlightSurround { off, fiveOne, sevenOne }

enum MoonlightPlatform { auto, pi, imx, aml, rk, x11, x11Vdpau, sdl, fake }

enum MoonlightLogLevel { normal, verbose, debug }

@immutable
class MoonlightProfile {
  const MoonlightProfile({
    required this.id,
    required this.label,
    required this.width,
    required this.height,
    required this.fps,
    required this.bitrateKbps,
    this.codec = MoonlightCodec.auto,
    this.hdr = false,
    this.rotation = 0,
    this.remote = MoonlightRemote.auto,
    this.localAudio = false,
    this.surround = MoonlightSurround.off,
    this.allowGameSettings = true,
    this.allowUnsupported = true,
    this.quitAppAfter = true,
    this.viewOnly = false,
    this.mouseEmulation = true,
    this.windowed = false,
    this.platform = MoonlightPlatform.auto,
    this.logLevel = MoonlightLogLevel.normal,
  });

  final String id;
  final String label;
  final int width;
  final int height;
  final int fps;
  final int bitrateKbps;
  final MoonlightCodec codec;
  final bool hdr;
  final int rotation;
  final MoonlightRemote remote;
  final bool localAudio;
  final MoonlightSurround surround;
  final bool allowGameSettings;
  final bool allowUnsupported;
  final bool quitAppAfter;
  final bool viewOnly;
  final bool mouseEmulation;
  final bool windowed;
  final MoonlightPlatform platform;
  final MoonlightLogLevel logLevel;

  @override
  bool operator ==(Object other) =>
      other is MoonlightProfile &&
      id == other.id &&
      label == other.label &&
      width == other.width &&
      height == other.height &&
      fps == other.fps &&
      bitrateKbps == other.bitrateKbps &&
      codec == other.codec &&
      hdr == other.hdr &&
      rotation == other.rotation &&
      remote == other.remote &&
      localAudio == other.localAudio &&
      surround == other.surround &&
      allowGameSettings == other.allowGameSettings &&
      allowUnsupported == other.allowUnsupported &&
      quitAppAfter == other.quitAppAfter &&
      viewOnly == other.viewOnly &&
      mouseEmulation == other.mouseEmulation &&
      windowed == other.windowed &&
      platform == other.platform &&
      logLevel == other.logLevel;

  @override
  int get hashCode => Object.hashAll([
        id,
        label,
        width,
        height,
        fps,
        bitrateKbps,
        codec,
        hdr,
        rotation,
        remote,
        localAudio,
        surround,
        allowGameSettings,
        allowUnsupported,
        quitAppAfter,
        viewOnly,
        mouseEmulation,
        windowed,
        platform,
        logLevel,
      ]);

  MoonlightProfile copyWith({
    MoonlightCodec? codec,
    bool? hdr,
    int? rotation,
    MoonlightRemote? remote,
    bool? localAudio,
    MoonlightSurround? surround,
    bool? allowGameSettings,
    bool? allowUnsupported,
    bool? quitAppAfter,
    bool? viewOnly,
    bool? mouseEmulation,
    bool? windowed,
    MoonlightPlatform? platform,
    MoonlightLogLevel? logLevel,
  }) =>
      MoonlightProfile(
        id: id,
        label: label,
        width: width,
        height: height,
        fps: fps,
        bitrateKbps: bitrateKbps,
        codec: codec ?? this.codec,
        hdr: hdr ?? this.hdr,
        rotation: rotation ?? this.rotation,
        remote: remote ?? this.remote,
        localAudio: localAudio ?? this.localAudio,
        surround: surround ?? this.surround,
        allowGameSettings: allowGameSettings ?? this.allowGameSettings,
        allowUnsupported: allowUnsupported ?? this.allowUnsupported,
        quitAppAfter: quitAppAfter ?? this.quitAppAfter,
        viewOnly: viewOnly ?? this.viewOnly,
        mouseEmulation: mouseEmulation ?? this.mouseEmulation,
        windowed: windowed ?? this.windowed,
        platform: platform ?? this.platform,
        logLevel: logLevel ?? this.logLevel,
      );

  static const presets = [
    MoonlightProfile(
      id: '720p60',
      label: '720p · 60 FPS',
      width: 1280,
      height: 720,
      fps: 60,
      bitrateKbps: 10000,
    ),
    MoonlightProfile(
      id: '1080p60',
      label: '1080p · 60 FPS',
      width: 1920,
      height: 1080,
      fps: 60,
      bitrateKbps: 20000,
    ),
    MoonlightProfile(
      id: '1080p120',
      label: '1080p · 120 FPS',
      width: 1920,
      height: 1080,
      fps: 120,
      bitrateKbps: 40000,
    ),
    MoonlightProfile(
      id: '1440p120',
      label: '1440p · 120 FPS',
      width: 2560,
      height: 1440,
      fps: 120,
      bitrateKbps: 60000,
    ),
    MoonlightProfile(
      id: '4k60',
      label: '4K · 60 FPS',
      width: 3840,
      height: 2160,
      fps: 60,
      bitrateKbps: 80000,
    ),
  ];
}
