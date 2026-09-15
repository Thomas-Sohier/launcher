import 'package:meta/meta.dart';

import 'moonlight_profile.dart';

@immutable
class MoonlightCommand {
  const MoonlightCommand(this.action, List<String> arguments)
      : _arguments = arguments;

  final String action;
  final List<String> _arguments;
  List<String> get arguments => List.unmodifiable(_arguments);

  List<String> get processArguments => [action, ...arguments];

  factory MoonlightCommand.pair(String host, {String? pin}) => MoonlightCommand(
        'pair',
        [
          if (pin != null) ...['-pin', pin],
          host
        ],
      );

  factory MoonlightCommand.unpair(String host) =>
      MoonlightCommand('unpair', [host]);

  factory MoonlightCommand.list([String? host]) =>
      MoonlightCommand('list', [if (host != null) host]);

  factory MoonlightCommand.quit(String host) =>
      MoonlightCommand('quit', [host]);

  factory MoonlightCommand.stream({
    required String host,
    required String application,
    required MoonlightProfile profile,
  }) {
    final surround = switch (profile.surround) {
      MoonlightSurround.off => null,
      MoonlightSurround.fiveOne => '5.1',
      MoonlightSurround.sevenOne => '7.1',
    };
    final platform = profile.platform.name == 'x11Vdpau'
        ? 'x11_vdpau'
        : profile.platform.name;
    return MoonlightCommand('stream', [
      if (profile.logLevel == MoonlightLogLevel.verbose) '-verbose',
      if (profile.logLevel == MoonlightLogLevel.debug) '-debug',
      '-width',
      '${profile.width}',
      '-height',
      '${profile.height}',
      '-fps',
      '${profile.fps}',
      '-bitrate',
      '${profile.bitrateKbps}',
      '-codec',
      profile.codec.name,
      if (profile.rotation != 0) ...['-rotate', '${profile.rotation}'],
      if (profile.remote != MoonlightRemote.auto) ...[
        '-remote',
        profile.remote.name,
      ],
      if (profile.hdr) '-hdr',
      if (profile.localAudio) '-localaudio',
      if (surround != null) ...['-surround', surround],
      if (!profile.allowGameSettings) '-nosops',
      if (!profile.allowUnsupported) '-nounsupported',
      if (profile.quitAppAfter) '-quitappafter',
      if (profile.viewOnly) '-viewonly',
      if (!profile.mouseEmulation) '-nomouseemulation',
      if (profile.windowed) '-windowed',
      if (profile.platform != MoonlightPlatform.auto) ...[
        '-platform',
        platform
      ],
      '-app',
      application,
      host,
    ]);
  }
}
