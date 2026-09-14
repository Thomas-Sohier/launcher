enum MoonlightCodec { auto, h264, h265, av1 }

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
  });

  final String id;
  final String label;
  final int width;
  final int height;
  final int fps;
  final int bitrateKbps;
  final MoonlightCodec codec;
  final bool hdr;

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
